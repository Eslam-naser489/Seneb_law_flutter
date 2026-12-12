import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'office_cloud.dart';
import 'office_store.dart';

enum SyncState { waiting, running, synced, conflict, tooLarge, failed }

class OfficeSync extends ValueNotifier<SyncState> {
  OfficeSync(this.store, this.cloud) : super(SyncState.waiting);
  final OfficeStore store;
  final OfficeCloud cloud;
  Timer? _timer, _debounce;
  StreamSubscription<Object?>? _changes;
  Future<void>? _running;
  bool _closed = false;
  int _generation = 0;
  int _uploaded = -1;
  DateTime? lastSuccess;

  void start() {
    _changes = store.db.tableUpdates().listen((_) {
      _generation++;
      if (_closed) return;
      if (_running == null) value = SyncState.waiting;
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 3), sync);
    });
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => sync());
    unawaited(sync());
  }

  Future<void> sync() {
    if (_closed) return Future.value();
    return _running ??= _run().whenComplete(() => _running = null);
  }

  Future<void> syncNow() async {
    await _running;
    _uploaded = -1;
    await sync();
  }

  Future<void> _run() async {
    value = SyncState.running;
    final generation = _generation;
    try {
      await store.init();
      final (revision, hashes) = await store.base();
      final head = await cloud.head();
      final current = head['revision'] as int;
      if (current < revision) throw OfficeConflict();
      if (current != revision || generation != _uploaded || _changes == null) {
        final remote = current == revision
            ? null
            : store.unpack(await cloud.read(head));
        if (_closed) return;
        final snapshot = await store.db.transaction(() async {
          final local = await store.capture();
          if (remote == null) return local;
          await store.merge(local, remote, hashes);
          await store.remember(current, remote);
          return store.capture();
        });
        if (_closed) return;
        if (!mapEquals<String, dynamic>(
          snapshot.hashes,
          remote?.hashes ?? hashes,
        )) {
          final version = await cloud.write(current, store.pack(snapshot));
          await store.remember(version, snapshot);
        }
        _uploaded = generation;
      }
      lastSuccess = DateTime.now();
      value = generation == _generation ? SyncState.synced : SyncState.waiting;
    } on OfficeConflict {
      value = SyncState.conflict;
    } on OfficeTooLarge {
      value = SyncState.tooLarge;
    } on SqliteException catch (e) {
      value = e.resultCode == 19 ? SyncState.conflict : SyncState.failed;
    } catch (_) {
      value = SyncState.failed;
    } finally {
      if (!_closed && generation != _generation) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(seconds: 3), sync);
      }
    }
  }

  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    _debounce?.cancel();
    await _changes?.cancel();
    await _running;
    dispose();
  }
}
