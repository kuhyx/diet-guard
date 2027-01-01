/// Both versions of the gate on a real X server that nobody sees.
///
/// Usage: `scripts/verify_nested.sh [WORD]`; with a word, only the cases that
/// have it in their name.
///
/// A widget test cannot say that the lock holds the keyboard and the mouse, or
/// that one that dies gives them back. Each case starts the real `gate`
/// command, with a screen, a home folder and a lock queue of its own, so the
/// screen and the meals of whoever runs it are never touched.
///
/// Nearly all of a case is a wait for a screen. So they run side by side, and
/// a case waits for nothing that cannot come: not for a gate that has ended,
/// and not for long once a check has failed.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:gatelock_window/nested.dart';

import 'src/gate_run.dart';

/// Longer than a lock needs to take back what it lost.
const _settle = Duration(seconds: 4);

/// How long a check waits, and how long it does after one that failed.
const (Duration, Duration) _patience = (
  Duration(seconds: 20),
  Duration(seconds: 1),
);

/// How many cases run at once.
final int _wide = max(2, min(8, Platform.numberOfProcessors ~/ 2));

class _Case {
  new(this.screen, this.home, this.shots);

  final HiddenScreen screen;
  final GateHome home;
  final Directory shots;
  final List<GateRun> runs = [];

  /// What it says. Cases run side by side, so each says it at its end.
  final List<String> said = [];
  int failed = 0;

  Future<GateRun> start(Kind kind, {List<String> more = const []}) async {
    final run = await home.gate(kind, screen.display, more: more);
    runs.add(run);
    return run;
  }

  void check(String what, {required bool isTrue}) {
    said.add('  ${isTrue ? 'ok     ' : 'FAILED '} $what');
    if (!isTrue) failed++;
  }

  /// Whether [isTrue] comes; with [of], it comes only while that gate runs.
  Future<bool> comes(FutureOr<bool> Function() isTrue, {GateRun? of}) async {
    var came = false;
    await becomes(() async {
      // Asked first, so that the last look is after the end of the gate.
      final ended = !(of?.runs ?? true);
      came = await isTrue();
      return came || ended;
    }, limit: failed == 0 ? _patience.$1 : _patience.$2);
    return came;
  }

  Future<void> isLocked(GateRun run, [String when = 'at the start']) async {
    check(
      '$when: it covers the screen',
      isTrue: await comes(screen.isCovered, of: run),
    );
    check(
      '$when: it has the keys and the mouse',
      isTrue: await comes(() => screen.other.isHeld ?? false, of: run),
    );
    check(
      '$when: the consoles are off',
      isTrue: await comes(screen.consolesOff, of: run),
    );
    check('$when: it runs', isTrue: run.runs);
  }

  Future<void> isOpen({bool withConsoles = true}) async {
    check(
      'the keys and the mouse are free',
      isTrue: await comes(() => screen.other.isHeld == false),
    );
    check(
      'the screen is free',
      isTrue: await comes(() async => !await screen.isCovered()),
    );
    if (withConsoles) {
      check(
        'the consoles are back',
        isTrue: await comes(() async => !await screen.consolesOff()),
      );
    }
  }

  Future<void> endsWell(GateRun run) async {
    check('the gate ends', isTrue: await run.ends());
    check('its code is 0 (${run.code})', isTrue: run.code == 0);
    await isOpen();
  }

  /// Logs a meal from a terminal: the one that is owed since 20 minutes when
  /// [isFirst], else the one since 5 minutes.
  Future<void> eat(Kind kind, {bool isFirst = false}) async {
    final (code, said) = await home.run(kind, [
      'ate', 'soup', '--kcal', '300', '--protein', '10', //
      '--carbs', '30', '--fat', '12',
    ], late: Duration(minutes: isFirst ? 15 : 0));
    check('${kind.name} logs a meal from a terminal', isTrue: code == 0);
    if (code != 0) this.said.add(said);
  }

  /// Runs xdotool with [args].
  Future<void> keys(List<String> args) =>
      Process.run('xdotool', args, environment: {'DISPLAY': screen.display});

  /// Types a meal that the bank knows: the first Enter fills in its numbers,
  /// the second one logs it.
  Future<void> log() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    await keys(['type', '--delay', '60', 'soup']);
    for (var enter = 0; enter < 2; enter++) {
      await keys(['key', 'Return']);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  Future<void> shot(String name) => Process.run('import', [
    '-display', screen.display, '-window', 'root', //
    '${shots.path}/$name.png',
  ]);
}

typedef _Body = Future<void> Function(_Case at, Kind kind);

Future<void> _typed(_Case at, Kind kind) async {
  // So that the bank knows the numbers of the soup.
  await at.eat(kind.twin);
  at.home.foodLog.deleteSync();
  final run = await at.start(kind);
  await at.isLocked(run);
  await at.shot('${kind.name}-lock');
  await at.log();
  await Future<void>.delayed(_settle);
  await at.shot('${kind.name}-one-left');
  await at.isLocked(run, 'after one of two meals');
  await at.log();
  await at.endsWell(run);
  for (final one in Kind.values) {
    final (code, _) = await at.home.run(one, ['gate', '--check']);
    at.check('${one.name} says that nothing is due', isTrue: code == 0);
  }
}

Future<void> _elsewhere(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  await at.eat(kind.twin, isFirst: true);
  await Future<void>.delayed(_settle);
  await at.isLocked(run, 'after one of two meals');
  await at.eat(kind.twin);
  await at.endsWell(run);
}

Future<void> _crash(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  await run.crash();
  at
    ..check('the gate ends', isTrue: await run.ends())
    ..check('its code says so (${run.code})', isTrue: run.code != 0);
  await at.isOpen(withConsoles: false);
  final next = await at.start(kind.twin);
  await at.isLocked(next, 'at the next tick');
  next.stop();
  at.check('the next one ends', isTrue: await next.ends());
  await at.isOpen();
}

Future<void> _stopped(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  run.stop();
  at.check('the gate ends', isTrue: await run.ends());
  await at.isOpen();
}

Future<void> _second(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  for (final one in Kind.values) {
    final second = await at.start(one);
    at
      ..check('${one.name} ends at once', isTrue: await second.ends())
      ..check('its code is 0 (${second.code})', isTrue: second.code == 0)
      ..check(
        'it says why',
        isTrue: second.said.contains('the gate is already running.'),
      );
  }
  await at.isLocked(run, 'after both');
}

Future<void> _broken(_Case at, Kind kind) async {
  await at.eat(kind);
  at.home.foodLog.deleteSync();
  final run = await at.start(kind);
  await at.isLocked(run);
  Directory(at.home.foodLog.path).createSync();
  await at.log();
  await at.keys(['key', 'Return']);
  await Future<void>.delayed(_settle);
  await at.shot('${kind.name}-broken');
  await at.isLocked(run, 'with a log that cannot be written');
  Directory(at.home.foodLog.path).deleteSync();
  await at.eat(kind.twin, isFirst: true);
  await at.eat(kind.twin);
  await at.endsWell(run);
}

Future<void> _busy(_Case at, Kind kind) async {
  at.screen.other.take();
  final run = await at.start(kind);
  at.check(
    'it covers the screen',
    isTrue: await at.comes(at.screen.isCovered, of: run),
  );
  await Future<void>.delayed(_settle);
  at.screen.other.letGo();
  await at.isLocked(run, 'when the keys are free');
}

Future<void> _hold(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  String local(Duration from) =>
      DateTime.now().add(from).toIso8601String().substring(0, 16);
  File('${at.home.folder.path}/.local/share/holds/holds.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'holds': [
          {
            'id': 'nested',
            'start': local(const Duration(minutes: -5)),
            'end': local(const Duration(hours: 1)),
            'reason': 'a test',
            'created': local(const Duration(days: -2)),
          },
        ],
      }),
    );
  at.check(
    'the gate ends within its look',
    isTrue: await run.ends(const Duration(seconds: 40)),
  );
  await at.endsWell(run);
}

Future<void> _demo(_Case at, Kind kind) async {
  final run = await at.start(kind, more: ['--demo']);
  at.check(
    'it covers the screen',
    isTrue: await at.comes(at.screen.isCovered, of: run),
  );
  await Future<void>.delayed(_settle);
  for (final (index, x) in [643, 683, 723].indexed) {
    await at.screen.click((x, 24));
    await Future<void>.delayed(const Duration(seconds: 1));
    await at.shot('demo-tab-$index');
  }
  at.check('the consoles stay', isTrue: !await at.screen.consolesOff());
  await at.screen.click((1330, 24));
  await at.endsWell(run);
  final long = run.said.where((line) => line.contains('too tall'));
  at.check('all of it fits (${long.join(' ')})', isTrue: long.isEmpty);
}

const List<(String, _Body, List<Kind>)> _cases = [
  // The longest one comes first, as the whole takes at least as long as it.
  // The Python one finds no `holds` package on this PC.
  ('hold: a hold opens it', _hold, [Kind.dart]),
  ('typed: two meals open it', _typed, Kind.values),
  ('elsewhere: meals from a terminal open it', _elsewhere, Kind.values),
  ('crash: a dead lock frees all, the next tick locks', _crash, Kind.values),
  ('stopped: a stopped gate frees all', _stopped, Kind.values),
  ('second: no second lock', _second, Kind.values),
  ('broken: a log that cannot be written', _broken, Kind.values),
  ('busy: another program has the keys', _busy, Kind.values),
  ('demo: 1366 x 768, its tabs and its way out', _demo, [Kind.dart]),
];

/// Runs a case, and says how it went. Whether it holds.
Future<bool> _run(String title, _Body body, Kind kind, String built) async {
  final spent = Stopwatch()..start();
  final screen = title.contains(' demo')
      ? await HiddenScreen.start(width: 1366, height: 768)
      : await HiddenScreen.start();
  final shots = Directory('${Directory.systemTemp.path}/diet_guard_nested')
    ..createSync();
  final at = _Case(screen, GateHome(built), shots);
  try {
    await body(at, kind);
  } on Object catch (error, trace) {
    // The other cases go on.
    at.check('it goes through: $error\n$trace', isTrue: false);
  } finally {
    for (final run in at.runs) {
      if (run.runs) run.stop();
      await run.ends();
    }
    await screen.stop();
    at.home.folder.deleteSync(recursive: true);
  }
  stdout.writeln('$title (${spent.elapsed.inSeconds} s)');
  at.said.forEach(stdout.writeln);
  if (at.failed > 0) {
    for (final run in at.runs) {
      run.said.take(40).forEach(stdout.writeln);
    }
  }
  return at.failed == 0;
}

Future<void> main(List<String> args) async {
  final [built, ...words] = args;
  final left = [
    for (final (name, body, kinds) in _cases)
      for (final kind in kinds)
        if (words.every('${kind.name} $name'.contains))
          (title: '${kind.name} $name', body: body, kind: kind),
  ];
  final ran = left.length;
  var bad = 0;
  Future<void> work() async {
    while (left.isNotEmpty) {
      final (:title, :body, :kind) = left.removeAt(0);
      if (!await _run(title, body, kind, built)) bad++;
    }
  }

  await Future.wait([for (var i = 0; i < _wide; i++) work()]);
  stdout.writeln(bad == 0 ? 'all $ran cases hold' : '$bad of $ran cases fail');
  // A word that fits no case is a mistake too.
  exit(bad == 0 && ran > 0 ? 0 : 1);
}
