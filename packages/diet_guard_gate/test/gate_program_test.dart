/// From the start of the lock to its end: it locks, it opens for the right
/// reasons only, and a failure never leaves it open.
library;

import 'dart:async';
import 'dart:io';

import 'package:diet_guard_gate/src/gate_program.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';

import 'support.dart';

const _look = Duration(milliseconds: 20);

/// One run of the program.
class _Run {
  new(
    this.bench, {
    bool isDemo = false,
    Sync? pull,
    Future<QueueResult> Function(Arbiter)? waitTurn,
  }) {
    addTearDown(() async {
      bench.onHold = true;
      await code;
    });
    code = GateProgram(
      bench.gate,
      isDemo: isDemo,
      screen: screen,
      pull:
          pull ??
          () async {
            pulls++;
            return null;
          },
      publish: () async => null,
      askClaude: (_) async => throw StateError('not asked'),
      emit: lines.add,
      vt: quietVt([]),
      runtimeDir: bench.runtime,
      waitTurn: waitTurn ?? (_) async => _noQueue,
      look: _look,
    ).run((window, _) => shown.add(window));
    unawaited(code.then((_) => isOver = true));
  }

  final GateBench bench;
  final screen = FakeScreen();
  final lines = <String>[];
  final shown = <GateWindow>[];
  int pulls = 0;
  bool isOver = false;
  late final Future<int> code;

  /// Long enough for some looks.
  Future<void> wait([int looks = 10]) => Future.delayed(_look * looks);

  void expectLocked() {
    expect(isOver, isFalse);
    expect(screen.held, isTrue);
    expect(shown, hasLength(1));
  }

  Future<void> expectOpen() async {
    expect(await code.timeout(const Duration(seconds: 30)), 0);
    expect(screen.held, isFalse);
    expect(screen.asked.last, 'hide');
    expect(
      bench.runtime
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.contains('diet_guard')),
      isEmpty,
    );
  }
}

const _noQueue = QueueResult(
  waited: Duration.zero,
  blockedBy: [],
  timedOut: false,
);
const _queued = QueueResult(
  waited: Duration(seconds: 3),
  blockedBy: ['alarm'],
  timedOut: false,
);

void main() {
  test('it locks, and the meals of another device open it', () async {
    final bench = GateBench();
    final run = _Run(bench);
    await run.wait();
    run.expectLocked();
    final due = await bench.gate.dueSlots();
    bench.logElsewhere(due.take(due.length - 1));
    await Future<void>.delayed(const Duration(seconds: 3));
    run.expectLocked();
    bench.logElsewhere([due.last]);
    await run.expectOpen();
  });

  test('a hold opens it', () async {
    final bench = GateBench();
    final run = _Run(bench);
    await run.wait();
    run.expectLocked();
    bench.onHold = true;
    await run.expectOpen();
  });

  test('the demo locks without a due meal, and a hold opens it', () async {
    final bench = GateBench();
    bench.logElsewhere(await bench.gate.dueSlots());
    final run = _Run(bench, isDemo: true);
    await run.wait();
    expect(run.shown, hasLength(1));
    expect(run.isOver, isFalse);
    expect(run.pulls, 0);
    bench.onHold = true;
    expect(await run.code, 0);
  });

  test('no second lock beside the first', () async {
    final bench = GateBench();
    final first = _Run(bench);
    await first.wait();
    final second = await Process.run('flock', [
      '-n',
      bench.home.gateLock.path,
      'true',
    ]);
    expect(second.exitCode, isNot(0));
    first.expectLocked();
  });

  test('a program that finds the lock taken shows nothing', () async {
    final bench = GateBench()..home.gateLock.createSync(recursive: true);
    final other = await Process.start('flock', [
      '-n',
      bench.home.gateLock.path,
      '-c',
      'echo on; read _',
    ]);
    await other.stdout.first;
    final run = _Run(bench);
    expect(await run.code, kNothingShown);
    expect(run.lines, ['the gate is already running.']);
    expect(run.screen.asked, isEmpty);
    other.stdin.writeln();
    await other.exitCode;
  });

  test('meals that came while it waited: no lock', () async {
    final bench = GateBench();
    final due = await bench.gate.dueSlots();
    final run = _Run(
      bench,
      waitTurn: (_) async => _queued,
      pull: () async {
        bench.logElsewhere(due);
        return null;
      },
    );
    expect(await run.code, kNothingShown);
    expect(run.lines.single, contains('no lock needed'));
    expect(run.screen.asked, isEmpty);
  });

  test('a failure of the wait or of the pull still locks', () async {
    for (final (wait, pull) in <(Future<QueueResult> Function(), Sync)>[
      (() => throw StateError('turn'), () async => null),
      (() async => _queued, () => throw StateError('pull')),
      (() async => _queued, () async => 'no network'),
    ]) {
      final bench = GateBench();
      final run = _Run(bench, waitTurn: (_) => wait(), pull: pull);
      await run.wait();
      run.expectLocked();
      expect(bench.warnings, isNotEmpty);
      bench.onHold = true;
      await run.expectOpen();
    }
  });

  test('a food log that breaks keeps it locked', () async {
    final bench = GateBench();
    final run = _Run(bench);
    await run.wait();
    bench.home.foodLog
      ..createSync(recursive: true)
      ..writeAsStringSync('{"2027-01-01": [');
    await Future<void>.delayed(const Duration(seconds: 3));
    run.expectLocked();
  });
}
