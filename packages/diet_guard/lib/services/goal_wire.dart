/// The goal and the target weight as the body document stores them: one
/// stamped profile field each, the same for the phone and the PC.
library;

import 'package:diet_guard/services/body_energy.dart';

/// The profile field that holds the goal.
const String goalField = 'goal';

/// The profile field that holds the typed target weight.
const String targetField = 'target_kg';

const int _maxFloor = 6000;
const double _minKg = 20;
const double _maxKg = 400;

/// The stored form of [goal].
Map<String, Object> goalToJson(Goal goal) => {
  'dir': goal.direction,
  'amt': goal.amount,
  'wu': goal.weightUnit,
  'tu': goal.timeUnit,
  'act': goal.activity,
  'auto': goal.auto,
  'fl': goal.floor,
};

/// Reads a stored goal; each part that makes no sense becomes the default.
Goal goalFromJson(Object? raw) {
  if (raw is! Map) return defaultGoal;
  final dir = raw['dir'];
  final amt = raw['amt'];
  final wu = raw['wu'];
  final tu = raw['tu'];
  final act = raw['act'];
  final fl = raw['fl'];
  return defaultGoal.copyWith(
    direction: dir is String && directions.contains(dir) ? dir : null,
    amount: amt is num && amt >= 0 ? amt.toDouble() : null,
    weightUnit: wu is String && weightUnits.containsKey(wu) ? wu : null,
    timeUnit: tu is String && timeUnits.containsKey(tu) ? tu : null,
    activity: act is String && activityChoices.contains(act) ? act : null,
    auto: raw['auto'] == true ? true : null,
    floor: fl is num && fl >= minTargetKcal && fl <= _maxFloor
        ? fl.toInt()
        : null,
  );
}

/// Reads a stored target weight; null when unset or out of range.
double? targetFromRaw(Object? raw) =>
    raw is num && raw >= _minKg && raw <= _maxKg ? raw.toDouble() : null;
