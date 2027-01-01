/// Two home folders with the same clock: one for Dart, one for Python.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:test/test.dart';

import 'python_twin.dart';

/// The moment that both clocks show: 2027-01-01 at 15:45:45.25 in Warsaw.
const double kTwinNow = 1798814745.25;

/// The two folders of one test.
class TwinHomes {
  /// Creates both, for the running test.
  new({this.now = kTwinNow}) {
    addTearDown(() => _root.deleteSync(recursive: true));
  }

  /// The time in both, as unix seconds.
  final double now;

  final Directory _root = Directory.systemTemp.createTempSync('diet_twin');

  /// The warnings of the Dart side.
  final List<String> warnings = [];

  /// The home folder of the Dart side.
  late final DietHome ours = homeAt('${_root.path}/dart');

  /// The home folder of the Python side.
  late final String theirs = '${_root.path}/python';

  /// The Dart side over another folder.
  DietHome homeAt(String path) => DietHome(
    path,
    clock: () => DateTime.fromMicrosecondsSinceEpoch((now * 1e6).round()),
    warn: warnings.add,
  );

  /// Writes the same file into both homes.
  void seed(String name, Object? json) {
    for (final home in [ours.home, theirs]) {
      File('$home/.local/share/diet_guard/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(json is String ? json : jsonEncode(json));
    }
  }

  /// Runs [code] over the folder of Python, and returns what it prints.
  Object? python(String code) => runPython(theirs, code, now: now);

  /// Runs [code] over the folder of Dart.
  Object? pythonOnOurs(String code) => runPython(ours.home, code, now: now);

  /// Expects the same bytes in the file [name] of both.
  void expectSame(String name) {
    String read(String home) =>
        File('$home/.local/share/diet_guard/$name').readAsStringSync();
    expect(read(ours.home), read(theirs), reason: name);
  }
}

/// [value] as JSON gives it back.
Object? plain(Object? value) => jsonDecode(jsonEncode(value));
