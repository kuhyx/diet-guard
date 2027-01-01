/// `sync` and `prune-peers`: the commands over the shared store.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/sync/diet_sync.dart';
import 'package:diet_guard_pc/src/sync/old_devices.dart';
import 'package:diet_guard_pc/src/sync/remote_access.dart';

/// Runs them.
class SyncCommands {
  /// Creates the commands.
  const new(this.sync, {required this.emit});

  /// The sync.
  final DietSync sync;

  /// Prints one line.
  final void Function(String) emit;

  Future<int> _reporting(Future<int> Function() work) async {
    try {
      return await work();
    } on SyncError catch (error) {
      emit('sync not configured: $error');
    } on RemoteSyncError catch (error) {
      emit('sync failed: ${error.message}');
    }
    return 1;
  }

  /// `sync`: a full sync.
  Future<int> run() => _reporting(() async {
    final days = await sync.run();
    final entries = days.values.fold(0, (sum, day) => sum + day.length);
    emit('synced: $entries entries across ${days.length} day(s).');
    return 0;
  });

  /// `prune-peers`: removes the files of devices that are gone.
  Future<int> prune(Map<String, Object> values) => _reporting(
    () => sync.withStore(kSyncTimeout, (store, identity) async {
      final old = OldDevices(store, identity);
      final keep = {...?values['--keep'] as List<Object?>?}.cast<String>();
      final plan = await old.plan(keep);
      emit(
        '${plan.keeps.length} device(s) kept, ${plan.gone.length} prunable.',
      );
      emit('records held by kept devices: ${plan.covered}');
      plan.gone.map((id) => '  prunable: $id').forEach(emit);
      if (plan.onlyThere > 0) {
        emit(
          'refusing to prune: ${plan.onlyThere} record(s) exist only on peers '
          'that would be removed.',
        );
        return 1;
      }
      if (plan.gone.isEmpty) {
        emit('nothing to prune.');
        return 0;
      }
      if (!values.containsKey('--apply')) {
        emit('dry run -- pass --apply (with --backup-dir) to delete.');
        return 0;
      }
      final folder = values['--backup-dir'] as String?;
      if (folder == null) {
        emit(
          '--apply requires --backup-dir; refusing to delete without a backup.',
        );
        return 1;
      }
      final written = await old.backUp(plan.gone, Directory(folder));
      emit('backed up $written file(s) to $folder');
      for (final id in plan.gone) {
        await old.delete(id);
        emit('  pruned: $id');
      }
      emit('pruned ${plan.gone.length} device(s).');
      return 0;
    }),
  );
}
