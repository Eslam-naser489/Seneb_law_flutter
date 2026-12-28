import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/features/subscription/subscription_controller.dart';
import 'package:seneb_law/features/subscription/subscription_service.dart';
import 'package:seneb_law/features/subscription/subscription_status.dart';

void main() {
  final t0 = DateTime(2026, 12, 2, 12);

  group('status', () {
    SubscriptionStatus active({int days = 30, DateTime? checked}) =>
        SubscriptionStatus(
          state: SubscriptionState.active,
          expiresAt: t0.add(Duration(days: days)),
          checkedAt: checked ?? t0,
        );

    test('active and fresh can edit', () {
      expect(active().canEditAt(t0.add(const Duration(days: 1))), isTrue);
    });
    test('expired date is read-only', () {
      expect(
        active(days: 3).canEditAt(t0.add(const Duration(days: 4))),
        isFalse,
      );
    });
    test('offline longer than 14 days is read-only', () {
      final s = active(days: 90);
      expect(s.canEditAt(t0.add(const Duration(days: 13))), isTrue);
      expect(s.canEditAt(t0.add(const Duration(days: 15))), isFalse);
    });
    test('clock moved back is read-only', () {
      expect(active().canEditAt(t0.subtract(const Duration(days: 3))), isFalse);
    });
    test('expired/notFound/unknown are read-only', () {
      for (final s in SubscriptionState.values.where(
        (s) => s != SubscriptionState.active,
      )) {
        expect(
          SubscriptionStatus(
            state: s,
            expiresAt: t0.add(const Duration(days: 9)),
            checkedAt: t0,
          ).canEditAt(t0),
          isFalse,
        );
      }
    });
    test('json round trip', () {
      final back = SubscriptionStatus.fromJson(active().toJson());
      expect(back.state, SubscriptionState.active);
      expect(back.expiresAt, active().expiresAt);
    });
  });

  group('client configuration', () {
    const url = 'https://example.test';
    const key = 'sb_publishable_example';
    String legacyKey(String role) {
      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'role': role})))
          .replaceAll('=', '');
      return 'header.$payload.signature';
    }

    test('allows HTTPS and only public keys', () {
      expect(SubscriptionService.validClientConfiguration(url, key), isTrue);
      expect(
        SubscriptionService.validClientConfiguration(url, legacyKey('anon')),
        isTrue,
      );
      for (final bad in [
        '',
        'sb_secret_example',
        legacyKey('service_role'),
        'bad.jwt.value',
      ]) {
        expect(SubscriptionService.validClientConfiguration(url, bad), isFalse);
      }
    });

    test('rejects insecure or ambiguous destinations', () {
      for (final bad in [
        '',
        'http://example.test',
        'https://user@example.test',
        'https://example.test/path',
        'https://example.test?x=1',
        'https://example.test#fragment',
      ]) {
        expect(SubscriptionService.validClientConfiguration(bad, key), isFalse);
      }
    });
  });

  group('email', () {
    test('normalizes', () {
      expect(
        SubscriptionService.normalizeEmail(' Ahmed@Gmail.com '),
        'ahmed@gmail.com',
      );
      expect(SubscriptionService.normalizeEmail('abc'), isNull);
      expect(SubscriptionService.normalizeEmail('a@b'), isNull);
    });
  });

  group('service', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sub'));
    tearDown(() => dir.deleteSync(recursive: true));

    ApiCall fake({
      required List<String> log,
      bool Function()? online,
      String status = 'active',
      bool goodCode = true,
      bool sessionValid = true,
    }) {
      var n = 0;
      return (path, body, {bearer}) async {
        log.add(path);
        if (online != null && !online()) throw const SocketException('offline');
        if (path == 'auth/v1/otp') {
          expect(body['email'], 'a@b.com');
          return {};
        }
        if (path == 'auth/v1/verify') {
          if (!goodCode || body['token'] != '123456') {
            throw AuthRejected(403, 'bad');
          }
          return {'access_token': 'acc', 'refresh_token': 'r0'};
        }
        if (path.startsWith('auth/v1/token')) {
          if (!sessionValid) throw AuthRejected(400, 'invalid');
          n++;
          return {'access_token': 'acc$n', 'refresh_token': 'r$n'};
        }
        expect(path, 'rest/v1/rpc/check_subscription');
        expect(bearer, startsWith('acc'));
        expect(body, isEmpty);
        return {'status': status, 'expires_at': '2027-01-01T00:00:00Z'};
      };
    }

    test('wrong code is rejected, right code saves email', () async {
      final s = SubscriptionService(
        directory: dir,
        enabled: true,
        api: fake(log: []),
      );
      addTearDown(s.close);
      await s.requestCode(' A@B.com ');
      expect(await s.verifyCode('u1', 'a@b.com', '000000'), isFalse);
      expect(await s.verifyCode('u1', 'a@b.com', 'abc'), isFalse);
      expect(await s.emailFor('u1'), isNull);
      expect(await s.verifyCode('u1', 'a@b.com', '123456'), isTrue);
      expect(await s.emailFor('u1'), 'a@b.com');
      expect(await s.emailFor('u2'), isNull);
    });

    test(
      'redemption uses the authenticated session and rollback stays locked until refresh',
      () async {
        var now = t0;
        final calls = <String>[];
        final auth = fake(log: calls);
        final service = SubscriptionService(
          directory: dir,
          enabled: true,
          clock: () => now,
          api: (path, body, {bearer}) async {
            if (path.endsWith('/redeem_activation')) {
              expect(bearer, startsWith('acc'));
              expect(body, {'p_code': '0123456789abcdef0123456789abcdef'});
              calls.add(path);
              return {'status': 'active', 'expires_at': '2027-01-01T00:00:00Z'};
            }
            return auth(path, body, bearer: bearer);
          },
        );
        addTearDown(service.close);
        await service.verifyCode('staff', 'a@b.com', '123456');
        final controller = SubscriptionController(
          service: service,
          staffId: 'staff',
          clock: () => now,
        );
        addTearDown(controller.dispose);
        await controller.start();
        final previousCalls = calls.length;
        expect(await controller.activate('12345678'), contains('تأكيد البريد'));
        expect(calls.length, previousCalls);
        await controller.activate(' 0123456789ABCDEF0123456789ABCDEF ');
        expect(calls.last, 'rest/v1/rpc/redeem_activation');
        expect(calls, contains('rest/v1/rpc/redeem_activation'));
        now = t0.add(const Duration(hours: 5));
        expect(controller.canEdit, isTrue);
        now = now.subtract(const Duration(seconds: 1));
        expect(controller.canEdit, isFalse);
        now = t0.add(const Duration(hours: 6));
        expect(controller.canEdit, isFalse);
        await controller.refresh();
        expect(controller.canEdit, isTrue);
      },
    );

    test('refresh rotates token, saves, offline falls back', () async {
      var online = true;
      final s = SubscriptionService(
        directory: dir,
        enabled: true,
        clock: () => t0,
        api: fake(log: [], online: () => online),
      );
      addTearDown(s.close);
      expect(await s.refresh('u1'), SubscriptionStatus.unknownStatus);
      await s.verifyCode('u1', 'a@b.com', '123456');
      final fresh = await s.refresh('u1');
      expect(fresh.state, SubscriptionState.active);
      online = false;
      final again = await s.refresh('u1');
      expect(again.state, SubscriptionState.active);
      expect(again.checkedAt, fresh.checkedAt);
      expect(await s.emailFor('u1'), 'a@b.com');
      expect((await s.cached('u2')).state, SubscriptionState.unknown);
    });

    test('rejected session needs a new code', () async {
      var valid = true;
      final s = SubscriptionService(
        directory: dir,
        enabled: true,
        clock: () => t0,
        api: (path, body, {bearer}) =>
            fake(log: [], sessionValid: valid)(path, body, bearer: bearer),
      );
      await s.verifyCode('u1', 'a@b.com', '123456');
      addTearDown(s.close);
      valid = false;
      expect((await s.refresh('u1')).state, SubscriptionState.unknown);
      valid = true;
      expect((await s.refresh('u1')).state, SubscriptionState.unknown);
    });

    test(
      'controller: not_found is read-only, guard resets on dispose',
      () async {
        final service = SubscriptionService(
          directory: dir,
          enabled: true,
          clock: () => t0,
          api: fake(log: [], status: 'not_found'),
        );
        final c = SubscriptionController(
          service: service,
          staffId: 'u1',
          clock: () => t0,
        );
        addTearDown(service.close);
        await c.start();
        expect(await c.sendCode('nope'), isNotNull);
        expect(await c.sendCode('a@b.com'), isNull);
        expect(await c.verify('a@b.com', '999999'), isNotNull);
        expect(SubscriptionGuard.readOnly, isTrue);
        expect(await c.verify('a@b.com', '123456'), isNull);
        expect(c.status.state, SubscriptionState.notFound);
        expect(SubscriptionGuard.readOnly, isTrue);
        c.dispose();
        expect(SubscriptionGuard.readOnly, isFalse);
      },
    );
  });
}
