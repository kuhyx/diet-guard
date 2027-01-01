/// Serves the phone's "send to Claude" requests until it is stopped.
library;

import 'dart:async';

import 'package:crdt_sync/crdt_sync.dart' show RemoteSyncError;
import 'package:diet_guard_pc/src/claude/meal_handler.dart';
import 'package:diet_guard_pc/src/claude/meal_request.dart';
import 'package:diet_guard_pc/src/claude/turns.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

/// The nodes of the relay: the claims are open, requests and results sealed.
final RelayLayout kMealLayout = RelayLayout(
  'diet-guard-sync/claude',
  clear: const ['requests/*/claim'],
  units: const {
    'requests/*/req': {'created'},
    'requests/*/result': {'at'},
  },
);

/// A [RequestServer] that reads the other devices' meals before each request,
/// and sends the new meal to them after the answer.
class MealServer extends RequestServer {
  /// Serves [db] as [worker] with [handler]. [pull] and [publish] give the
  /// reason of a failure.
  new(
    RtdbClient db,
    String worker,
    MealHandler handler, {
    required this.pull,
    required this.publish,
    this.retryAfter = const Duration(seconds: 30),
  }) : turns = handler.turns,
       _now = handler.gate.home.now,
       super(
         db,
         worker,
         {'meal': handler.handle},
         clock: handler.gate.home.clock,
         log: handler.log,
       );

  /// The guard of the food log.
  final Turns turns;

  /// Takes the new meals of the other devices.
  final Sync pull;

  /// Sends the log to the other devices.
  final Sync publish;

  /// How long a request waits after a failed [pull].
  final Duration retryAfter;

  final DateTime Function() _now;
  Map<String, Object?> _tree = {};
  Timer? _retry;
  final Set<String> _deleting = {};

  String _path(String rid) => '${db.layout.root}/requests/$rid';

  /// Without a fresh log the slot could be wrong, and the request stays.
  @override
  Future<Map<String, Object?>?> answer(
    String rid,
    Map<String, Object?> node,
  ) async {
    if (!isValidRid(rid) ||
        node.containsKey('result') ||
        !node.containsKey('req')) {
      return null;
    }
    if (await turns.run(pull) case final reason?) {
      log('WARNING', 'not serving $rid, request stays pending: $reason');
      if (!(_retry?.isActive ?? false)) {
        _retry = Timer(retryAfter, () => dispatch(_tree));
      }
      return null;
    }
    return await super.answer(rid, node);
  }

  @override
  Map<String, Object?> bodyFor(String rid, Map<String, Object?> req) => {
    ...super.bodyFor(rid, req),
    'rid': rid,
    'created': req['created'],
  };

  @override
  Map<String, Object?> resultFor(String rid, Map<String, Object?> result) {
    final isLogged = result['ok'] == true;
    return {
      ...result,
      'status': isLogged ? 'logged' : 'error',
      'id': rid,
      if (!isLogged) 'error_code': result['code'],
    };
  }

  /// The photo is of no use any more, and the sync takes too long to wait for.
  @override
  Future<void> onWritten(String rid, Map<String, Object?> result) async {
    await _delete('${_path(rid)}/req');
    unawaited(_publish());
  }

  Future<void> _publish() async {
    try {
      final reason = await turns.run(publish);
      if (reason != null) log('WARNING', 'post-answer sync skipped: $reason');
    } on Object catch (error, trace) {
      log('ERROR', 'post-answer sync: ${describeError(error)}\n$trace');
    }
  }

  Future<void> _delete(String path) async {
    try {
      await db.delete(path);
    } on RemoteSyncError catch (error) {
      log('WARNING', 'could not delete $path: ${describeError(error)}');
    } on RtdbError catch (error) {
      log('WARNING', 'could not delete $path: ${describeError(error)}');
    }
  }

  /// Also deletes what was answered more than a day ago.
  @override
  void dispatch(Map<String, Object?> tree) {
    _tree = tree;
    super.dispatch(tree);
    final now = _now();
    for (final MapEntry(key: rid, value: node) in tree.entries) {
      if (node case {'result': {'at': final num at}}
          when isValidRid(rid) && isExpired(at, now) && _deleting.add(rid)) {
        unawaited(
          _delete(_path(rid)).whenComplete(() => _deleting.remove(rid)),
        );
      }
    }
  }

  @override
  Future<void> stop() {
    _retry?.cancel();
    return super.stop();
  }
}
