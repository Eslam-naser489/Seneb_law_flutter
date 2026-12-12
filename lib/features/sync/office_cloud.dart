import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart'
    show AesGcm, SecretKey, SecretBox;
import '../auth/account_auth.dart';

typedef Json = Map<String, dynamic>;
typedef Request = Future<Json> Function(Json);

class StaleSnapshot implements Exception {}

class OfficeConflict implements Exception {}

class OfficeTooLarge implements Exception {}

class OfficeCloud {
  OfficeCloud(this.account, this.request);
  factory OfficeCloud.connected(VerifiedAccount account, AccountAuth auth) =>
      OfficeCloud(
        account,
        (body) async => auth.api('rest/v1/rpc/seneb_sync', {
          'p_request': body,
        }, bearer: await auth.accessToken()),
      );

  final VerifiedAccount account;
  final Request request;
  static const chunk = 524288;
  Future<Json> _call(Json body) async {
    final result = await request(body);
    if (result['stale'] == true) throw StaleSnapshot();
    if (result['revision'] is! int) throw const FormatException();
    return result;
  }

  Future<Json> head() => _call({'op': 'head'});

  Future<Json> read(Json head) async {
    final rev = head['revision'] as int;
    final count = head['parts'] as int;
    if (count < 1 || count > 96) throw const FormatException();
    final buffer = StringBuffer();
    for (var i = 0; i < count; i++) {
      final part = await _call({'op': 'read', 'revision': rev, 'part': i});
      buffer.write(part['data'] as String);
    }
    final value = buffer.toString();
    final user = account;
    return Isolate.run(() => _open(user, rev, value));
  }

  Future<int> write(int rev, Json data) async {
    final user = account;
    final value = await Isolate.run(() => _seal(user, rev + 1, data));
    if (value.length > chunk * 96) throw OfficeTooLarge();
    var parts = 0;
    for (var i = 0; i < value.length; i += chunk) {
      await _call({
        'op': 'write',
        'revision': rev,
        'part': parts++,
        'data': value.substring(
          i,
          i + chunk > value.length ? value.length : i + chunk,
        ),
      });
    }
    final result = await _call({
      'op': 'commit',
      'revision': rev,
      'parts': parts,
    });
    if (result['revision'] != rev + 1) throw const FormatException();
    return rev + 1;
  }

  static SecretKey _key(VerifiedAccount user) => SecretKey(
    sha256
        .convert(utf8.encode('seneb-sync-v1:${user.id}:${user.secret}'))
        .bytes,
  );
  static Future<String> _seal(VerifiedAccount user, int rev, Json data) async {
    final box = await AesGcm.with256bits().encrypt(
      gzip.encode(utf8.encode(jsonEncode(data))),
      secretKey: _key(user),
      aad: utf8.encode('${user.id}:$rev'),
    );
    return base64Encode(box.concatenation());
  }

  static Future<Json> _open(VerifiedAccount user, int rev, String data) async {
    final box = SecretBox.fromConcatenation(
      base64Decode(data),
      nonceLength: 12,
      macLength: 16,
    );
    final bytes = await AesGcm.with256bits().decrypt(
      box,
      secretKey: _key(user),
      aad: utf8.encode('${user.id}:$rev'),
    );
    return jsonDecode(utf8.decode(gzip.decode(bytes))) as Json;
  }
}
