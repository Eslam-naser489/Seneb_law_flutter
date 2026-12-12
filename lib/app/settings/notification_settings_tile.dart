import 'package:flutter/material.dart';

import '../../core/database/app_repository.dart';
import '../../core/notifications/app_reminders.dart';
import 'appearance_settings.dart';

class NotificationSettingsTile extends StatefulWidget {
  const NotificationSettingsTile({super.key, required this.workspace});

  final ScopedAppRepository workspace;

  @override
  State<NotificationSettingsTile> createState() =>
      _NotificationSettingsTileState();
}

class _NotificationSettingsTileState extends State<NotificationSettingsTile> {
  Future<(bool, int)> loadPreferences() async => (
    await widget.workspace.installmentNotificationsEnabled(),
    await widget.workspace.notificationTone(),
  );
  late Future<(bool, int)> preference = loadPreferences();
  bool saving = false;

  Future<void> toggle(bool enabled) async {
    setState(() => saving = true);
    try {
      if (enabled && !await AppReminders.requestPermission()) {
        if (mounted) {
          _message(
            context.bilingual(
              'اسمح بالإشعارات من إعدادات الجهاز.',
              'Allow notifications in device settings.',
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      await widget.workspace.enableInstallmentNotifications(enabled);
      if (mounted) setState(() => preference = loadPreferences());
    } catch (_) {
      if (mounted) {
        _message(
          context.bilingual(
            'تعذر تحديث إعداد الإشعارات.',
            'Could not update notification settings.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> selectTone(int? tone) async {
    if (tone == null) return;
    setState(() => saving = true);
    try {
      await widget.workspace.setNotificationTone(tone);
      if (mounted) setState(() => preference = loadPreferences());
    } catch (_) {
      if (mounted) {
        _message(
          context.bilingual('تعذر حفظ النغمة.', 'Could not save sound.'),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> testNotification(int tone) async {
    setState(() => saving = true);
    try {
      final sent = await AppReminders.showTest(
        context.bilingual('إشعار تجريبي من Seneb', 'Seneb test notification'),
        context.bilingual(
          'هكذا سيصلك تذكير الموعد.',
          'This is how your appointment reminder will sound.',
        ),
        tone,
      );
      if (mounted && !sent) {
        _message(
          context.bilingual(
            'اسمح بالإشعارات من إعدادات الجهاز.',
            'Allow notifications in device settings.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        _message(
          context.bilingual(
            'تعذر إرسال الإشعار التجريبي.',
            'Could not send the test notification.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(bool, int)>(
    future: preference,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() => preference = loadPreferences()),
          child: Text(
            context.bilingual(
              'إعادة تحميل إعداد الإشعارات',
              'Retry loading notification settings',
            ),
          ),
        );
      }
      return Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: Text(
              context.bilingual(
                'إشعارات المواعيد',
                'Appointment notifications',
              ),
            ),
            subtitle: Text(
              context.bilingual(
                'تنبيهات القضايا والجلسات قبل الموعد بيوم، وقبله بساعة، وفي الموعد نفسه. التذكيرات المالية الساعة ٩ صباحًا بتوقيت القاهرة.',
                'Case and hearing reminders one day before, one hour before, and at the appointment time. Financial reminders at 9 AM Cairo time.',
              ),
            ),
            value: snapshot.data?.$1 ?? false,
            onChanged: snapshot.hasData && !saving ? toggle : null,
          ),
          ListTile(
            leading: const Icon(Icons.music_note_outlined),
            title: Text(
              context.bilingual('نغمة الإشعار', 'Notification sound'),
            ),
            trailing: DropdownButton<int>(
              value: snapshot.data?.$2 ?? 0,
              onChanged:
                  snapshot.connectionState == ConnectionState.done && !saving
                  ? selectTone
                  : null,
              items: [
                for (var i = 0; i <= 3; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      i == 0
                          ? context.bilingual('نغمة الجهاز', 'Device sound')
                          : context.bilingual('نغمة $i', 'Tone $i'),
                    ),
                  ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed:
                saving || snapshot.connectionState != ConnectionState.done
                ? null
                : () => testNotification(snapshot.requireData.$2),
            icon: const Icon(Icons.notifications_active_outlined),
            label: Text(
              context.bilingual('تجربة الإشعار', 'Test notification'),
            ),
          ),
        ],
      );
    },
  );
}
