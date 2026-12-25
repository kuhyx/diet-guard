/// A file store that tells when its reads and writes are done.
library;

import 'dart:io';

import 'package:diet_guard_app/services/document_store_io.dart';

/// The app's file store, counting the reads and writes under way.
class TrackedFileStore extends FileDocumentStore {
  /// Creates a store keeping its documents under [directory].
  TrackedFileStore(super.directory);

  static int _underWay = 0;

  @override
  Future<String?> read(String name) => _count(() => super.read(name));

  @override
  Future<void> write(String name, String contents) =>
      _count(() => super.write(name, contents));

  static Future<T> _count<T>(Future<T> Function() work) async {
    _underWay++;
    try {
      return await work();
    } finally {
      _underWay--;
    }
  }
}

/// Waits until no [TrackedFileStore] reads or writes, however long that takes.
///
/// Use it inside `runAsync` in place of a fixed sleep: a sleep costs its full
/// length every time and is still too short on a loaded machine. A chain of
/// reads and writes starts its next one before the event loop turns, so a few
/// idle turns in a row mean the chain has ended.
Future<void> storesQuiet() async {
  for (var idle = 0; idle < 4;) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
    idle = TrackedFileStore._underWay == 0 ? idle + 1 : 0;
  }
}
