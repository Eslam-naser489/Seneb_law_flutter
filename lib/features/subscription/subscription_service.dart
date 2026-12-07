import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import '../../core/storage/office_cipher.dart';
import '../../core/storage/write_coordinator.dart';

import 'subscription_status.dart';

/// يرجع رد السيرفر كـ Map. [bearer] هو access token للمستخدم (أو null).
typedef ApiCall =
    Future<Map<String, Object?>> Function(
      String path,
      Map<String, Object?> body, {
      String? bearer,
    });

/// السيرفر رفض الطلب نفسه (كود غلط أو جلسة منتهية). مش نفس انقطاع الإنترنت.
class AuthRejected implements Exception {
  AuthRejected(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => 'AuthRejected($code): $message';
}

/// يتواصل مع Supabase: كود تأكيد على الإيميل ثم دالة check_subscription.
/// الإعدادات تتحط وقت البناء:
///   --dart-define=SUPABASE_URL=https://xxxx.supabase.co
///   --dart-define=SUPABASE_ANON_KEY=...
/// لو مش متحطة، نظام الاشتراك بيكون مقفول والتطبيق يشتغل زي الأول.
class SubscriptionService {
  SubscriptionService({
    required this.directory,
    this.cipher,
    ApiCall? api,
    DateTime Function()? clock,
    this.enabled = _configured,
  }) : _api = api ?? _httpApi,
       _clock = clock ?? DateTime.now;

  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const _configured = _url != '' && _key != '';

  final Directory directory;
  final OfficeCipher? cipher;
  final _sessionChanges = WriteCoordinator();
  final bool enabled;
  final ApiCall _api;
  final DateTime Function() _clock;

  late final Database _db = _open();
  void close() => _db.close();
  Database _open() {
    final file = File(p.join(directory.path, 'subscription.sqlite'));
    final db = cipher?.open(file) ?? sqlite3.open(file.path);
    db.execute(
      'CREATE TABLE IF NOT EXISTS sessions (staff TEXT PRIMARY KEY, data TEXT NOT NULL)',
    );
    db.execute(
      'CREATE TABLE IF NOT EXISTS clocks (staff TEXT PRIMARY KEY, seen INTEGER, locked INTEGER)',
    );
    return db;
  }

  Future<Map<String, Object?>> _user(String staffId) async {
    final rows = _db.select('SELECT data FROM sessions WHERE staff=?', [
      staffId,
    ]);
    return rows.isEmpty
        ? {}
        : jsonDecode(rows.single['data'] as String) as Map<String, Object?>;
  }

  Future<void> _saveUser(String staffId, Map<String, Object?> user) async {
    _db.execute('INSERT OR REPLACE INTO sessions VALUES (?,?)', [
      staffId,
      jsonEncode(user),
    ]);
  }

  bool clockValid(String id, DateTime now) {
    final t = now.millisecondsSinceEpoch;
    final rows = _db.select('SELECT seen,locked FROM clocks WHERE staff=?', [
      id,
    ]);
    if (rows.isEmpty || rows.single['locked'] == 1) return false;
    final seen = rows.single['seen'] as int;
    if (t < seen) {
      _db.execute('UPDATE clocks SET locked=1 WHERE staff=?', [id]);
      return false;
    }
    if (t > seen) {
      _db.execute('UPDATE clocks SET seen=? WHERE staff=?', [t, id]);
    }
    return true;
  }

  /// الإيميل المؤكد لهذا المستخدم (staffId) على الجهاز، أو null.
  Future<String?> emailFor(String staffId) async {
    final email = (await _user(staffId))['email'];
    return email is String && email.isNotEmpty ? email : null;
  }

  /// يوحّد الإيميل: حروف صغيرة بدون مسافات. null لو الشكل غلط.
  static String? normalizeEmail(String input) {
    final s = input.trim().toLowerCase();
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s) ? s : null;
  }

  /// يبعت كود التأكيد للإيميل. يرمي لو الإيميل غلط أو السيرفر رفض أو مفيش نت.
  Future<void> requestCode(String email) async {
    final e = normalizeEmail(email);
    if (e == null) throw ArgumentError('bad email');
    await _api('auth/v1/otp', {'email': e, 'create_user': true});
  }

  /// يتأكد من الكود. لو صح يحفظ الإيميل والجلسة لهذا المستخدم ويرجع true.
  /// لو الكود غلط أو منتهي يرجع false. أي خطأ تاني (شبكة) يترمي.
  Future<bool> verifyCode(String staffId, String email, String code) =>
      _sessionChanges.run(() => _verify(staffId, email, code));

  Future<bool> _verify(String staffId, String email, String code) async {
    final e = normalizeEmail(email);
    final t = code.replaceAll(RegExp(r'\s'), '');
    if (e == null || !RegExp(r'^\d{6,8}$').hasMatch(t)) return false;
    final Map<String, Object?> reply;
    try {
      reply = await _api('auth/v1/verify', {
        'type': 'email',
        'email': e,
        'token': t,
      });
    } on AuthRejected {
      return false;
    }
    final refresh = reply['refresh_token'];
    if (refresh is! String || refresh.isEmpty) return false;
    await _saveUser(staffId, {'email': e, 'refresh_token': refresh});
    return true;
  }

  /// آخر حالة محفوظة بدون اتصال.
  Future<SubscriptionStatus> cached(String staffId) async {
    final status = (await _user(staffId))['status'];
    return status is Map
        ? SubscriptionStatus.fromJson(Map<String, Object?>.from(status))
        : SubscriptionStatus.unknownStatus;
  }

  /// فصل الحساب من الجهاز (يحتاج كود جديد).
  Future<void> signOut(String staffId) async => _saveUser(staffId, {});

  /// يفحص السيرفر ويحفظ النتيجة. لو مفيش إنترنت يرجع المحفوظ.
  Future<SubscriptionStatus> refresh(String staffId, {String? activation}) =>
      _sessionChanges.run(() => _refresh(staffId, activation));

  Future<SubscriptionStatus> _refresh(
    String staffId,
    String? activation,
  ) async {
    final user = await _user(staffId);
    final email = user['email'];
    final refreshToken = user['refresh_token'];
    if (email is! String || refreshToken is! String) {
      return SubscriptionStatus.unknownStatus;
    }
    final old = await cached(staffId);
    final Map<String, Object?> reply;
    try {
      final session = await _api('auth/v1/token?grant_type=refresh_token', {
        'refresh_token': refreshToken,
      });
      final access = session['access_token'];
      final next = session['refresh_token'];
      if (access is! String || next is! String) return old;
      // التوكن بيتجدد كل مرة، لازم نحفظ الجديد.
      await _saveUser(staffId, {...user, 'refresh_token': next});
      if (activation != null) {
        reply = await _api('rest/v1/rpc/redeem_activation', {
          'p_code': activation.trim(),
        }, bearer: access);
      } else {
        reply = await _api(
          'rest/v1/rpc/check_subscription',
          {},
          bearer: access,
        );
      }
    } on AuthRejected catch (e) {
      if (activation != null) rethrow;
      // الجلسة انتهت أو اتلغت: لازم تأكيد جديد بكود.
      if (e.code == 400 || e.code == 401 || e.code == 403) {
        await signOut(staffId);
        return SubscriptionStatus.unknownStatus;
      }
      return old;
    } catch (_) {
      if (activation != null) rethrow;
      return old;
    }
    final now = _clock();
    final state = switch (reply['status']) {
      'active' => SubscriptionState.active,
      'expired' => SubscriptionState.expired,
      'not_found' => SubscriptionState.notFound,
      _ => null,
    };
    if (state == null) return old;
    final expires = reply['expires_at'] is String
        ? DateTime.tryParse(reply['expires_at']! as String)?.toLocal()
        : null;
    final fresh = SubscriptionStatus(
      state: state,
      expiresAt: expires,
      serverTime: DateTime.tryParse(reply['server_time']?.toString() ?? ''),
      checkedAt: now,
    );
    final latest = await _user(staffId);
    latest['status'] = fresh.toJson();
    await _saveUser(staffId, latest);
    _db.execute('INSERT OR REPLACE INTO clocks VALUES (?,?,0)', [
      staffId,
      now.millisecondsSinceEpoch,
    ]);
    return fresh;
  }

  static Future<Map<String, Object?>> _httpApi(
    String path,
    Map<String, Object?> body, {
    String? bearer,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .postUrl(Uri.parse('$_url/$path'))
          .timeout(const Duration(seconds: 8));
      req.headers
        ..set('apikey', _key)
        ..contentType = ContentType.json;
      if (bearer != null) req.headers.set('Authorization', 'Bearer $bearer');
      req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 10));
      final text = await utf8
          .decodeStream(res)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 400 ||
          res.statusCode == 401 ||
          res.statusCode == 403 ||
          res.statusCode == 422) {
        throw AuthRejected(res.statusCode, text);
      }
      if (res.statusCode != 200) {
        throw HttpException('status ${res.statusCode}');
      }
      final decoded = jsonDecode(text);
      return decoded is Map<String, Object?> ? decoded : {};
    } finally {
      client.close(force: true);
    }
  }
}
