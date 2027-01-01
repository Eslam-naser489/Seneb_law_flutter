import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import '../../core/storage/write_coordinator.dart';
import 'package:app_links/app_links.dart';
import 'package:crypto/crypto.dart';
import 'package:url_launcher/url_launcher.dart';

import '../subscription/subscription_service.dart';

class VerifiedAccount {
  const VerifiedAccount(this.id, this.email, this.secret);
  final String id, email, secret;
}

class AccountAuth {
  AccountAuth({
    this.api = SubscriptionService.httpApi,
    this.storage = const FlutterSecureStorage(),
    this.configured = SubscriptionService.configured,
  });
  final ApiCall api;
  final bool configured;
  final FlutterSecureStorage storage;
  final _changes = WriteCoordinator();
  static const _deviceKey = 'seneb.installation.v1';
  static const _sessionKey = 'seneb.session.${SubscriptionService.url}';
  static const _offlineKey = '$_sessionKey.offline.v1';
  VerifiedAccount? _verified;
  DateTime? _cachedUntil;
  String? _access;
  DateTime? _expires;
  String? _email;
  String get email => _email!;
  List<Map<String, dynamic>> devices = const [];
  bool _closed = false;

  Future<String> _device() async {
    final existing = await storage.read(key: _deviceKey);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await storage.write(key: _deviceKey, value: id);
    return id;
  }

  Future<Map<String, Object?>> _rpc(String access, String action) async {
    final result = await api('rest/v1/rpc/seneb_account', {
      'p_device': await _device(),
      'p_platform': Platform.isAndroid ? 'Android' : 'Windows',
      'p_action': action,
    }, bearer: access);
    if (result['devices'] is List) {
      devices = (result['devices'] as List).cast<Map<String, dynamic>>();
    }
    return result;
  }

  Future<void> sendCode(String email, {required bool create}) async {
    await api('auth/v1/otp', {'email': email, 'create_user': create});
  }

  Future<VerifiedAccount> verify(
    String email,
    String code, {
    bool reset = false,
  }) async {
    final session = await _verifyCode(email, code);
    return _account(session, action: reset ? 'reset' : 'login');
  }

  Future<Map<String, Object?>> _verifyCode(String email, String code) =>
      api('auth/v1/verify', {'type': 'email', 'email': email, 'token': code});

  Future<VerifiedAccount> password(String email, String password) async =>
      _account(
        await api('auth/v1/token?grant_type=password', {
          'email': email,
          'password': password,
        }),
      );

  Future<void> _remember(Map<String, Object?> session) async {
    final refresh = session['refresh_token'] as String;
    final access = session['access_token'] as String;
    if (refresh.isEmpty || access.isEmpty || _closed) {
      throw const FormatException();
    }
    await storage.write(key: _sessionKey, value: refresh);
    _access = access;
    _expires = DateTime.now().add(
      Duration(seconds: (session['expires_in'] as int? ?? 3600) - 60),
    );
  }

  Future<Map<String, Object?>> _rotate(String refresh) async {
    final session = await api('auth/v1/token?grant_type=refresh_token', {
      'refresh_token': refresh,
    });
    // Store the rotated token before the separate device check, even if the network drops.
    await _remember(session);
    return session;
  }

  Future<VerifiedAccount?> resume() async {
    final refresh = await storage.read(key: _sessionKey);
    if (refresh == null) return null;
    try {
      return await _account(await _rotate(refresh), action: 'resume');
    } on AuthRejected catch (e) {
      if (!isRevoked(e)) rethrow;
      await storage.delete(key: _sessionKey);
      await storage.delete(key: _offlineKey);
      _access = null;
      return null;
    } on SocketException {
      return _offline(refresh);
    } on TimeoutException {
      return _offline(refresh);
    }
  }

  // Bind the short offline window to this installation and refresh token.
  Future<String> _binding(String refresh) async =>
      sha256.convert(utf8.encode('${await _device()}:$refresh')).toString();

  Future<void> _cache(VerifiedAccount account) async {
    if (_expires == _cachedUntil || _closed) return;
    final refresh = await storage.read(key: _sessionKey);
    if (refresh == null) return;
    final now = DateTime.now();
    final limit = now.add(const Duration(hours: 1));
    await storage.write(
      key: _offlineKey,
      value: jsonEncode({
        'binding': await _binding(refresh),
        'from': now.millisecondsSinceEpoch,
        'until': (_expires!.isBefore(limit) ? _expires! : limit)
            .millisecondsSinceEpoch,
        'id': account.id,
        'email': account.email,
        'secret': account.secret,
      }),
    );
    _cachedUntil = _expires;
  }

  Future<VerifiedAccount?> _offline(String refresh) async {
    final raw = await storage.read(key: _offlineKey);
    if (raw == null || _closed) return null;
    final data = jsonDecode(raw) as Map;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (data['binding'] != await _binding(refresh) ||
        now < (data['from'] as int) ||
        now >= (data['until'] as int)) {
      return null;
    }
    _email = data['email'] as String;
    return _verified = VerifiedAccount(
      data['id'] as String,
      email,
      data['secret'] as String,
    );
  }

  static bool isRevoked(AuthRejected e) =>
      e.code == 401 ||
      e.code == 403 ||
      (e.code == 400 &&
          (e.message.contains('refresh_token') ||
              e.message.contains('session_not_found')));

  Future<VerifiedAccount> _account(
    Map<String, Object?> session, {
    String action = 'login',
  }) async {
    final access = session['access_token'] as String;
    final result = await _rpc(access, action);
    final secret = result['key'] as String;
    final id = result['id'] as String;
    final email = SubscriptionService.normalizeEmail(result['email'] as String);
    if (email == null ||
        id.isEmpty ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(secret)) {
      throw const FormatException();
    }
    if (action != 'resume') await _remember(session);
    _email = email;
    if (action == 'reset') await _logoutOthers(access);
    final account = VerifiedAccount(id, email, secret);
    _verified = account;
    await _cache(account);
    return account;
  }

  Future<String> _token() async {
    if (_closed) throw AuthRejected(401, 'signed_out');
    if (_access == null || _expires!.isBefore(DateTime.now())) {
      final refresh = await storage.read(key: _sessionKey);
      if (refresh == null) throw AuthRejected(401, 'signed_out');
      await _rotate(refresh);
    }
    return _access!;
  }

  Future<String> accessToken() => _changes.run(_token);
  Future<void> check() => _changes.run(() async {
    final result = await _rpc(await _token(), 'check');
    final account = _verified;
    if (account != null && result['id'] == account.id) await _cache(account);
  });

  Future<void> _logoutOthers(String access) async {
    await api('auth/v1/logout?scope=others', {}, bearer: access);
  }

  Future<void> secureAccount(String code, {String? password}) =>
      _changes.run(() async {
        final session = await _verifyCode(email, code);
        final access = session['access_token'] as String;
        final user = session['user'] as Map;
        if (SubscriptionService.normalizeEmail(user['email'] as String) !=
            email) {
          throw AuthRejected(403, 'wrong_user');
        }
        if (password != null) {
          await api('auth/v1/user', {'password': password}, bearer: access);
        }
        await _account(session, action: 'reset');
      });

  Future<void> signOut() => _changes.run(() async {
    _closed = true;
    final access = _access;
    _access = null;
    await storage.delete(key: _sessionKey);
    await storage.delete(key: _offlineKey);
    _verified = null;
    if (access == null) return;
    try {
      await _rpc(access, 'logout');
      await api('auth/v1/logout?scope=local', {}, bearer: access);
    } catch (_) {
      // Local sign-out also works offline. The next sign-in reuses the device slot.
    }
  });

  Future<VerifiedAccount> google() async {
    SubscriptionService.requireClientConfiguration();
    final random = Random.secure();
    String encode(List<int> bytes) =>
        base64Url.encode(bytes).replaceAll('=', '');
    final verifier = encode(List.generate(32, (_) => random.nextInt(256)));
    final challenge = encode(sha256.convert(ascii.encode(verifier)).bytes);
    final desktop = Platform.isWindows;
    final callback = Uri.parse(
      desktop
          ? 'http://127.0.0.1:43829/auth/callback'
          : 'com.seneblaw.office://auth/callback',
    );
    final result = Completer<Uri>();
    void receive(Uri uri) {
      if (!result.isCompleted &&
          uri.scheme == callback.scheme &&
          uri.port == callback.port &&
          uri.path == callback.path &&
          uri.host == callback.host &&
          (uri.queryParameters.containsKey('code') ||
              uri.queryParameters.containsKey('error'))) {
        result.complete(uri);
      }
    }

    HttpServer? server;
    StreamSubscription<Uri>? listener;
    try {
      if (desktop) {
        server = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          callback.port,
        );
        server.listen((request) async {
          if (request.method == 'GET' && request.uri.path == callback.path) {
            receive(callback.replace(query: request.uri.query));
            request.response.write('Return to Seneb to continue.');
          } else {
            request.response.statusCode = 404;
          }
          await request.response.close();
        });
      } else {
        listener = AppLinks().uriLinkStream.listen(receive);
      }
      final url = Uri.parse(SubscriptionService.url).replace(
        path: '/auth/v1/authorize',
        queryParameters: {
          'provider': 'google',
          'redirect_to': callback.toString(),
          'code_challenge': challenge,
          'code_challenge_method': 's256',
          'prompt': 'select_account',
        },
      );
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw const HttpException('Browser unavailable');
      }
      final redirect = await result.future.timeout(const Duration(minutes: 3));
      final code = redirect.queryParameters['code'];
      if (code == null || code.isEmpty) throw const FormatException();
      return await _account(
        await api('auth/v1/token?grant_type=pkce', {
          'auth_code': code,
          'code_verifier': verifier,
        }),
      );
    } finally {
      await listener?.cancel();
      await server?.close(force: true);
    }
  }
}
