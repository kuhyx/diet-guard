/// The files of each device in the shared store.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/sync/remote_access.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';

/// Reads the files of the other devices and writes those of this one.
class DeviceFiles {
  /// Creates it over the open [store].
  const new(this.home, this.store, this.identity, this.devices);

  /// Takes the warnings.
  final DietHome home;

  /// The shared store.
  final SealedStore store;

  /// The name of this device.
  final DeviceIdentity identity;

  /// The names of all devices with files.
  final List<String> devices;

  /// The name that the clocks of this device carry.
  String get node => identity.deviceId;

  /// The path of [file] of the device [id].
  String pathOf(String id, String file) => '${store.layout.prefix}/$id/$file';

  /// The records that the device [id] has in [file]: null when it has none,
  /// or when they cannot be read.
  Future<({Log log, String text})?> read(
    String id,
    String file, {
    Log Function(String text) parse = parseRecords,
    bool primaryOnly = false,
  }) async {
    final text = await store.read(
      pathOf(id, file),
      home.warn,
      primaryOnly: primaryOnly,
    );
    if (text == null) return null;
    try {
      return (log: parse(text), text: text);
    } on FormatException {
      home.warn("Unparsable $file pushed by device '$id', skipping");
      return null;
    }
  }

  /// [local] with the records that the other devices have in [file].
  Future<Log> gather(Log local, String file, {bool primaryOnly = false}) async {
    var merged = local;
    for (final id in devices) {
      if (identity.isOwn(id)) continue;
      final theirs = await read(id, file, primaryOnly: primaryOnly);
      if (theirs != null) merged = mergeLogs(merged, theirs.log);
    }
    return merged;
  }

  /// Writes [text] as [file] of this device.
  Future<void> put(String file, String text) => store.all.putFileText(
    pathOf(node, file),
    text,
    message: 'diet_guard sync',
  );
}
