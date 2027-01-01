/// Sends a change to the other devices, and remembers when that failed.
library;

import 'dart:io';

import 'package:diet_guard_pc/src/diet_home.dart';

/// Runs one sync; returns why it could not, or null.
typedef Sync = Future<String?> Function();

/// Publishes after each change. A change that did not go out leaves a marker,
/// and the next gate tick tries again.
class Publisher {
  /// Creates a publisher over [home].
  const new(this.home, {required this.sync});

  /// Where the marker is.
  final DietHome home;

  /// The sync itself.
  final Sync sync;

  /// True while a change waits for a working connection.
  bool get isPending => home.publishPending.existsSync();

  void _mark({required bool pending}) {
    final file = home.publishPending;
    try {
      if (pending) {
        file.createSync(recursive: true);
      } else if (file.existsSync()) {
        file.deleteSync();
      }
    } on FileSystemException catch (error) {
      home.warn('could not update the publish marker: $error');
    }
  }

  /// Publishes now; returns why it could not, or null.
  Future<String?> publish() async {
    // The marker comes first: a program that is killed midway leaves it.
    _mark(pending: true);
    final reason = await sync();
    if (reason == null) _mark(pending: false);
    return reason;
  }
}
