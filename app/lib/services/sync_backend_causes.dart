/// Keeps each backend's own error when a mirrored read fails on both sides.
///
/// crdt_sync's [MirrorStore] fails a read that neither backend answered with
/// `both primary and mirror backends failed during <op>` and nothing else:
/// the two causes go only to its failure callbacks. So a plain dropped
/// connection on both sides was filed as `sync.failed` (11c1803e, c247847f,
/// 9b6b9e3a), because `isTransientNetworkError` only knows the clients'
/// `network error ...` wording. This store records the callbacks' errors per
/// operation and rethrows with them attached:
///
/// - every backend that failed dropped its connection -> the message starts
///   with `network error:`, so `attemptSync` retries once and stays quiet;
/// - anything else -> the original message plus both causes, still reported.
///
/// A mirror that answered "absent" did not fail; only real errors count.
library;

import 'package:crdt_sync/crdt_sync.dart';

/// What [MirrorStore]'s read-failure message starts with.
const _bothFailed = 'both primary and mirror backends failed during ';

/// A [MirrorStore] of [primary] and [mirror] whose both-failed errors carry
/// each backend's cause. What `syncBackend()` returns once Firebase is set up.
CauseKeepingMirror mirrorWithCauses({
  required RemoteStore primary,
  required RemoteStore mirror,
}) {
  final causes = BackendCauses();
  return CauseKeepingMirror(
    MirrorStore(
      primary: primary,
      mirror: mirror,
      onPrimaryReadFailure: causes.recordPrimary,
      onMirrorFailure: causes.recordMirror,
    ),
    causes,
  );
}

/// The errors each backend raised, for the reads currently in flight.
///
/// Only operations a [CauseKeepingMirror] has opened are recorded, so mirror
/// write failures (which never fail a tick) cannot pile up here.
class BackendCauses {
  final Map<String, _Causes> _open = {};

  /// [MirrorStore.onPrimaryReadFailure].
  void recordPrimary(String operation, Object error) =>
      _open[operation]?.primary = error;

  /// [MirrorStore.onMirrorFailure].
  void recordMirror(String operation, Object error) =>
      _open[operation]?.mirror = error;
}

class _Causes {
  Object? primary;
  Object? mirror;
}

/// Wraps a [MirrorStore] wired to [BackendCauses]; see the library doc.
///
/// Implements [BulkMapReader] because [MirrorStore] does: without it the
/// encrypting store and `syncLog` would stop bulk-reading revisions and
/// download every peer's log on every tick.
class CauseKeepingMirror implements RemoteStore, BulkMapReader {
  /// Wraps [inner], whose callbacks must feed [causes].
  CauseKeepingMirror(this.inner, this.causes);

  /// The wrapped store.
  final MirrorStore inner;

  /// Where [inner]'s callbacks record each backend's error.
  final BackendCauses causes;

  @override
  Future<List<String>> listDirectory(String path) =>
      _read('listDirectory $path', () => inner.listDirectory(path));

  @override
  Future<String?> getFileText(String path) =>
      _read('getFileText $path', () => inner.getFileText(path));

  @override
  Future<Map<String, String>> getStringMap(String path) =>
      _read('getStringMap $path', () => inner.getStringMap(path));

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) => inner.putFileText(path, text, message: message);

  @override
  Future<void> deleteFile(
    String path, {
    String message = 'crdt_sync: delete',
  }) => inner.deleteFile(path, message: message);

  @override
  Future<bool> canAccessRemote() => inner.canAccessRemote();

  @override
  void close() => inner.close();

  Future<T> _read<T>(String operation, Future<T> Function() run) async {
    final seen = causes._open[operation] = _Causes();
    try {
      return await run();
    } on RemoteSyncError catch (error) {
      if (error.message != '$_bothFailed$operation') rethrow;
      throw explainBothFailed(operation, seen.primary, seen.mirror);
    } finally {
      if (identical(causes._open[operation], seen)) {
        causes._open.remove(operation);
      }
    }
  }
}

/// The error for a read neither backend answered, given each one's cause.
///
/// A null cause means that backend did not fail (a mirror that had no copy).
RemoteSyncError explainBothFailed(
  String operation,
  Object? primary,
  Object? mirror,
) {
  final failed = [?primary, ?mirror];
  final detail = 'primary: ${_describe(primary)}; mirror: ${_describe(mirror)}';
  if (failed.isNotEmpty && failed.every(_isDrop)) {
    return RemoteSyncError(
      'network error: both backends unreachable during $operation ($detail)',
    );
  }
  return RemoteSyncError('$_bothFailed$operation — $detail');
}

bool _isDrop(Object error) =>
    error is RemoteSyncError && error.message.startsWith('network error');

String _describe(Object? cause) => cause == null ? 'absent' : '$cause';
