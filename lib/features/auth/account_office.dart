import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart'
    show AesGcm, SecretBox, SecretKey;
import 'package:path/path.dart' as p;

import '../../core/database/app_repository.dart';
import '../../core/database/database.dart';
import '../../core/notifications/app_reminders.dart';
import '../../core/storage/office_cipher.dart';
import '../subscription/subscription_service.dart';
import 'account_auth.dart';
import '../sync/office_cloud.dart';
import '../sync/office_store.dart';
import '../sync/office_sync.dart';
import '../lawyers/domain/office_models.dart';

String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

class AccountOffice {
  AccountOffice(
    this.root,
    this.account, {
    String serverUrl = SubscriptionService.url,
  }) : _serverUrl = serverUrl;
  final Directory root;
  final VerifiedAccount account;
  final String _serverUrl;
  late final _identity = _digest(
    '${Uri.parse(_serverUrl).origin}:${account.id}',
  );
  late final _links = Directory(p.join(root.path, 'account-links'));
  late final _file = File(p.join(_links.path, '$_identity.bin'));
  late final _secret = SecretKey(
    sha256.convert(utf8.encode(account.secret)).bytes,
  );
  String get fingerprint => _digest('link:$_identity:${account.secret}');
  String get generatedPhrase => _digest('vault:$_identity:${account.secret}');
  String get ownerPin =>
      (int.parse(
                _digest('admin:$_identity:${account.secret}').substring(0, 14),
                radix: 16,
              ) %
              1000000000000)
          .toString()
          .padLeft(12, '0');
  Directory officeFor(String phrase) =>
      Directory(p.join(root.path, 'offices', _digest(phrase)));
  Directory get recovered => Directory(p.join(root.path, 'recovered-office'));
  File _database(Directory folder) =>
      File(p.join(folder.path, 'seneb_law_db.sqlite'));
  Future<Directory?> legacy() async {
    if (await _database(recovered).exists()) return recovered;
    if (await _database(root).exists()) return root;
    return null;
  }

  // The local file contains only an authenticated, encrypted locator. The
  // office passphrase never travels to Supabase.
  Future<void> save(Directory folder, String phrase) async {
    await _links.create(recursive: true);
    final location = p.equals(folder.path, root.path)
        ? 'legacy'
        : p.equals(folder.path, recovered.path)
        ? 'recovered'
        : 'office';
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(jsonEncode([location, phrase])),
      secretKey: _secret,
      aad: utf8.encode(_identity),
    );
    final pending = File('${_file.path}.tmp');
    await pending.writeAsBytes(box.concatenation(), flush: true);
    await pending.rename(_file.path);
  }

  Future<(Directory, String)?> saved() async {
    if (!await _file.exists()) return null;
    final box = SecretBox.fromConcatenation(
      await _file.readAsBytes(),
      nonceLength: 12,
      macLength: 16,
    );
    final data = await AesGcm.with256bits().decrypt(
      box,
      secretKey: _secret,
      aad: utf8.encode(_identity),
    );
    final values = (jsonDecode(utf8.decode(data)) as List).cast<String>();
    final folder = switch (values.first) {
      'legacy' => root,
      'recovered' => recovered,
      'office' => officeFor(values.last),
      _ => throw const FormatException(),
    };
    if (!await _database(folder).exists()) return null;
    return (folder, values.last);
  }

  Future<OpenOffice?> restoreCloud(OfficeCloud cloud) async {
    final head = await cloud.head();
    if (head['revision'] == 0) return null;
    final folder = officeFor(generatedPhrase);
    if (await _database(folder).exists()) {
      final local = await open(folder, generatedPhrase);
      if (local.access.session?.role == OfficeRole.owner) return local;
      await local.close();
      throw OfficeConflict();
    }
    final snapshot = await cloud.read(head);
    final stage = await root.createTemp('restore-');
    try {
      final db = AppDatabase.secured(stage, OfficeCipher(generatedPhrase));
      try {
        await OfficeStore(
          db,
          snapshot['owner'] as String,
          accountId: account.id,
        ).seed(head['revision'] as int, snapshot);
        final access = OfficeAccess(AppRepository(db, storageRoot: stage));
        try {
          if (!await access.signInLinked(fingerprint) ||
              access.session?.role != OfficeRole.owner ||
              access.session?.person.id != snapshot['owner']) {
            throw OfficeConflict();
          }
        } finally {
          access.dispose();
        }
      } finally {
        await db.close();
      }
      await folder.parent.create(recursive: true);
      if (await folder.exists()) throw OfficeConflict();
      await stage.rename(folder.path);
      return await open(folder, generatedPhrase);
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  Future<OpenOffice> open(
    Directory folder,
    String phrase, {
    String? newOwner,
  }) async {
    final cipher = OfficeCipher(phrase);
    final file = _database(folder);
    if (newOwner == null && !await file.exists()) {
      throw const FileSystemException('Missing database');
    }
    final db = AppDatabase.secured(folder, cipher);
    final repo = AppRepository(db, storageRoot: folder);
    final access = OfficeAccess(repo);
    try {
      await repo.initialize();
      if (newOwner != null && await access.needsOwnerSetup()) {
        await access.bootstrapOwner(newOwner, ownerPin);
      }
      if (!await access.signInLinked(fingerprint) && newOwner != null) {
        final owner = (await access.unlockProfiles()).single;
        await access.signIn(owner.id, ownerPin);
      }
      return OpenOffice(db, access, folder, phrase);
    } catch (_) {
      access.dispose();
      await db.close();
      rethrow;
    }
  }
}

class OpenOffice {
  OpenOffice(this.db, this.access, this.folder, this.phrase);
  final AppDatabase db;
  final OfficeAccess access;
  final Directory folder;
  final String phrase;
  AppReminders? _reminders;
  SubscriptionService? _subscriptions;
  OfficeSync? sync;

  Future<SubscriptionService> connect(
    AccountOffice accountOffice,
    AccountAuth auth,
  ) async {
    final session = access.session!;
    await access.linkAccount(accountOffice.fingerprint);
    await accountOffice.save(folder, phrase);
    final service = SubscriptionService(
      directory: folder,
      cipher: db.officeCipher,
    );
    final account = accountOffice.account;
    _subscriptions = service;
    await service.useLogin(session.person.id, account.email, auth.accessToken);
    _reminders = AppReminders(db, access)..start();
    if (session.role == OfficeRole.owner) {
      sync = OfficeSync(
        OfficeStore(db, session.person.id, accountId: account.id),
        OfficeCloud.connected(account, auth),
      )..start();
    }
    return service;
  }

  Future<void> close() async {
    await sync?.close();
    access.dispose();
    await _reminders?.dispose();
    await _subscriptions?.closeAfterRequests();
    await db.close();
  }
}
