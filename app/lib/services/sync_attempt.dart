/// Runs one sync and records its outcome for the "not syncing" warning.
///
/// The warning said "Not syncing" on a phone whose sync looked fine, and the
/// release build keeps no log that could say why (see `sync_health.dart`).
/// So a failure here also goes to the board through the app-wide reporter:
/// the next one files its own ticket with the exception that caused it.
/// Inside a WorkManager isolate no reporter is installed, so a background
/// failure is only recorded, not filed.
///
/// Only the sync itself is timed in: screen refreshes after a landed sync
/// run outside, so their errors never mark a working sync as failed.
library;

import 'dart:developer';

import 'package:crdt_sync/crdt_sync.dart' show RemoteSyncError;
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart' show AppErrors;
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:flutter/foundation.dart' show debugPrint;

/// Whether [error] is a dropped connection rather than a fault of the app.
///
/// `FirebaseRestClient` and `GitHubClient` word every transport drop (reset,
/// "Software caused connection abort", DNS, timeout) as `network error ...`.
/// `MirrorStore` drops both causes from its both-failed message, so
/// `syncBackend()` wraps it (`sync_backend_causes.dart`) to say
/// `network error: both backends unreachable ...` when both were drops. HTTP
/// status errors, locked keys and parse errors never start with that text.
bool isTransientNetworkError(Object error) =>
    error is RemoteSyncError && error.message.startsWith('network error');

/// Runs [sync]; records success, or failure plus a `sync.failed` report.
///
/// A dropped connection is retried once after [retryDelay]: a tick reads
/// before it writes and skips unchanged pushes, so running it again is safe.
/// If the retry drops too, the failure is recorded (the warning stays honest
/// and a background run returns false so WorkManager retries) but not
/// reported: being offline is no app bug. Every other error is attempted
/// once, recorded and reported.
///
/// [sync] must be re-runnable, so it must not close anything it reuses.
/// Returns whether the sync landed. Never throws.
Future<bool> attemptSync(
  Future<void> Function() sync, {
  Duration retryDelay = const Duration(seconds: 5),
}) async {
  var retried = false;
  while (true) {
    try {
      await sync();
      break;
    } on Object catch (error, stackTrace) {
      final transient = isTransientNetworkError(error);
      if (transient && !retried) {
        retried = true;
        log('diet_guard sync dropped, retrying', level: 900, error: error);
        // `log` only feeds the VM service; this line reaches logcat in a
        // release build too, so a retry can be seen on the phone.
        debugPrint('diet_guard sync dropped, retrying: $error');
        await Future<void>.delayed(retryDelay);
        continue;
      }
      log(
        'diet_guard sync failed',
        level: 1000,
        error: error,
        stackTrace: stackTrace,
      );
      debugPrint(
        'diet_guard sync failed (${transient ? 'offline' : 'reported'}): '
        '$error',
      );
      if (!transient) {
        AppErrors.instance?.reporter.report(
          'sync.failed',
          error,
          stack: stackTrace,
        );
      }
      await SyncHealth.recordFailure();
      return false;
    }
  }
  await SyncHealth.recordSuccess();
  return true;
}
