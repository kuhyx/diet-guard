/// Finds and removes the files of devices that no longer write.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/sync/remote_access.dart';
import 'package:python_compat/python_compat.dart';

/// Names that a device of today may still use.
const Set<String> kLiveNames = {'pc', 'phone', 'desktop'};

/// What a removal would do.
typedef PrunePlan = ({
  List<String> keeps,
  List<String> gone,
  int covered,
  int onlyThere,
});

/// The files of the devices that are gone.
class OldDevices {
  /// Creates it over the open [store].
  const new(this.store, this.identity);

  /// The shared store.
  final SealedStore store;

  /// The name of this device.
  final DeviceIdentity identity;

  List<String> _pathsOf(String id) => [
    for (final file in const [
      'food_log.json',
      'food_bank.json',
      'food_bank_manual.json',
      'budget.json',
    ])
      '${store.layout.prefix}/$id/$file',
    '${store.layout.revsPath}/$id',
  ];

  // A log that cannot be opened must stop the removal, so this does not go
  // through the reader that skips such files.
  Future<Set<String>> _recordsOf(String id) async {
    final text = await store.all.getFileText(_pathsOf(id).first);
    if (text == null) return {};
    try {
      final raw = pythonJsonDecode(text);
      return raw is Map<String, Object?> ? raw.keys.toSet() : {};
    } on FormatException {
      return {};
    }
  }

  /// Which devices can go when those in [keep] stay. A device whose log has
  /// meals that no kept device has is not one of them.
  Future<PrunePlan> plan(Set<String> keep) async {
    final covered = {for (final id in keep) ...await _recordsOf(id)};
    final (keeps, gone) = (<String>[], <String>[]);
    var onlyThere = 0;
    for (final id in await store.all.listDirectory(store.layout.prefix)) {
      final isLive =
          keep.contains(id) || identity.isOwn(id) || kLiveNames.contains(id);
      final own = isLive
          ? const <String>{}
          : (await _recordsOf(id)).difference(covered);
      onlyThere += own.length;
      (isLive || own.isNotEmpty ? keeps : gone).add(id);
    }
    return (
      keeps: keeps,
      gone: gone,
      covered: covered.length,
      onlyThere: onlyThere,
    );
  }

  /// Copies the files of [ids] into [folder]; returns how many there were.
  Future<int> backUp(List<String> ids, Directory folder) async {
    folder.createSync(recursive: true);
    var written = 0;
    for (final id in ids) {
      for (final path in _pathsOf(id)) {
        final text = await store.all.getFileText(path);
        if (text == null) continue;
        File('${folder.path}/$id/${path.split('/').last}')
          ..createSync(recursive: true)
          ..writeAsStringSync(text, flush: true);
        written++;
      }
    }
    return written;
  }

  /// Deletes the files of the device [id].
  Future<void> delete(String id) async {
    for (final path in _pathsOf(id)) {
      await store.all.deleteFile(
        path,
        message: 'diet_guard: prune stale device',
      );
    }
  }
}
