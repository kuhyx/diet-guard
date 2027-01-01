/// From the start of the lock program to its exit code.
library;

import 'dart:async';
import 'dart:io';

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard_gate/src/gate_screen.dart';
import 'package:diet_guard_gate/src/gate_state.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter/widgets.dart';
import 'package:gatelock_window/gatelock_window.dart';

/// Above the rank that gatelock has for this app, as in Python
/// (`_constants.RANK_DIET_GUARD`): the two must queue the same way.
const int kGateRank = 130;

/// Between two looks at the holds, and after each quiet pull.
const Duration kGateLook = Duration(seconds: 30);

/// The longest wait for a change that is still being sent at the end.
const Duration _sendLimit = Duration(minutes: 1);

/// Asks [estimator] for the numbers of a meal.
AskClaude askWith(Estimator estimator) => (text) async {
  final Estimate(:desc, :numbers) = await estimator(text, null);
  return (
    desc,
    Nutrition(
      kcal: numbers['kcal']!,
      proteinG: numbers['protein_g']!,
      carbsG: numbers['carbs_g']!,
      fatG: numbers['fat_g']!,
      grams: numbers['grams']!,
      source: kClaudeSource,
    ),
  );
};

/// One run of the lock.
class GateProgram {
  /// A lock over the meals of [gate]'s home.
  new(
    this.gate, {
    required this.isDemo,
    required this.screen,
    required this.pull,
    required this.publish,
    required this.askClaude,
    required this.emit,
    this.vt,
    this.runtimeDir,
    this.waitTurn = waitForTurn,
    this.look = kGateLook,
  });

  /// Says which meals are due.
  final GateCheck gate;

  /// Whether it may be closed at any time and takes no input from others.
  final bool isDemo;

  /// The X server.
  final XScreen screen;

  /// Gets the meals of the other devices.
  final Sync pull;

  /// Sends a change to the other devices.
  final Sync publish;

  /// Claude.
  final AskClaude askClaude;

  /// Prints one line.
  final void Function(String) emit;

  /// The consoles; null for the real ones.
  final VtSwitch? vt;

  /// The folder of the claims; null for the real one.
  final Directory? runtimeDir;

  /// Waits behind the stronger locks.
  final Future<QueueResult> Function(Arbiter arbiter) waitTurn;

  /// Between two looks at the holds, and after each quiet pull.
  final Duration look;

  DietHome get _home => gate.home;

  /// What the lock takes.
  late final GrabPolicy policy = GrabPolicy(
    mode: isDemo ? LockMode.soft : LockMode.hard,
  );

  /// Locks until all meals are logged. [show] draws the window.
  Future<int> run(void Function(GateWindow window, Widget app) show) async {
    final lock = _single();
    if (lock == null) {
      emit(kAlreadyRunning);
      return kNothingShown;
    }
    final arbiter = Arbiter(
      'diet_guard',
      kGateRank,
      grab: policy.kind.name,
      disableVt: policy.disableVt,
      runtimeDir: runtimeDir,
      warn: _home.warn,
    );
    try {
      final pending = await _takeTurn(arbiter);
      if (pending.isEmpty) {
        arbiter.release();
        emit(kLoggedElsewhere);
        return kNothingShown;
      }
      await _lockScreen(arbiter, pending, show);
      return 0;
    } finally {
      lock.close();
    }
  }

  /// Keeps a second lock away. The kernel lets go when the program dies.
  LockableFile? _single() {
    final path = _home.gateLock.path;
    _home.gateLock.parent.createSync(recursive: true);
    final file = LockableFile.open(path, create: true);
    if (file == null) throw FileSystemException('Cannot open', path);
    if (file.tryLock()) return file;
    file.close();
    return null;
  }

  /// Waits, and then gives the slots that are owed. What was owed before a
  /// long wait may be logged by now.
  Future<List<int>> _takeTurn(Arbiter arbiter) async {
    // A failure must not leave the screen open.
    try {
      arbiter.publish();
      if ((await waitTurn(arbiter)).queued) {
        final reason = await pull();
        if (reason != null) {
          _home.warn('the pull after the wait failed: $reason');
        }
      }
    } on Object catch (error, stack) {
      _home.warn('no turn, locking now: $error\n$stack');
    }
    final due = await gate.dueSlots();
    if (due.isNotEmpty || !isDemo) return due;
    final schedule = Today(_home).schedule.current();
    return [currentSlot(_home.now(), schedule) ?? daySlots(schedule).first];
  }

  Future<void> _lockScreen(
    Arbiter arbiter,
    List<int> pending,
    void Function(GateWindow window, Widget app) show,
  ) async {
    late final GateWindow window;
    final form = LogForm(
      gate,
      pending: pending,
      lookup: NutritionLookup(_home),
      kuchnia: Kuchnia(_home),
      pull: pull,
      askClaude: askClaude,
      close: () => unawaited(window.close()),
      isDemo: isDemo,
    );
    final body = BodyModel(_home, publish: publish);
    final state = GateState(form, CalendarModel(Today(_home)), body);
    window = GateWindow(
      screen: screen,
      arbiter: arbiter,
      vt: vt,
      policy: policy,
      onShown: () => unawaited(form.autoloadDelivery()),
    );
    show(
      window,
      GateApp(
        window: window,
        surface: (context, at) =>
            GateScreen(state: state, window: window, at: at),
      ),
    );
    await window.open(wait: false);
    final stop = _watch(window, form);
    await window.closed;
    stop();
    try {
      await body.published.timeout(_sendLimit);
    } on TimeoutException {
      _home.warn('a change of the body was not sent in time');
    }
  }

  /// Looks for a reason to open the lock. Gives what ends the looking.
  void Function() _watch(GateWindow window, LogForm form) {
    final holds = Timer.periodic(look, (_) {
      if (gate.holdCovers(_home.now())) unawaited(window.close());
    });
    // The demo owes a slot that is not due, so it would close at once.
    if (isDemo) return holds.cancel;
    final credit = watchCredit(
      [_home.foodLog.path],
      isDone: form.isCovered,
      onCredit: () async {
        await form.reconcile();
        // The watch asks again after an error, and else never.
        if (!form.isDone) throw StateError('the meals were not taken over');
      },
      warn: _home.warn,
    );
    Timer? next;
    var isOver = false;
    void pullLater() => next = Timer(look, () async {
      await form.pullQuietly();
      if (!isOver) pullLater();
    });
    pullLater();
    return () {
      isOver = true;
      holds.cancel();
      credit.cancel();
      next?.cancel();
    };
  }
}
