/// What a typed workout says: its kind, distance and times.
library;

import 'package:diet_guard/models/workout_session.dart';
import 'package:diet_guard_pc/src/offset_time.dart';
import 'package:python_compat/python_compat.dart';

final RegExp _walk = RegExp(
  r'\b(walk|walking|walked|hike|hiking|hiked)\b',
  caseSensitive: false,
);
final RegExp _run = RegExp(
  r'\b(run|running|ran|jog|jogging|jogged)\b',
  caseSensitive: false,
);
final RegExp _distance = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(km|kilomet(?:er|re)s?|m|met(?:er|re)s?)\b',
  caseSensitive: false,
);

const Map<String, String> _sports = {
  'running': 'run',
  'walking': 'walk',
  'hiking': 'walk',
  'cycling': 'cycle',
  'biking': 'cycle',
  'strength': 'strength',
  'gym': 'strength',
};

String _kind(Map<String, Object?> item, String text) {
  Object? said(String key) => pythonTruthOf(item[key]) ? item[key] : null;
  final sport = pythonStrOf(said('activity_type') ?? said('sport') ?? '')
      .toLowerCase();
  if (_sports[sport] case final kind?) return kind;
  if (_run.hasMatch(text)) return 'run';
  if (_walk.hasMatch(text)) return 'walk';
  return 'other';
}

double? _kmIn(String text) {
  final match = _distance.firstMatch(text);
  if (match == null) return null;
  final value = double.parse(match[1]!.replaceAll(',', '.'));
  return match[2]!.toLowerCase().startsWith('k') ? value : value / 1000;
}

(String?, String?) _clockWindow(String day, Map<String, Object?> item) {
  OffsetTime? at(String key) => item.containsKey(key)
      ? OffsetTime.local('${day}T${pythonStrOf(item[key])}')
      : null;
  final (start, end) = (at('start_time'), at('end_time'));
  if (start == null || end == null) return (null, null);
  final over = end.moment.isBefore(start.moment);
  return ('$start', '${over ? end + const Duration(days: 1) : end}');
}

/// The start and end of a workout that was logged at [stamp], when it ended.
(String?, String?) loggedWindow(Object? stamp, double minutes) {
  final end = OffsetTime.local(pythonStrOf(stamp));
  if (end == null) return (null, null);
  return ('${end + minutesOf(-minutes)}', '$end');
}

/// The session of a workout typed by hand.
Session manualSession(
  String day,
  Map<String, Object?> item,
  double minutes,
  String label,
) {
  final text = item.values.whereType<String>().join(' ');
  final kind = _kind(item, text);
  final typed = item['distance_km'];
  final km = typed == null ? null : pythonFloatOf(typed);
  final (start, end) = _clockWindow(day, item);
  return Session(
    day: day,
    kind: kind,
    minutes: minutes,
    km: km ?? (kind == 'run' || kind == 'walk' ? _kmIn(text) : null),
    label: label,
    source: 'manual',
    start: start,
    end: end,
  );
}
