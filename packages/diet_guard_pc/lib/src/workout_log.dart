/// The screen-locker workout log, read only: which workouts a day has.
library;

import 'dart:io';

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:python_compat/python_compat.dart';

/// The entries of each day.
typedef WorkoutLog = Map<String, List<Map<String, Object?>>>;

const String _runnerUp = 'runnerup_verified';

/// Where screen-locker keeps its log on this PC.
File workoutLogFile(DietHome home) =>
    File('${home.home}/src/screen-locker/screen_locker/log.json');

/// Reads the log; a day with one entry may have it without a list. A manual
/// walk that a GPS walk covers is left out.
WorkoutLog readWorkoutLog(File file, void Function(String) warn) {
  if (!file.existsSync()) return {};
  final raw = readJsonObject(file);
  if (raw == null) {
    warn('screen-locker log unreadable (${file.path}); no workouts from it');
    return {};
  }
  return _dropCoveredWalks({
    for (final MapEntry(:key, :value) in raw.entries)
      if (value is List<Object?>)
        key: value.whereType<Map<String, Object?>>().toList()
      else if (value is Map<String, Object?>)
        key: [value],
  });
}

/// The workout of an entry; null when it has none.
Map<String, Object?>? workoutOf(Map<String, Object?> entry) =>
    switch (entry['workout_data']) {
      final Map<String, Object?> data => data,
      _ => null,
    };

WorkoutLog _dropCoveredWalks(WorkoutLog log) {
  final covered = _walkedDays(log);
  return {
    for (final MapEntry(key: day, value: entries) in log.entries)
      if (!covered.contains(day))
        day: entries
      else if (entries.where((e) => !_isManualWalk(e)).toList() case final kept
          when kept.isNotEmpty)
        day: kept,
  };
}

bool _isManualWalk(Map<String, Object?> entry) {
  final data = workoutOf(entry);
  return data != null &&
      data['type'] == 'manual_workout' &&
      pythonStrOf(data['activity_type']).toLowerCase().contains('walk');
}

Set<String> _walkedDays(WorkoutLog log) => {
  for (final MapEntry(key: day, value: entries) in log.entries)
    for (final entry in entries)
      if (workoutOf(entry) case final data? when data['type'] == _runnerUp) ...{
        day,
        ?_dayBefore(day, data),
      },
};

final RegExp _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// The day before [day] when the workout started there: a walk over midnight.
String? _dayBefore(String day, Map<String, Object?> data) {
  final filed = _isoDay.hasMatch(day) ? Day.tryParse(day) : null;
  final end = _number(data['completed_at']);
  final minutes = _number(data['duration_minutes']);
  if (filed == null || end == null || minutes == null) return null;
  final started = localDateKey(
    DateTime.fromMicrosecondsSinceEpoch(((end - minutes * 60) * 1e6).round()),
  );
  return started == '${filed - 1}' ? started : null;
}

double? _number(Object? value) => switch (value) {
  final num number => number.toDouble(),
  final String text => pythonFloatOf(text),
  _ => null,
};
