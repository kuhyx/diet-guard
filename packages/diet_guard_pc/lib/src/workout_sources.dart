/// Collects the workouts of the last weeks from the files on this PC: the
/// RunnerUp recordings and the screen-locker log.
library;

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:diet_guard/models/workout_session.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/offset_time.dart';
import 'package:diet_guard_pc/src/workout_log.dart';
import 'package:diet_guard_pc/src/workout_text.dart';
import 'package:python_compat/python_compat.dart';
import 'package:xml/xml.dart';

const int _windowDays = 28;
const String _tcx =
    'http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2';
const Map<String, String> _kinds = {
  'running': 'run',
  'run': 'run',
  'walking': 'walk',
  'walk': 'walk',
  'hiking': 'walk',
  'biking': 'cycle',
  'cycling': 'cycle',
  'stationary bike': 'cycle',
  'strength': 'strength',
  'gym': 'strength',
  'weights': 'strength',
};
final RegExp _minutesText = RegExp(r'\((\d+(?:\.\d+)?) min');

String _kindOf(String sport) =>
    _kinds[pythonStrip(sport).toLowerCase()] ?? 'other';

/// Reads the workouts that the PC publishes for the phone.
class WorkoutSources {
  /// Creates the reader for [home].
  const new(this.home);

  /// Where the files are and what time it is.
  final DietHome home;

  List<Directory> get _runnerUp => [
    Directory('${home.home}/data/cloud/RunnerUp'),
    Directory('${home.home}/data/cloud/RunnerUp/processed'),
  ];

  /// Whether this PC has any source at all.
  bool get available =>
      _runnerUp.any((folder) => folder.existsSync()) ||
      workoutLogFile(home).existsSync();

  /// Every workout since four weeks ago, by day.
  List<Session> collect() {
    final since = '${Day.of(home.now()) - _windowDays}';
    final runs = _runs(since);
    final recorded = {for (final run in runs) run.day};
    final log = readWorkoutLog(workoutLogFile(home), home.warn);
    final all = [
      ...runs,
      for (final day in log.keys.toList()..sort())
        if (day.compareTo(since) >= 0)
          ..._ofDay(day, log[day]!, recorded: recorded.contains(day)),
    ];
    mergeSort(all, compare: _byDay);
    return all;
  }

  static int _byDay(Session a, Session b) {
    final day = a.day.compareTo(b.day);
    if (day != 0) return day;
    final kind = a.kind.compareTo(b.kind);
    return kind != 0 ? kind : a.minutes.compareTo(b.minutes);
  }

  List<Session> _runs(String since) {
    final found = <String, Session>{};
    for (final folder in _runnerUp) {
      if (!folder.existsSync()) continue;
      final files = [
        for (final file in folder.listSync().whereType<File>())
          if (file.path.endsWith('.tcx')) file.path,
      ]..sort();
      for (final path in files) {
        final read = _recording(path);
        if (read == null || read.$2.day.compareTo(since) < 0) continue;
        found.putIfAbsent(read.$1, () => read.$2);
      }
    }
    final runs = found.values.toList();
    mergeSort(runs, compare: (a, b) => a.day.compareTo(b.day));
    return runs;
  }

  (String, Session)? _recording(String path) {
    try {
      final activity = XmlDocument.parse(File(path).readAsStringSync())
          .rootElement
          .getElement('Activities', namespaceUri: _tcx)
          ?.getElement('Activity', namespaceUri: _tcx);
      final id = _textOf(activity, 'Id', '');
      final started = id.isEmpty ? null : OffsetTime.local(id);
      if (activity == null || id.isEmpty) return null;
      if (started == null) throw FormatException('not a time', id);
      var seconds = 0.0;
      var metres = 0.0;
      for (final lap in activity.findElements('Lap', namespaceUri: _tcx)) {
        seconds += double.parse(_textOf(lap, 'TotalTimeSeconds', '0'));
        metres += double.parse(_textOf(lap, 'DistanceMeters', '0'));
      }
      final sport = activity.getAttribute('Sport') ?? 'Other';
      return (
        id,
        Session(
          day: '$started'.substring(0, 10),
          kind: _kindOf(sport),
          minutes: seconds / 60,
          km: metres > 0 ? metres / 1000 : null,
          label: '$sport ${pythonFixed(metres / 1000, 1)} km',
          source: 'runnerup',
          start: '$started',
          end: '${started + minutesOf(seconds / 60)}',
        ),
      );
    } on Exception catch (error) {
      home.warn('Unreadable TCX $path ($error); skipped');
      return null;
    }
  }

  static String _textOf(XmlElement? element, String name, String none) =>
      element?.getElement(name, namespaceUri: _tcx)?.innerText ?? none;

  static List<Session> _ofDay(
    String day,
    List<Map<String, Object?>> entries, {
    required bool recorded,
  }) {
    final types = {for (final entry in entries) workoutOf(entry)?['type']};
    final sessions = <Session>[];
    for (final entry in entries) {
      final item = workoutOf(entry);
      final minutes = item == null ? null : _minutesOf(item);
      if (item == null || minutes == null || !(minutes > 0)) continue;
      final type = item['type'];
      final label = pythonStrOf(
        item.containsKey('source') ? item['source'] : type,
      );
      if (type == 'pc_workout_verified' ||
          (type == 'phone_verified' &&
              !types.contains('pc_workout_verified'))) {
        final (start, end) = loggedWindow(entry['timestamp'], minutes);
        sessions.add(
          Session(
            day: day,
            kind: 'strength',
            minutes: minutes,
            km: null,
            label: label,
            source: 'screen-locker',
            start: start,
            end: end,
          ),
        );
      } else if (type == 'manual_workout') {
        sessions.add(manualSession(day, item, minutes, label));
      } else if (type == 'runnerup_verified' && !recorded) {
        final parts = label.split(':');
        sessions.add(
          Session(
            day: day,
            kind: _kindOf(parts.length > 2 ? parts[1] : 'Running'),
            minutes: minutes,
            km: item.containsKey('distance_km')
                ? pythonFloatOf(item['distance_km'])
                : null,
            label: label,
            source: 'screen-locker',
          ),
        );
      }
    }
    return sessions;
  }

  static double? _minutesOf(Map<String, Object?> item) {
    final typed = item['duration_minutes'];
    final minutes = typed == null ? null : pythonFloatOf(typed);
    if (minutes != null) return minutes;
    final match = _minutesText.firstMatch(pythonStrOf(item['source'] ?? ''));
    return match == null ? null : double.parse(match[1]!);
  }
}
