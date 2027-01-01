/// Brings the files here in step with the other devices.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/phone_weight.dart';
import 'package:diet_guard_pc/src/sync/day_log_records.dart';
import 'package:diet_guard_pc/src/sync/device_files.dart';
import 'package:diet_guard_pc/src/sync/remote_access.dart';
import 'package:diet_guard_pc/src/sync/shared_files.dart';
import 'package:diet_guard_pc/src/sync/weigh_ins.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';

const String _foodLog = 'food_log.json';

/// Reads, merges and writes everything that the devices share.
class DietSync {
  /// Creates it. [open] gives the unsealed store.
  new(this.home, {OpenRemote? open, this.params = Argon2Params.recommended})
    : open = open ?? ((timeout) => openRemote(home, timeout));

  /// Where the files are and what time it is.
  final DietHome home;

  /// Opens the unsealed store.
  final OpenRemote open;

  /// How hard the key is to guess; tests take a light one.
  final Argon2Params params;

  SyncStateStore get _states =>
      PersistedSyncStateStore(FileLogPersistence(home.syncState));

  /// Runs [work] with the store open, and closes it.
  Future<T> withStore<T>(
    Duration timeout,
    Future<T> Function(SealedStore store, DeviceIdentity identity) work,
  ) async {
    final raw = await open(timeout);
    try {
      return await work(
        await openSealed(home, raw, params: params),
        await loadDeviceIdentity(home.deviceId, legacyId: 'pc'),
      );
    } finally {
      raw.close();
    }
  }

  Future<Map<String, String>> _revisions(SealedStore store) async {
    try {
      return await store.all.getStringMap(store.layout.revsPath);
    } on RemoteSyncError {
      return const {};
    }
  }

  /// Merges [log] into the food log here; returns the log.
  DayLog _take(Log log, String node) {
    final store = FoodLog(home);
    final merged = mergeLogs(dayLogToRecords(store.readRaw(), node), log);
    final days = {
      for (final MapEntry(:key, :value) in recordsToDayLog(merged).entries)
        key: [for (final entry in value) store.resign(entry)],
    };
    store.writeRaw(days);
    return days;
  }

  /// A full sync; returns the merged food log.
  ///
  /// Throws a [SyncError] or a [RemoteSyncError] when it cannot finish.
  Future<DayLog> run() => withStore(kSyncTimeout, (store, identity) async {
    final state = await _states.load();
    final revisions = await _revisions(store);
    final files = DeviceFiles(
      home,
      store,
      identity,
      await store.all.listDirectory(store.layout.prefix),
    );
    var theirs = <String, Record>{};
    final seen = <String, String>{};
    for (final id in files.devices) {
      if (identity.isOwn(id)) continue;
      final revision = revisions[id];
      if (revision != null && revision == state.peerRevs[id]) {
        seen[id] = revision;
        continue;
      }
      final read = await _logOf(files, id);
      if (read == null) continue;
      theirs = mergeLogs(theirs, read.log);
      seen[id] = revision ?? revisionOf(read.text);
    }
    final days = _take(theirs, files.node);
    FoodBank(home).rebuild(days);
    final shared = SharedFiles(files);
    await shared.budget();
    await shared.foods();
    await shared.manualFoods();
    await shared.cateringLogin();
    await shared.body(
      weighInsOf(await readAlarmFiles(home, store.raw, params: params)),
    );
    await shared.mealPlans();
    final text = encodeRecords(dayLogToRecords(days, files.node));
    final revision = revisionOf(text);
    if (revision != state.pushedRev) {
      await files.put(_foodLog, text);
      await store.all.putFileText(
        '${store.layout.revsPath}/${files.node}',
        revision,
        message: 'diet_guard sync',
      );
    }
    await _states.save(SyncState(pushedRev: revision, peerRevs: seen));
    refreshWeightFromLog(home, (_) {});
    return days;
  });

  Future<({Log log, String text})?> _logOf(DeviceFiles files, String id) =>
      files.read(id, _foodLog, parse: (text) => parseDayLog(text, files.node));

  /// Takes the meals of the other devices and sends nothing: what the lock
  /// does while the user waits.
  Future<void> pullMeals() =>
      withStore(kWaitingTimeout, (store, identity) async {
        final state = await _states.load();
        final revisions = await _revisions(store);
        final known = state.peerRevs;
        final peers = revisions.isEmpty
            ? await store.all.listDirectory(store.layout.prefix)
            : ({...revisions.keys, ...known.keys}.toList()..sort());
        bool isCurrent(String id) => switch (revisions[id]) {
          null => known.containsKey(id),
          final revision => revision == known[id],
        };
        final files = DeviceFiles(home, store, identity, peers);
        var theirs = <String, Record>{};
        final seen = <String, String>{};
        for (final id in peers) {
          if (identity.isOwn(id) || isCurrent(id)) continue;
          final read = await _logOf(files, id);
          if (read == null) continue;
          theirs = mergeLogs(theirs, read.log);
          seen[id] = revisions[id] ?? revisionOf(read.text);
        }
        if (seen.isEmpty) return;
        _take(theirs, files.node);
        await _states.save(
          SyncState(pushedRev: state.pushedRev, peerRevs: {...known, ...seen}),
        );
      });

  /// [run], with the reason when it cannot finish and null when it did.
  Future<String?> tryRun() => _reasonOf(run);

  /// [pullMeals], with the reason when it cannot finish.
  Future<String?> tryPullMeals() => _reasonOf(pullMeals);

  Future<String?> _reasonOf(Future<void> Function() work) async {
    try {
      await work();
      return null;
    } on SyncError catch (error) {
      return 'sync unavailable ($error)';
    } on RemoteSyncError catch (error) {
      return 'sync unavailable (${error.message})';
    } on IOException catch (error) {
      return 'sync unavailable ($error)';
    }
  }
}
