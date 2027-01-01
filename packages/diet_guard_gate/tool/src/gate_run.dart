/// The gate command of either version, over a home folder of its own.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gatelock_window/nested.dart';

/// The version of the gate.
enum Kind {
  /// `python -m diet_guard`.
  python,

  /// The folder of `scripts/build_pc.sh`.
  dart;

  /// The other one.
  Kind get twin => this == python ? dart : python;
}

/// The repo.
final Directory _repo = File.fromUri(Platform.script)
    .parent
    .parent
    .parent
    .parent;

// The packages of the user are found by HOME, which is another one here.
const _python = '''
import runpy, site, sys
site.addsitedir(sys.argv.pop(1))
sys.path.insert(0, sys.argv.pop(1))
runpy.run_module('diet_guard', run_name='__main__', alter_sys=True)
''';

/// A home folder where two meals are owed now. It needs a clock that is at
/// 0:30 or later.
class GateHome {
  /// An empty one; [built] is the folder of `scripts/build_pc.sh`.
  new(this.built) {
    final now = DateTime.now();
    final last = now.hour * 60 + now.minute - 5;
    final first = last - 15;
    if (first < 0) throw StateError('too early in the day for this test');
    seed('.meal_schedule', {
      'v': 1,
      'e': {
        '1970-01-01': {
          'f': first ~/ 60,
          'l': last ~/ 60,
          'n': 2,
          'fm': first,
          'lm': last,
          't': '1970-01-01T01:00:00+01:00',
        },
      },
    });
  }

  /// The folder of the Dart version.
  final String built;

  /// The folder.
  final Directory folder = Directory.systemTemp.createTempSync('diet_nested');

  /// What was eaten.
  File get foodLog =>
      File('${folder.path}/.local/share/diet_guard/food_log.json');

  /// Writes a file of the state.
  void seed(String name, Object json) =>
      File('${folder.path}/.local/share/diet_guard/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(json));

  late final String _site =
      Process.runSync('/usr/bin/python3', [
            '-c',
            'import site; print(site.getusersitepackages(), end="")',
          ]).stdout
          as String;

  (String, List<String>) _command(Kind kind) => switch (kind) {
    .python => ('/usr/bin/python3', ['-c', _python, _site, _repo.path]),
    .dart => ('$built/diet_guard', const []),
  };

  Map<String, String> _environment(String display) => {
    'DISPLAY': display,
    'HOME': folder.path,
    'XDG_RUNTIME_DIR': folder.path,
    'GATELOCK_RUNTIME_DIR': folder.path,
    'LC_ALL': 'C.UTF-8',
    'PATH': '/usr/bin',
    'PYTHONDONTWRITEBYTECODE': '1',
  };

  /// Runs a command that ends by itself, with a clock that is [late].
  Future<(int, String)> run(
    Kind kind,
    List<String> args, {
    Duration late = Duration.zero,
  }) async {
    final (program, first) = _command(kind);
    final ended = await Process.run(
      'faketime',
      ['-f', '-${late.inSeconds}', program, ...first, ...args],
      includeParentEnvironment: false,
      environment: _environment(':none'),
    );
    return (ended.exitCode, '${ended.stdout}${ended.stderr}');
  }

  /// Starts the gate on [display]. It gets nothing of this session.
  Future<GateRun> gate(
    Kind kind,
    String display, {
    List<String> more = const [],
  }) async {
    final (program, first) = _command(kind);
    return GateRun._(
      await Process.start(
        program,
        [...first, 'gate', ...more],
        includeParentEnvironment: false,
        environment: _environment(display),
      ),
    );
  }
}

/// A running gate, and what it has said.
class GateRun {
  new _(this._process) {
    for (final stream in [_process.stdout, _process.stderr]) {
      stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(said.add);
    }
    unawaited(_process.exitCode.then((code) => _code = code));
  }

  final Process _process;
  int? _code;

  /// All lines, of both streams.
  final List<String> said = [];

  /// The exit code, or minus the signal; null while it runs.
  int? get code => _code;

  /// Whether it runs.
  bool get runs => _code == null;

  /// Whether it ends within [limit].
  Future<bool> ends([Duration limit = const Duration(seconds: 15)]) =>
      becomes(() => !runs, limit: limit);

  /// Ends the program that holds the screen, as a crash does. The Python one
  /// is the gate command itself.
  Future<void> crash() async {
    final child = await Process.run('pgrep', ['-P', '${_process.pid}']);
    final window = int.tryParse('${child.stdout}'.trim().split('\n').first);
    Process.killPid(window ?? _process.pid, ProcessSignal.sigkill);
  }

  /// Asks it to end.
  void stop([ProcessSignal signal = ProcessSignal.sigterm]) =>
      _process.kill(signal);
}
