/// The body document (`body.json`) on the PC: profile, weights, body fat,
/// steps and workouts, every value with the moment it was set.
library;

import 'package:collection/collection.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/workout_session.dart';
import 'package:diet_guard/services/body_calc.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/goal_wire.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:python_compat/python_compat.dart';

/// The document: a section name to its cells.
typedef BodyDoc = Map<String, Map<String, Object?>>;

/// The sections, in the order the file has them in memory.
const List<String> kBodySections = [
  'profile',
  'weights',
  'bodyfat',
  'activity',
  'steps',
];

/// The lightest weight that is believed.
const double kMinKg = 20;

/// The heaviest weight that is believed.
const double kMaxKg = 400;

/// The profile as far as it is filled in.
class Profile {
  /// Creates the profile.
  const new({this.birth, this.heightCm, this.sex});

  /// The birth date as an ISO date.
  final String? birth;

  /// The height.
  final double? heightCm;

  /// `m` or `f`.
  final String? sex;

  /// Whether nothing is missing.
  bool get complete => birth != null && heightCm != null && sex != null;

  /// The numbers the formulas need; null while the profile has a gap.
  Biometrics? biometrics(double weightKg, DateTime today) {
    final (born, height) = (birth, heightCm);
    if (born == null || height == null || sex == null) return null;
    return Biometrics(
      weightKg: weightKg,
      heightCm: height,
      ageYears: ageOn(Day.parse(born).start, today).toDouble(),
      isMale: sex == 'm',
    );
  }
}

/// A weigh-in that came from somewhere else, not yet in the document.
typedef WeightCandidate = ({String day, double kg, String src, String t});

final RegExp _zone = RegExp(r'(?:Z|[-+]\d{2}(?::?\d{2})?[\d:.]*)$');

/// Milliseconds of a stored stamp; 0 if it is not one. Without an offset it is
/// UTC, as on the phone's side of the sync.
int stampMs(Object? stamp) {
  final text = pythonStrOf(stamp);
  final moment = pythonInstantOf(text);
  if (moment == null) return 0;
  final named = text.length > 10 && _zone.hasMatch(text.substring(10));
  final utc = named ? moment : moment.add(moment.timeZoneOffset);
  return utc.microsecondsSinceEpoch ~/ 1000;
}

double? _number(Object? value) => value is num ? value.toDouble() : null;

double? _cellNumber(Object? cell, String field) =>
    cell is Map<String, Object?> ? _number(cell[field]) : null;

/// Reads and writes `body.json`.
class BodyStore {
  /// Creates the store for [home].
  const new(this.home);

  /// Where the files are and what time it is.
  final DietHome home;

  String get _stamp => isoLocalSeconds(home.now());

  /// The document; a section that is missing or broken is empty.
  BodyDoc read() {
    final raw = readJsonObject(home.body);
    if (raw == null && home.body.existsSync()) {
      home.warn('Unreadable body file ${home.body.path}; treating as empty');
    }
    return {
      for (final section in kBodySections)
        section: switch (raw?[section]) {
          final Map<String, Object?> cells => cells,
          _ => {},
        },
    };
  }

  /// Writes the document in one step.
  void write(BodyDoc doc) =>
      writeJsonFile(home.body, {'v': 1, ...doc}, indent: 1, sortKeys: true);

  /// The value of a stamped profile field.
  Object? profileValue(String name) => switch (read()['profile']![name]) {
    final Map<String, Object?> cell => cell['v'],
    _ => null,
  };

  /// The profile; a value that makes no sense counts as missing.
  Profile profile() {
    final birth = profileValue('birth');
    final height = _number(profileValue('height_cm'));
    final sex = profileValue('sex');
    return Profile(
      birth: birth is String && Day.tryParse(birth) != null ? birth : null,
      heightCm: height != null && height > 0 ? height : null,
      sex: sex == 'm' || sex == 'f' ? sex! as String : null,
    );
  }

  /// Sets profile fields, all with the stamp of now.
  void setProfile(Map<String, Object?> fields) {
    final doc = read();
    final stamp = _stamp;
    for (final MapEntry(:key, :value) in fields.entries) {
      doc['profile']![key] = {'v': value, 't': stamp};
    }
    write(doc);
  }

  Map<String, double> _series(String section, String field) {
    final cells = read()[section]!;
    return {
      for (final day in cells.keys.toList()..sort())
        if (_cellNumber(cells[day], field) case final double value
            when Day.tryParse(day) != null)
          day: value,
    };
  }

  /// Every weigh-in that is not deleted, by day, oldest first.
  Map<String, double> weights() => _series('weights', 'kg');

  /// The last weigh-in.
  (String, double)? newestWeight() => switch (weights().entries.lastOrNull) {
    MapEntry(:final key, :final value) => (key, value),
    null => null,
  };

  /// Logs (or, with null, deletes) the weight of [day].
  void setWeight(String day, double? kg, {String src = 'manual'}) {
    final doc = read();
    doc['weights']![day] = {
      'kg': kg == null ? null : pythonRound(kg, 2),
      'src': src,
      't': _stamp,
    };
    write(doc);
  }

  /// Takes the weigh-ins that are newer than what the document has; returns
  /// how many.
  int applyWeightCandidates(List<WeightCandidate> candidates) {
    final doc = read();
    final weights = doc['weights']!;
    var applied = 0;
    for (final (:day, :kg, :src, :t) in candidates) {
      final held = weights[day];
      final heldAt = held is Map<String, Object?> ? held['t'] : null;
      if (held != null && stampMs(heldAt) >= stampMs(t)) continue;
      weights[day] = {'kg': kg, 'src': src, 't': t};
      applied++;
    }
    if (applied > 0) write(doc);
    return applied;
  }

  /// Every body-fat reading that is not deleted, by day, oldest first.
  Map<String, double> bodyFats() => _series('bodyfat', 'pct');

  /// Logs (or, with null, deletes) the body fat of [day].
  void setBodyFat(String day, double? pct) {
    final doc = read();
    doc['bodyfat']![day] = {
      'pct': pct == null ? null : pythonRound(pct, 1),
      't': _stamp,
    };
    write(doc);
  }

  /// The steps outside workouts, by day, oldest first.
  Map<String, int> dailySteps() => {
    for (final MapEntry(:key, :value) in _series('steps', 'n').entries)
      key: value.toInt(),
  };

  /// The published workouts and when they were published.
  ({List<Session> sessions, String? stamp}) activity() {
    final section = read()['activity']!;
    final (stamp, raw) = (section['t'], section['sessions']);
    if (raw is! List || stamp is! String) return (sessions: [], stamp: null);
    return (
      sessions: [for (final item in raw) ?sessionFromJson(item)],
      stamp: stamp,
    );
  }

  /// Publishes the workouts; false when they are there already.
  bool setActivity(List<Session> sessions) {
    final doc = read();
    final payload = [for (final session in sessions) sessionToJson(session)];
    if (const DeepCollectionEquality().equals(
      doc['activity']!['sessions'],
      payload,
    )) {
      return false;
    }
    doc['activity'] = {'sessions': payload, 't': _stamp};
    write(doc);
    return true;
  }

  /// The saved goal.
  Goal savedGoal() => goalFromJson(profileValue(goalField));

  /// Saves the goal.
  void setGoal(Goal goal) => setProfile({goalField: goalToJson(goal)});

  /// The typed target weight; null when the default counts.
  double? savedTargetKg() => targetFromRaw(profileValue(targetField));

  /// Saves the target weight; null goes back to the default.
  void setTargetKg(double? kg) => setProfile({targetField: kg});
}

/// A workout as the document stores it.
Map<String, Object?> sessionToJson(Session session) => {
  'day': session.day,
  'kind': session.kind,
  'min': session.minutes,
  'km': session.km,
  'label': session.label,
  'src': session.source,
  'start': session.start,
  'end': session.end,
};

/// Reads a stored workout; null when it is not one.
Session? sessionFromJson(Object? raw) {
  if (raw is! Map<String, Object?>) return null;
  final minutes = _number(raw['min']);
  final km = _number(raw['km']);
  if (raw case {'day': final String day, 'kind': final String kind}
      when minutes != null &&
          minutes != 0 &&
          (raw['km'] == null || km != null)) {
    String text(String key) =>
        raw.containsKey(key) ? pythonStrOf(raw[key]) : '';
    String? stamp(String key) => switch (raw[key]) {
      final String value when pythonInstantOf(value) != null => value,
      _ => null,
    };
    return Session(
      day: day,
      kind: kind,
      minutes: minutes,
      km: km,
      label: text('label'),
      source: text('src'),
      start: stamp('start'),
      end: stamp('end'),
    );
  }
  return null;
}
