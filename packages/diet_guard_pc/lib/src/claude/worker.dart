/// The program behind `claude-worker`: it connects, serves and tries again.
library;

import 'dart:async';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart'
    show Argon2Params, E2eLockedError, RemoteSyncError;
import 'package:crdt_sync/crdt_sync_io.dart' show loadDeviceIdentity;
import 'package:diet_guard_pc/src/claude/claude_home.dart';
import 'package:diet_guard_pc/src/claude/claude_model.dart';
import 'package:diet_guard_pc/src/claude/estimator.dart';
import 'package:diet_guard_pc/src/claude/meal_handler.dart';
import 'package:diet_guard_pc/src/claude/meal_server.dart';
import 'package:diet_guard_pc/src/claude/rough_sweeper.dart';
import 'package:diet_guard_pc/src/claude/turns.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

/// Gives a client that can seal, or throws why there is none.
typedef OpenRelay = Future<RtdbClient> Function();

/// Opens the relay with the sign-in and the passphrase of the sync. Nothing
/// is read or written without the key.
Future<RtdbClient> openRelay({
  Argon2Params params = Argon2Params.recommended,
}) async {
  final db = (await connect('diet_guard')).client(kMealLayout);
  try {
    final key = await unlockRelay(db, await readPassphrase(), params: params);
    db.sealer = RelaySealer(key.cipher(), layout: kMealLayout);
    return db;
  } on Object {
    db.close();
    rethrow;
  }
}

/// Serves the phone and fills in its quick notes.
class ClaudeWorker {
  /// Uses the meals of [gate]'s home, and the skill in [skill].
  new(
    this.gate, {
    required Directory skill,
    required this.pull,
    required this.publish,
    this.open = openRelay,
    Estimator? estimate,
    this.log = logToStderr,
  }) : estimate =
           estimate ??
           ClaudeEstimator(
             ClaudeModel(ClaudeHome(gate.home, skill)),
             FoodBank(gate.home),
           ).estimate;

  /// The lock's view of the day.
  final GateCheck gate;

  /// Takes the new meals of the other devices.
  final Sync pull;

  /// Sends the log to the other devices.
  final Sync publish;

  /// Opens the relay.
  final OpenRelay open;

  /// Claude.
  final Estimator estimate;

  /// Where the log lines go.
  final RelayLog log;

  static const _retry = Duration(minutes: 1);
  static const _sweepEvery = Duration(minutes: 5);

  Future<void> _sweep(RoughSweeper sweeper) async {
    while (true) {
      try {
        await sweeper.sweep();
      } on Object catch (error, trace) {
        log('ERROR', 'rough notes: ${describeError(error)}\n$trace');
      }
      await Future<void>.delayed(_sweepEvery);
    }
  }

  /// Runs until the database refuses the relay, which gives the exit code 1.
  Future<int> run() async {
    final identity = await loadDeviceIdentity(
      gate.home.deviceId,
      legacyId: 'pc',
    );
    final turns = Turns();
    final handler = MealHandler(gate, estimate, turns, log: log);
    unawaited(
      _sweep(
        RoughSweeper(
          FoodLog(gate.home),
          estimate,
          turns,
          pull: pull,
          publish: publish,
          log: log,
        ),
      ),
    );
    while (true) {
      final RtdbClient db;
      try {
        db = await open();
      } on Exception catch (error) {
        if (error is! RtdbError &&
            error is! E2eLockedError &&
            error is! RemoteSyncError) {
          rethrow;
        }
        log(
          'WARNING',
          'relay not started, nothing written: ${describeError(error)}',
        );
        await Future<void>.delayed(_retry);
        continue;
      }
      final server = MealServer(
        db,
        'claude-${identity.deviceId}',
        handler,
        pull: pull,
        publish: publish,
      );
      try {
        await server.run();
      } on RtdbError catch (error) {
        log('ERROR', 'the rules refuse the relay path: ${error.message}');
        return 1;
      } finally {
        db.close();
      }
    }
  }
}
