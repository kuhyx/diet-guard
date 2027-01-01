/// Starts the program that locks the screen, and waits for it.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';

/// The exit code of the lock program when it showed no lock.
const int kNothingShown = 3;

/// The exit code of the lock program when the X server ended under it
/// (`no_wait.h` of its runner).
const int kScreenGone = 4;

/// Printed when another gate holds the screen.
const String kAlreadyRunning = 'the gate is already running.';

/// Printed when the meals came from another device before the lock showed.
const String kLoggedElsewhere =
    'logged on another device while waiting; no lock needed.';

/// The lock is a program of its own, as it needs Flutter and the checks before
/// it do not.
class LockWindow {
  /// Starts [program].
  const new(
    this.program, {
    required this.emit,
    this.waitForScreen = _waitForScreen,
  });

  /// The lock program.
  final String program;

  /// Prints one line.
  final void Function(String) emit;

  /// Waits for the X server; false when it did not come.
  final Future<bool> Function() waitForScreen;

  static Future<bool> _waitForScreen() =>
      waitForXServer(limit: const Duration(minutes: 1));

  /// Shows the lock until it is satisfied. False when none was shown; why is
  /// printed by then.
  Future<bool> show({required bool isDemo}) async {
    if (!await waitForScreen()) {
      emit('display not ready yet; will retry on the next timer tick.');
      return false;
    }
    final lock = await Process.start(program, [
      if (isDemo) '--demo',
    ], mode: ProcessStartMode.inheritStdio);
    // Who stops this program stops the lock: it must not stay there alone.
    final signals = [
      for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint])
        signal.watch().listen(lock.kill),
    ];
    final code = await lock.exitCode;
    for (final signal in signals) {
      await signal.cancel();
    }
    if (code == 0) return true;
    if (code == kNothingShown) return false;
    if (code == kScreenGone) {
      // No fault of the lock: a restart of the display manager ends every
      // window. The meal is still due, so the next tick locks the new screen.
      emit('the screen went away; the next timer tick locks the new one.');
      return false;
    }
    throw ProcessException(program, const [], 'the lock broke', code);
  }
}
