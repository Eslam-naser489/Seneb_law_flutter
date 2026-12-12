import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../database/database.dart';
import '../database/app_repository.dart';
import '../../features/finance/domain/finance_models.dart';

/// Keep client information out of system notifications on shared devices.
class AppReminders {
  AppReminders(this.db, this.access);
  final OfficeAccess access;
  final AppDatabase db;
  static final status = ValueNotifier<String>(
    'فعّل تذكيرات المواعيد من إعدادات التطبيق.',
  );
  final plugin = FlutterLocalNotificationsPlugin();
  StreamSubscription<dynamic>? _subscription;
  Timer? _timer;
  Future<void> _pending = Future.value();
  bool _ready = false;
  String? _shownDay;
  String? _scheduledSignature;
  static final _settings = InitializationSettings(
    android: const AndroidInitializationSettings('ic_notification'),
    windows: WindowsInitializationSettings(
      appName: 'Seneb',
      appUserModelId: 'SenebLaw.Office',
      guid: 'ace13889-9716-4e4f-81eb-90bb21685db1',
      iconPath: Platform.isWindows
          ? File.fromUri(
              File(Platform.resolvedExecutable).parent.uri.resolve(
                'data/flutter_assets/assets/images/notification_icon.png',
              ),
            ).path
          : null,
    ),
  );
  void start() {
    tzdata.initializeTimeZones();
    access.addListener(_refresh);
    _subscription = db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            db.appSettings,
            db.installments,
            db.paymentAllocations,
            db.clientLedgerEntries,
            db.clientLawyers,
            db.sessions,
            db.cases,
            db.caseLawyers,
            db.clients,
          },
        )
        .watch()
        .listen(
          (_) {
            _refresh();
          },
          onError: (_) {
            status.value = 'تعذر تحديث تذكيرات المواعيد.';
          },
        );
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
  }

  void _refresh() {
    _pending = _pending.then((_) => _sync()).catchError((_) {
      status.value = 'تعذر تشغيل إشعارات الجهاز. راجع إعدادات الإشعارات.';
    });
  }

  Future<void> _sync() async {
    final session = access.session;
    if (session == null || session.mustChangePin) return;
    final repo = access.workspace(session);
    if (!await repo.installmentNotificationsEnabled()) {
      if (!_ready) {
        _ready = await plugin.initialize(settings: _settings) ?? false;
      }
      if (_ready && _scheduledSignature != 'disabled') {
        await plugin.cancelAll();
        _scheduledSignature = 'disabled';
      }
      status.value = 'إشعارات الجهاز متوقفة.';
      return;
    }
    if (!_ready) {
      _ready = await plugin.initialize(settings: _settings) ?? false;
    }
    if (!_ready) throw StateError('Notifications unavailable');
    final installments = await repo.reminderInstallments();
    final allocations = await (db.select(
      db.paymentAllocations,
    )..where((t) => t.voidedAt.isNull())).get();
    final cairo = tz.getLocation('Africa/Cairo');
    final now = tz.TZDateTime.now(cairo);
    final hearings = await repo.upcomingHearingDates(
      DateTime(now.year, now.month, now.day),
    );
    final charges = await repo.datedReminderCharges();
    final cases = await repo.upcomingCaseDates(
      DateTime(now.year, now.month, now.day),
    );
    final tone = await repo.notificationTone();
    if (!identical(access.session, session)) return;
    final dates = {
      ...reminderDates(installments, allocations),
      ...chargeReminderDates(charges, installments, allocations),
    }.toList()..sort();
    final financial = dates
        .map((d) => tz.TZDateTime(cairo, d.year, d.month, d.day, 9))
        .where((d) => d.isAfter(now))
        .toList();
    final scheduled =
        <(tz.TZDateTime, String)>[
          for (final date in financial)
            (date, 'راجع الاستحقاقات المالية في التطبيق.'),
          ...appointmentAlerts(now, hearings, 'جلسة'),
          ...appointmentAlerts(now, cases, 'قضية'),
        ]..sort((a, b) {
          final cmp = a.$1.compareTo(b.$1);
          return cmp == 0 ? a.$2.compareTo(b.$2) : cmp;
        });
    final exact =
        await plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.canScheduleExactNotifications() ??
        false;
    final hasDue = dates.any(
      (d) => !tz.TZDateTime(cairo, d.year, d.month, d.day, 9).isAfter(now),
    );
    // إلغاء التذكيرات المجدولة مدعوم أيضًا في Windows دون هوية حزمة.
    final signature = '${repo.staff.id}:$tone:$exact:${scheduled.join('|')}';
    if (signature != _scheduledSignature) {
      await plugin.cancelAll();
      for (final (index, alert) in scheduled.indexed) {
        await plugin.zonedSchedule(
          id: index + 100,
          title: 'تذكير المكتب',
          body: alert.$2,
          scheduledDate: alert.$1,
          notificationDetails: _details(tone),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      _scheduledSignature = signature;
    }
    final day = '${repo.staff.id}:${now.year}-${now.month}-${now.day}';
    if (hasDue && _shownDay != day) {
      await _show(
        tone: tone,
        id: 1,
        title: 'تذكير المكتب',
        body: 'راجع الاستحقاقات المالية في التطبيق.',
      );
      _shownDay = day;
    }
    status.value = 'التذكيرات مفعّلة حسب مواعيدك بتوقيت القاهرة.';
  }

  static const _names = ['', 'notification', 'notification2', 'notification3'];
  static NotificationDetails _details(int tone, {bool silentWindows = false}) {
    final name = _names[tone];
    return NotificationDetails(
      android: AndroidNotificationDetails(
        tone == 0 ? 'installments' : 'seneb_$name',
        'تذكيرات التطبيق',
        channelDescription: 'تنبيه عام دون أسماء أو مبالغ',
        visibility: NotificationVisibility.private,
        playSound: true,
        sound: tone == 0 ? null : RawResourceAndroidNotificationSound(name),
      ),
      windows: WindowsNotificationDetails(
        audio: silentWindows
            ? WindowsNotificationAudio.silent()
            : tone != 0 && Platform.isWindows
            ? WindowsNotificationAudio.asset(
                'assets/notifications/raw/$name.mp3',
                fallback: WindowsNotificationSound.reminder,
              )
            : WindowsNotificationAudio.preset(
                sound: WindowsNotificationSound.reminder,
              ),
      ),
    );
  }

  static Future<void> _show({
    required int tone,
    required int id,
    required String title,
    required String body,
  }) async {
    final details = _details(tone);
    final localPlayback =
        Platform.isWindows &&
        tone != 0 &&
        !(details.windows?.audio?.source.startsWith('ms-appx:') ?? false);
    await FlutterLocalNotificationsPlugin().show(
      id: id,
      title: title,
      body: body,
      notificationDetails: localPlayback
          ? _details(tone, silentWindows: true)
          : details,
    );
    if (localPlayback) {
      await const MethodChannel(
        'seneb/notification_audio',
      ).invokeMethod<void>('play', tone);
    }
  }

  static Future<bool> requestPermission({bool forScheduling = true}) async {
    final p = FlutterLocalNotificationsPlugin();
    if (await p.initialize(settings: _settings) != true) return false;
    final android = p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    if (await android.requestNotificationsPermission() != true) return false;
    if (forScheduling &&
        await android.canScheduleExactNotifications() == false) {
      await android.requestExactAlarmsPermission();
    }
    return true;
  }

  static Future<bool> showTest(String title, String body, int tone) async {
    if (!await requestPermission(forScheduling: false)) return false;
    await _show(tone: tone, id: 2, title: title, body: body);
    return true;
  }

  Future<void> dispose() async {
    access.removeListener(_refresh);
    await _subscription?.cancel();
    _timer?.cancel();
    await _pending;
  }
}

Iterable<(tz.TZDateTime, String)> appointmentAlerts(
  tz.TZDateTime now,
  Iterable<DateTime> appointments,
  String kind,
) sync* {
  for (final date in appointments) {
    final at = tz.TZDateTime(
      now.location,
      date.year,
      date.month,
      date.day,
      date.hour,
      date.minute,
    );
    for (final (hours, label) in const [
      (24, 'بعد يوم'),
      (1, 'بعد ساعة'),
      (0, 'الآن'),
    ]) {
      final when = at.subtract(Duration(hours: hours));
      if (when.isAfter(now)) {
        yield (when, 'موعد $kind $label.');
      }
    }
  }
}

List<DateTime> reminderDates(
  List<Installment> installments,
  List<PaymentAllocation> allocations,
) {
  final dates = <DateTime>{};
  for (final i in installments.where((i) => i.voidedAt == null)) {
    final paid = checkedSum(
      allocations
          .where((a) => a.voidedAt == null && a.installmentId == i.id)
          .map((a) => a.amountMinor),
    );
    if (paid < i.amountMinor) {
      dates.add(
        DateTime(i.dueAt.year, i.dueAt.month, i.dueAt.day - i.reminderDays),
      );
    }
  }
  return dates.toList()..sort();
}

Iterable<DateTime> chargeReminderDates(
  List<ClientLedgerEntry> charges,
  List<Installment> installments,
  List<PaymentAllocation> allocations,
) sync* {
  final scheduledCharges = installments
      .where((i) => i.voidedAt == null)
      .map((i) => i.chargeId)
      .toSet();
  for (final charge in charges) {
    final due = charge.dueAt;
    if (due == null || scheduledCharges.contains(charge.id)) continue;
    final paid = checkedSum(
      allocations
          .where((a) => a.voidedAt == null && a.chargeId == charge.id)
          .map((a) => a.amountMinor),
    );
    if (paid < charge.amountMinor) yield DateTime(due.year, due.month, due.day);
  }
}
