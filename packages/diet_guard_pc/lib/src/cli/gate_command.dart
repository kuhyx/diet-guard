/// `gate`: locks the screen while a meal is due.
library;

import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/publisher.dart';

/// One tick of the timer, or a look without a window (`--check`).
class GateCommand {
  /// Creates the command.
  const new(
    this.gate, {
    required this.emit,
    required this.publisher,
    required this.pullLogs,
    required this.kuchnia,
    required this.lockScreen,
  });

  /// Knows which meals are due.
  final GateCheck gate;

  /// Prints one line.
  final void Function(String) emit;

  /// Sends changes to the other devices.
  final Publisher publisher;

  /// Fetches the meals of the other devices; returns why it could not.
  final Sync pullLogs;

  /// The catering account, whose delivery may log the due meals by itself.
  final Kuchnia kuchnia;

  /// Shows the lock until it is satisfied. False when no lock was shown; the
  /// reason is printed by then.
  final Future<bool> Function({required bool isDemo}) lockScreen;

  /// Whether a lock is due, after the meals of the phone and the delivery.
  Future<bool> _isDue({required bool autolog}) async {
    if ((await gate.dueSlots()).isEmpty) return false;
    final reason = await pullLogs();
    if (reason != null) emit('$reason; using local log.');
    final written = autolog ? await kuchnia.autologDue(gate, emit) : 0;
    final due = (await gate.dueSlots()).isNotEmpty;
    if (written > 0 && !due) {
      final failure = await publisher.publish();
      if (failure != null) {
        emit('auto-logged locally, not yet published ($failure).');
      }
    }
    return due;
  }

  /// Runs it; returns the exit code. `--check` returns 1 when a lock is due.
  Future<int> run(Map<String, Object> values) async {
    if (values.containsKey('--check')) {
      final due = await _isDue(autolog: false);
      emit(due ? 'due (a lock is warranted)' : 'ok (no lock needed)');
      return due ? 1 : 0;
    }
    final isDemo = values.containsKey('--demo');
    if (!isDemo && !await _isDue(autolog: true)) {
      if (publisher.isPending) {
        final reason = await publisher.publish();
        emit(
          reason == null
              ? 'published the meals an earlier tick could not.'
              : 'earlier meals still not published ($reason).',
        );
      }
      emit('ok - no lock needed right now.');
      return 0;
    }
    if (!await lockScreen(isDemo: isDemo)) return 0;
    final reason = await publisher.publish();
    if (reason != null) emit('logged locally, not yet published ($reason).');
    return 0;
  }
}
