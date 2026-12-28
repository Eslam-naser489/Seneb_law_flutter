import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/features/auth/account_auth.dart';
import 'package:seneb_law/features/auth/account_office.dart';
import 'package:seneb_law/core/security/pin_hasher.dart';
import 'package:seneb_law/features/subscription/subscription_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = 'https://example.test';
  final alice = VerifiedAccount('alice', 'alice@example.org', 'a' * 64);
  final bob = VerifiedAccount('bob', 'bob@example.org', 'b' * 64);
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('seneb-auth-');
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('server identity is required before an OTP opens any data', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final calls = <String>[];
    final auth = AccountAuth(
      api: (path, body, {bearer}) async {
        calls.add(path);
        if (path == 'auth/v1/otp') {
          expect(body['create_user'], calls.length == 2);
          return {};
        }
        if (path == 'auth/v1/verify') {
          return {'access_token': 'verified', 'refresh_token': 'session'};
        }
        expect(bearer, 'verified');
        return {'id': alice.id, 'email': alice.email, 'key': alice.secret};
      },
    );
    await auth.sendCode(alice.email, create: false);
    await auth.sendCode(alice.email, create: true);
    final account = await auth.verify(alice.email, '123456');
    expect(account.id, alice.id);
    expect(calls.last, 'rest/v1/rpc/seneb_account');
  });

  test(
    'restart rotates saved token, reuses device and clears a revoked session',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final actions = <String>[];
      final ids = <String>{};
      var revoked = false;
      var counter = 0;
      AccountAuth app() => AccountAuth(
        api: (path, body, {bearer}) async {
          if (path.startsWith('auth/v1/token')) {
            if (counter > 0) expect(body['refresh_token'], 'r$counter');
            counter++;
            return {'access_token': 'token', 'refresh_token': 'r$counter'};
          }
          actions.add(body['p_action'] as String);
          ids.add(body['p_device'] as String);
          if (revoked) throw AuthRejected(403, 'session_revoked');
          return {'id': alice.id, 'email': alice.email, 'key': alice.secret};
        },
      );
      await app().password(alice.email, 'example');
      expect((await app().resume())!.id, alice.id);
      revoked = true;
      expect(await app().resume(), isNull);
      expect(await app().resume(), isNull);
      expect(actions, ['login', 'resume', 'resume']);
      expect(ids, hasLength(1));
    },
  );

  test(
    'password update needs a fresh matching OTP and signs out other sessions',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final calls = <String>[];
      final auth = AccountAuth(
        api: (path, body, {bearer}) async {
          calls.add(path);
          if (path == 'auth/v1/verify') {
            if (body['token'] != '12345678') throw AuthRejected(403, 'expired');
            return {
              'access_token': 'fresh',
              'refresh_token': 'new',
              'user': {'email': alice.email},
            };
          }
          if (path == 'rest/v1/rpc/seneb_account') {
            if (bearer == 'fresh') expect(body['p_action'], 'reset');
            return {'id': alice.id, 'email': alice.email, 'key': alice.secret};
          }
          if (path.startsWith('auth/v1/token')) {
            return {'access_token': 'first', 'refresh_token': 'r1'};
          }
          expect(bearer, 'fresh');
          return {};
        },
      );
      await auth.password(alice.email, 'password');
      await expectLater(
        auth.secureAccount('00000000', password: 'another12345'),
        throwsA(isA<AuthRejected>()),
      );
      expect(calls, isNot(contains('auth/v1/user')));
      await auth.secureAccount('12345678', password: 'another12345');
      expect(calls.sublist(calls.length - 3), [
        'auth/v1/user',
        'rest/v1/rpc/seneb_account',
        'auth/v1/logout?scope=others',
      ]);
      await auth.signOut();
      expect(await AccountAuth().resume(), isNull);
    },
  );

  test('saved link authenticates the account and refuses tampering', () async {
    final store = AccountOffice(root, alice, serverUrl: server);
    await store.save(root, 'private test phrase');
    await File('${root.path}/seneb_law_db.sqlite').create();
    expect((await store.saved())!.$2, 'private test phrase');
    expect(await AccountOffice(root, bob, serverUrl: server).saved(), isNull);
    expect(
      await AccountOffice(
        root,
        alice,
        serverUrl: 'https://other.example.test',
      ).saved(),
      isNull,
    );
    final file =
        Directory('${root.path}/account-links').listSync().single as File;
    final bytes = await file.readAsBytes();
    bytes.last ^= 1;
    await file.writeAsBytes(bytes);
    await expectLater(store.saved(), throwsA(anything));
  });

  test(
    'new encrypted office reopens the same staff profile only for its account',
    () async {
      final store = AccountOffice(root, alice, serverUrl: server);
      final phrase = store.generatedPhrase;
      expect(PinHasher.valid(store.ownerPin), isTrue);
      final folder = store.officeFor(phrase);
      final first = await store.open(folder, phrase, newOwner: 'Alice');
      final id = first.access.session!.person.id;
      await first.access.linkAccount(store.fingerprint);
      await first.close();
      final other = await AccountOffice(root, bob, serverUrl: server).open(folder, phrase);
      expect(other.access.session, isNull);
      await other.close();
      final second = await store.open(folder, phrase);
      expect(second.access.session!.person.id, id);
      await second.close();
    },
  );
}
