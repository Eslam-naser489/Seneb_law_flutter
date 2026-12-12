import 'dart:async';

import 'package:flutter/foundation.dart';

import 'subscription_service.dart';
import 'subscription_status.dart';

/// يمنع التعديل (قراءة فقط) لما الاشتراك مش ساري. القراءة والنسخ الاحتياطي
/// والتصدير دايما شغالين.
class SubscriptionGuard {
  SubscriptionGuard._();
  static SubscriptionController? _current;
  static bool get readOnly => !(_current?.canEdit ?? true);
  static const message =
      'اشتراكك منتهي، التطبيق في وضع القراءة فقط. جدّد الاشتراك للتعديل.';
}

class SubscriptionController extends ChangeNotifier {
  SubscriptionController({
    required this.service,
    required this.staffId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SubscriptionService service;
  final String staffId;
  final DateTime Function() _clock;

  SubscriptionStatus status = SubscriptionStatus.unknownStatus;
  String? email;
  bool busy = false;
  Timer? _timer;
  Timer? _clockTimer;
  bool _disposed = false;
  bool _lastEditable = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  bool get enabled => service.enabled;
  bool get canEdit {
    final now = _clock();
    return !enabled ||
        (status.state == SubscriptionState.active &&
            service.clockValid(staffId, now) &&
            status.canEditAt(now));
  }

  int? get daysLeft => status.daysLeftAt(_clock());

  Future<void> start() async {
    if (!enabled) return;
    SubscriptionGuard._current = this;
    email = await service.emailFor(staffId);
    status = await service.cached(staffId);
    _apply();
    await refresh();
    if (_disposed) return;
    _clockTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (canEdit != _lastEditable) _apply();
    });
    _timer = Timer.periodic(const Duration(hours: 6), (_) => refresh());
  }

  Future<void> refresh() async {
    if (_disposed || busy || !enabled || email == null) return;
    busy = true;
    notifyListeners();
    try {
      status = await service.refresh(staffId);
      email = await service.emailFor(staffId);
    } finally {
      busy = false;
      _apply();
    }
  }

  static String? activationError(String input) {
    final code = input.trim();
    if (RegExp(r'^[0-9٠-٩]{6,8}$').hasMatch(code)) {
      return 'ده كود تأكيد البريد. افتح رسالة «كود تفعيل اشتراك Seneb» وانسخ الكود الطويل.';
    }
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(code)) {
      return 'أدخل كود الاشتراك المكوّن من ٣٢ حرفًا ورقمًا من رسالة مسؤول Seneb.';
    }
    return null;
  }

  Future<String> activate(String code) async {
    if (busy || email == null) return 'أكّد الإيميل أولاً.';
    final error = activationError(code);
    if (error != null) return error;
    busy = true;
    notifyListeners();
    try {
      status = await service.refresh(
        staffId,
        activation: code.trim().toLowerCase(),
      );
      return canEdit ? 'تم تفعيل الاشتراك.' : 'حدّث حالة الاشتراك.';
    } on AuthRejected {
      return 'تعذر التفعيل. راجع الكود والإيميل وصلاحية الكود.';
    } catch (_) {
      return 'تعذر تأكيد النتيجة. اتصل بالإنترنت وحدّث الحالة.';
    } finally {
      busy = false;
      _apply();
    }
  }

  /// يبعت كود للإيميل. يرجع null لو تمام، أو نص الخطأ.
  Future<String?> sendCode(String input) async {
    if (SubscriptionService.normalizeEmail(input) == null) {
      return 'اكتب إيميل صحيح.';
    }
    busy = true;
    notifyListeners();
    try {
      await service.requestCode(input);
      return null;
    } on AuthRejected {
      return 'السيرفر رفض الطلب. استنى شوية وجرب تاني.';
    } catch (_) {
      return 'تعذر الإرسال. تأكد من الإنترنت.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// يتأكد من الكود. يرجع null لو تمام، أو نص الخطأ.
  Future<String?> verify(String emailInput, String code) async {
    busy = true;
    notifyListeners();
    try {
      final ok = await service.verifyCode(staffId, emailInput, code);
      if (!ok) return 'الكود غلط أو منتهي.';
    } catch (_) {
      return 'تعذر التحقق. تأكد من الإنترنت.';
    } finally {
      busy = false;
      notifyListeners();
    }
    email = await service.emailFor(staffId);
    status = SubscriptionStatus.unknownStatus;
    _apply();
    await refresh();
    return null;
  }

  void _apply() {
    if (_disposed) return;
    _lastEditable = canEdit;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _disposed = true;
    _clockTimer?.cancel();
    if (identical(SubscriptionGuard._current, this)) {
      SubscriptionGuard._current = null;
    }
    super.dispose();
  }
}
