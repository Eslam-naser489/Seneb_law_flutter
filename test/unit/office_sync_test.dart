import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:seneb_law/features/auth/account_auth.dart';
import 'package:seneb_law/features/auth/account_office.dart';
import 'package:seneb_law/features/sync/office_cloud.dart';
import 'package:seneb_law/features/sync/office_store.dart';
import 'package:seneb_law/features/sync/office_sync.dart';

class Server {
  int revision = 0;
  bool offline = false;
  List<String> committed = [], pending = [];
  Future<Json> call(Json q) async {
    if (offline) throw const SocketException('offline');
    if (q['op'] == 'head') {
      return {'revision': revision, 'parts': committed.length};
    }
    if (q['revision'] != revision) return {'stale': true};
    if (q['op'] == 'read') {
      return {'revision': revision, 'data': committed[q['part']]};
    }
    if (q['op'] == 'write') {
      if (q['part'] == 0) pending = [];
      pending.add(q['data']);
    } else {
      committed = pending;
      revision++;
    }
    return {'revision': revision};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final account = VerifiedAccount('alice', 'alice@example.org', 'a' * 64);
  test('offline restart only reuses a verified session until logout', () async {
    FlutterSecureStorage.setMockInitialValues({});
    var online = true;
    AccountAuth app() => AccountAuth(
      api: (path, body, {bearer}) async {
        if (!online) throw const SocketException('offline');
        if (path.startsWith('auth/')) {
          return {'access_token': 'access', 'refresh_token': 'refresh'};
        }
        return {
          'id': account.id,
          'email': account.email,
          'key': account.secret,
        };
      },
    );
    await app().password(account.email, 'test');
    online = false;
    final resumed = app();
    expect((await resumed.resume())?.id, account.id);
    await resumed.signOut();
    expect(await app().resume(), isNull);
  });
  test(
    'authenticated snapshots reject replay, stale writes and other accounts',
    () async {
      final server = Server();
      final cloud = OfficeCloud(account, server.call);
      await cloud.write(0, {'private': 'Seneb'});
      expect(server.committed.join(), isNot(contains('Seneb')));
      await expectLater(cloud.write(0, {}), throwsA(isA<StaleSnapshot>()));
      final other = OfficeCloud(
        VerifiedAccount('bob', 'bob@example.org', 'a' * 64),
        server.call,
      );
      await expectLater(other.read(await other.head()), throwsA(anything));
      server.revision++;
      await expectLater(cloud.read(await cloud.head()), throwsA(anything));
    },
  );

  test(
    'two encrypted offices restore attachments, merge offline edits and preserve conflicts',
    () async {
      final server = Server();
      final cloud = OfficeCloud(account, server.call);
      final root = await Directory.systemTemp.createTemp('seneb-sync-');
      addTearDown(() => root.delete(recursive: true));
      final store = AccountOffice(root, account, serverUrl: 'https://example.test');
      final first = await store.open(
        store.officeFor(store.generatedPhrase),
        store.generatedPhrase,
        newOwner: 'Alice',
      );
      addTearDown(first.close);
      await first.access.linkAccount(store.fingerprint);
      final owner = first.access.session!.person.id;
      final a = OfficeSync(
        OfficeStore(first.db, owner, accountId: account.id),
        cloud,
      );
      addTearDown(a.close);
      await first.db.customStatement(
        "INSERT INTO clients(id,name) VALUES('client','client A')",
      );
      await first.db.customStatement(
        "INSERT INTO cases(id,client_id,case_number) VALUES('case','client','123')",
      );
      await first.db.customStatement(
        "INSERT INTO sessions(id,case_id,session_date,time_specified,court_location) VALUES('session','case',1900000000,1,'Court')",
      );
      await first.db.customStatement(
        "INSERT INTO case_documents(id,case_id,title,file_path,file_type) VALUES('doc','case','paper','documents/doc.pdf','pdf')",
      );
      await first.db.customStatement(
        "INSERT INTO seneb_backup_files VALUES('doc','.pdf',?,?)",
        [
          sha256.convert([1, 2, 3]).toString(),
          Uint8List.fromList([1, 2, 3]),
        ],
      );
      await a.sync();
      expect(a.value, SyncState.synced);
      final second = (await AccountOffice(
        await root.createTemp('phone'),
        account,
        serverUrl: 'https://example.test',
      ).restoreCloud(cloud))!;
      addTearDown(second.close);
      expect(second.access.session!.person.id, owner);
      expect(
        (await second.db.select(second.db.sessions).getSingle()).timeSpecified,
        isTrue,
      );
      expect(
        (await second.db
                .customSelect('SELECT bytes FROM seneb_backup_files')
                .getSingle())
            .data['bytes'],
        [1, 2, 3],
      );
      final b = OfficeSync(
        OfficeStore(second.db, owner, accountId: account.id),
        cloud,
      );
      addTearDown(b.close);
      server.offline = true;
      await second.db.customStatement(
        "INSERT INTO clients(id,name) VALUES('phone','offline')",
      );
      await b.sync();
      expect(b.value, SyncState.failed);
      server.offline = false;
      await first.db.customStatement(
        "INSERT INTO clients(id,name) VALUES('desktop','online')",
      );
      await a.sync();
      await b.sync();
      expect(b.value, SyncState.synced);
      await a.sync();
      expect((await first.db.select(first.db.clients).get()).length, 3);
      expect((await second.db.select(second.db.clients).get()).length, 3);
      for (final office in [first, second]) {
        await office.db.customStatement(
          "UPDATE clients SET name=? WHERE id='client'",
          [office == first ? 'one' : 'two'],
        );
      }
      await a.sync();
      await b.sync();
      expect(b.value, SyncState.conflict);
      expect(
        (await second.db
                .customSelect("SELECT name FROM clients WHERE id='client'")
                .getSingle())
            .data['name'],
        'two',
      );
      expect(server.revision, 4);
      await first.db.customStatement(
        "UPDATE seneb_backup_files SET digest='bad'",
      );
      await a.syncNow();
      expect(a.value, SyncState.failed);
      expect(server.revision, 4);
    },
  );
}
