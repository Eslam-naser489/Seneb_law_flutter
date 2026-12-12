import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import '../../core/database/database.dart';
import 'office_cloud.dart';

typedef Rows = Map<String, Json>;

class OfficeSnapshot {
  OfficeSnapshot(this.rows);
  final Rows rows;
  late final Map<String, String> hashes = {
    for (final e in rows.entries)
      e.key: sha256.convert(utf8.encode(jsonEncode(e.value))).toString(),
  };
}

class OfficeStore {
  OfficeStore(this.db, this.owner, {required this.accountId});
  final String accountId;
  String get _baseKey => '$accountId:$owner';
  final AppDatabase db;
  final String owner;
  late final tables = [
    for (final t in db.allTables) t.actualTableName,
    'seneb_backup_files',
  ];
  final _columns = <String, List<String>>{};
  static String key(String table, String id) => '$table:$id';

  Future<void> init() async {
    if (_columns.length == tables.length) return;
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS seneb_sync_base (owner TEXT PRIMARY KEY, revision INTEGER NOT NULL, hashes TEXT NOT NULL)',
    );
    for (final name in tables) {
      final fields = await db.customSelect('PRAGMA table_info("$name")').get();
      _columns[name] = fields.map((r) => r.read<String>('name')).toList()
        ..sort();
      if (!_columns[name]!.contains('id')) throw const FormatException();
    }
  }

  Future<(int, Json)> base() async {
    final row = await db
        .customSelect(
          'SELECT * FROM seneb_sync_base WHERE owner=?',
          variables: [Variable.withString(_baseKey)],
        )
        .getSingleOrNull();
    return row == null
        ? (0, <String, dynamic>{})
        : (
            row.read<int>('revision'),
            jsonDecode(row.read<String>('hashes')) as Json,
          );
  }

  Future<void> remember(int revision, OfficeSnapshot snapshot) =>
      db.customStatement(
        'INSERT OR REPLACE INTO seneb_sync_base VALUES(?,?,?)',
        [_baseKey, revision, jsonEncode(snapshot.hashes)],
      );

  Future<OfficeSnapshot> capture() async {
    final rows = <String, Json>{};
    for (final table in tables) {
      final result = await db
          .customSelect('SELECT * FROM "$table" ORDER BY rowid')
          .get();
      for (final row in result) {
        final data = <String, dynamic>{};
        for (final field in _columns[table]!) {
          final v = row.data[field];
          data[field] = v is Uint8List ? {'blob': base64Encode(v)} : v;
        }
        if (table == 'case_documents') data['source_file_path'] = null;
        rows[key(table, data['id'] as String)] = data;
      }
    }
    _verify(rows);
    return OfficeSnapshot(rows);
  }

  void _verify(Rows rows) {
    if (rows[key('office_lawyers', owner)]?['role'] != 'OWNER') {
      throw OfficeConflict();
    }
    for (final e in rows.entries) {
      if (e.key.startsWith('seneb_backup_files:')) {
        final bytes = base64Decode((e.value['bytes'] as Map)['blob'] as String);
        final digest = sha256.convert(bytes).toString();
        final checksum =
            rows[key('case_documents', e.value['id'] as String)]?['checksum'];
        if (digest != e.value['digest'] ||
            (checksum != null && digest != checksum)) {
          throw const FormatException('Invalid attachment digest');
        }
      }
      if (e.key.startsWith('case_documents:') &&
          !rows.containsKey(
            key('seneb_backup_files', e.value['id'] as String),
          )) {
        throw const FormatException('Pending attachment');
      }
    }
  }

  Json pack(OfficeSnapshot s) => {
    'schema': db.schemaVersion,
    'owner': owner,
    'rows': s.rows,
  };
  OfficeSnapshot unpack(Json data) {
    if (data['schema'] != db.schemaVersion || data['owner'] != owner) {
      throw OfficeConflict();
    }
    final rows = (data['rows'] as Map).cast<String, Json>();
    for (final entry in rows.entries) {
      final table = entry.key.split(':').first;
      final fields = _columns[table];
      if (fields == null ||
          entry.key != key(table, entry.value['id'] as String) ||
          fields.length != entry.value.length ||
          !fields.every(entry.value.containsKey)) {
        throw const FormatException();
      }
    }
    _verify(rows);
    return OfficeSnapshot(rows);
  }

  // Reconcile against the last shared generation, never against device clocks.
  Future<void> merge(
    OfficeSnapshot local,
    OfficeSnapshot remote,
    Json base, {
    bool seed = false,
  }) async {
    final changes = <String>{};
    final localFinance = <String>{}, remoteFinance = <String>{};
    const finance = {
      'client_ledger_entries',
      'payment_allocations',
      'financial_receipts',
      'fee_agreements',
      'installments',
      'legacy_classifications',
    };
    for (final k in {...base.keys, ...local.rows.keys, ...remote.rows.keys}) {
      final a = local.hashes[k], b = remote.hashes[k];
      if (a == b) continue;
      if (finance.contains(k.split(':').first)) {
        if (a != base[k]) localFinance.add(k);
        if (b != base[k]) remoteFinance.add(k);
      }
      if (b == base[k]) continue;
      if (a != base[k]) throw OfficeConflict();
      changes.add(k);
    }
    // Concurrent independent allocations may exceed a shared balance.
    if (localFinance.isNotEmpty && remoteFinance.isNotEmpty) {
      throw OfficeConflict();
    }
    if (changes.isEmpty) return;
    await db.customStatement('PRAGMA defer_foreign_keys=ON');
    if (seed) {
      // Only an empty database may import immutable pre-migration treasury history.
      await db.customStatement('DROP TRIGGER IF EXISTS legacy_insert');
    }
    for (final table in tables.reversed) {
      for (final k in changes.where(
        (k) => k.startsWith('$table:') && !remote.rows.containsKey(k),
      )) {
        await db.customStatement('DELETE FROM "$table" WHERE id=?', [
          local.rows[k]!['id'],
        ]);
      }
    }
    for (final table in tables) {
      final fields = _columns[table]!;
      for (final k in remote.rows.keys.where(
        (k) => k.startsWith('$table:') && changes.contains(k),
      )) {
        final row = remote.rows[k]!;
        Object? value(String field) {
          final v = row[field];
          return v is Map ? base64Decode(v['blob'] as String) : v;
        }

        if (local.rows.containsKey(k)) {
          final cols = fields.where((f) => f != 'id');
          await db.customStatement(
            'UPDATE "$table" SET ${cols.map((f) => '"$f"=?').join(',')} WHERE id=?',
            [...cols.map(value), row['id']],
          );
        } else {
          await db.customStatement(
            'INSERT INTO "$table" (${fields.map((f) => '"$f"').join(',')}) VALUES (${fields.map((_) => '?').join(',')})',
            fields.map(value).toList(),
          );
        }
      }
    }
    if (seed) await installSprintZeroGuards(db);
    if ((await db.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
      throw OfficeConflict();
    }
    db.markTablesUpdated(db.allTables.toSet());
  }

  Future<void> seed(int revision, Json data) async {
    await init();
    final remote = unpack(data);
    await db.transaction(() async {
      // New files already contain three templates created by installReportGuards.
      await db.customStatement(
        "DELETE FROM report_templates WHERE id IN ('postponement','judgment','memorandum')",
      );
      for (final t in tables) {
        if ((await db.customSelect('SELECT 1 FROM "$t" LIMIT 1').get())
            .isNotEmpty) {
          throw OfficeConflict();
        }
      }
      await merge(OfficeSnapshot({}), remote, {}, seed: true);
      await remember(revision, remote);
    });
  }
}
