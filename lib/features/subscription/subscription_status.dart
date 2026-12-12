/// حالة اشتراك المستخدم. الاشتراك لكل مستخدم ويُفحص من السيرفر ويُحفظ محليا.
enum SubscriptionState { active, expired, notFound, unknown }

class SubscriptionStatus {
  const SubscriptionStatus({
    required this.state,
    this.expiresAt,
    this.checkedAt,
    this.serverTime,
  });

  final SubscriptionState state;
  final DateTime? expiresAt;

  /// وقت آخر فحص ناجح من السيرفر (بتوقيت الجهاز).
  final DateTime? checkedAt;
  final DateTime? serverTime;

  DateTime _estimatedServerTime(DateTime now) =>
      serverTime == null || checkedAt == null
      ? now
      : serverTime!.add(now.difference(checkedAt!));

  /// أقصى مدة يشتغل فيها المستخدم بدون إنترنت بعد آخر فحص ناجح.
  static const offlineGrace = Duration(days: 14);

  static const unknownStatus = SubscriptionStatus(
    state: SubscriptionState.unknown,
  );

  /// هل التطبيق يسمح بالتعديل الآن؟ لو لا يبقى قراءة فقط.
  bool canEditAt(DateTime now) {
    if (state != SubscriptionState.active) return false;
    final end = expiresAt;
    final checked = checkedAt;
    if (end == null || checked == null) return false;
    // لو ساعة الجهاز اتأخرت عن آخر فحص يبقى فيه تلاعب: اطلب فحص جديد.
    if (now.isBefore(checked)) return false;
    if (!_estimatedServerTime(now).isBefore(end)) return false;
    return now.isBefore(checked.add(offlineGrace));
  }

  int? daysLeftAt(DateTime now) {
    final end = expiresAt;
    if (end == null) return null;
    final diff = end.difference(_estimatedServerTime(now));
    if (diff.isNegative) return 0;
    return (diff.inHours / 24).ceil();
  }

  Map<String, Object?> toJson() => {
    'state': state.name,
    'expires_at': expiresAt?.toUtc().toIso8601String(),
    'checked_at': checkedAt?.toUtc().toIso8601String(),
    'server_time': serverTime?.toUtc().toIso8601String(),
  };

  static SubscriptionStatus fromJson(Map<String, Object?> json) {
    final name = json['state'];
    return SubscriptionStatus(
      state: SubscriptionState.values.firstWhere(
        (s) => s.name == name,
        orElse: () => SubscriptionState.unknown,
      ),
      expiresAt: _date(json['expires_at']),
      checkedAt: _date(json['checked_at']),
      serverTime: _date(json['server_time']),
    );
  }

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v)?.toLocal() : null;
}
