/// How well each maintenance formula matches what the scale actually did.
///
/// Over the last [accuracyWindowDays] full days, only days with logged food
/// whose trend (and the day before's) is known: predicted change per formula
/// = `sum(intake - TDEE) / 7700` (each day's TDEE at that day's trend
/// weight), actual = the sum of the trend changes, implied maintenance =
/// `sum(intake - 7700 x trend change) / days`. The formula nearest the
/// implied figure is marked. **Calibrated** TDEE at weight `W` = implied +
/// (Mifflin(W) - Mifflin(mean trend)) x 1.2, offered with
/// [minCalibrationDays] weighed, food-logged days.
///
/// Port of `diet_guard/_body_accuracy.py`, gated by the shared
/// `tests/fixtures/body_trend.json`.
library;

import 'package:diet_guard_app/services/activity_kcal.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/services/body_steps.dart';
import 'package:diet_guard_app/services/body_trend.dart';

/// Days the accuracy table looks back.
const int accuracyWindowDays = 28;

/// Weighed, food-logged days needed before Calibrated is offered.
const int minCalibrationDays = 14;

const double _sedentary = 1.2;

/// One activity choice against the window.
class FormulaCheck {
  /// Creates a row.
  const FormulaCheck(this.choice, this.tdee, this.predictedKg);

  /// An [activityChoices] key.
  final String choice;

  /// Mean TDEE over the used days.
  final double tdee;

  /// Predicted change, kg (negative = lost).
  final double predictedKg;
}

/// The accuracy table.
class Accuracy {
  /// Creates the table.
  const Accuracy({
    required this.days,
    required this.weighedDays,
    required this.actualKg,
    required this.impliedTdee,
    required this.meanKg,
    required this.checks,
    required this.closest,
  });

  /// Food-logged days used.
  final int days;

  /// Of those, days with a real weigh-in.
  final int weighedDays;

  /// Sum of their trend changes (negative = lost).
  final double actualKg;

  /// Maintenance the intake and trend imply, kcal/day.
  final double impliedTdee;

  /// Mean trend weight over the used days.
  final double meanKg;

  /// One row per activity choice (levels, then measured).
  final List<FormulaCheck> checks;

  /// The choice whose mean TDEE is nearest [impliedTdee].
  final String closest;

  /// Enough weighed, food-logged days to offer Calibrated.
  bool get calibratedOk => weighedDays >= minCalibrationDays;
}

Biometrics _at(Biometrics bio, double kg) => Biometrics(
  weightKg: kg,
  heightCm: bio.heightCm,
  ageYears: bio.ageYears,
  isMale: bio.isMale,
);

Map<String, double> _exercise(
  List<Session> sessions,
  int? steps,
  Biometrics bio,
) {
  final totals = {for (final name in activityFormulas) name: 0.0};
  for (final session in sessions) {
    sessionKcal(session, bio.weightKg).kcal.forEach((name, kcal) {
      totals[name] = totals[name]! + kcal;
    });
  }
  if (steps != null) {
    final extra = stepKcal(steps, bio);
    for (final name in activityFormulas) {
      totals[name] = totals[name]! + extra;
    }
  }
  return totals;
}

List<(String, double)> _dayTdees(
  Biometrics bio,
  double? bodyFatPct,
  Map<String, double> exercise,
) {
  final bmr = tableBmr(bio, bodyFatPct).value ?? 0;
  return [
    for (final level in activityLevels) (level.key, bmr * level.factor),
    for (final name in activityFormulas)
      ('$measuredPrefix$name', bmr * _sedentary + exercise[name]!),
  ];
}

String _dateKey(DateTime day) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${day.year.toString().padLeft(4, '0')}-${two(day.month)}'
      '-${two(day.day)}';
}

/// The accuracy table for the last [accuracyWindowDays]; null without data.
Accuracy? accuracy({
  required List<(String, double)> weights,
  required Map<String, double> kcalByDay,
  required Biometrics bio,
  required double? bodyFatPct,
  required List<Session> sessions,
  required Map<String, int> stepsByDay,
  required DateTime today,
}) {
  final trend = {for (final (day, kg) in dailyTrend(weights)) day: kg};
  final weighed = {for (final (day, _) in weights) day};
  final totals = <String, double>{};
  var days = 0;
  var weighedDays = 0;
  var actual = 0.0;
  var implied = 0.0;
  var meanKg = 0.0;
  var intakeSum = 0.0;
  for (var back = accuracyWindowDays; back > 0; back--) {
    final day = _dateKey(DateTime(today.year, today.month, today.day - back));
    final prev = _dateKey(
      DateTime(today.year, today.month, today.day - back - 1),
    );
    final intake = kcalByDay[day] ?? 0;
    final kg = trend[day];
    final before = trend[prev];
    if (intake <= 0 || kg == null || before == null) continue;
    final change = kg - before;
    days++;
    if (weighed.contains(day)) weighedDays++;
    actual += change;
    intakeSum += intake;
    implied += intake - kcalPerKg * change;
    meanKg += kg;
    final dayBio = _at(bio, kg);
    final exercise = _exercise(
      [
        for (final s in sessions)
          if (s.day == day) s,
      ],
      stepsByDay[day],
      dayBio,
    );
    for (final (choice, tdee) in _dayTdees(dayBio, bodyFatPct, exercise)) {
      totals[choice] = (totals[choice] ?? 0) + tdee;
    }
  }
  if (days == 0) return null;
  final checks = [
    for (final MapEntry(key: choice, value: total) in totals.entries)
      FormulaCheck(choice, total / days, (intakeSum - total) / kcalPerKg),
  ];
  final impliedTdee = implied / days;
  var closest = checks.first;
  for (final check in checks) {
    if ((check.tdee - impliedTdee).abs() < (closest.tdee - impliedTdee).abs()) {
      closest = check;
    }
  }
  return Accuracy(
    days: days,
    weighedDays: weighedDays,
    actualKg: actual,
    impliedTdee: impliedTdee,
    meanKg: meanKg / days,
    checks: checks,
    closest: closest.choice,
  );
}

/// The Calibrated TDEE at [bio]'s weight; null without enough data.
double? calibratedTdee(Accuracy? acc, Biometrics bio) {
  if (acc == null || !acc.calibratedOk) return null;
  return acc.impliedTdee +
      (mifflinStJeorBmr(bio) - mifflinStJeorBmr(_at(bio, acc.meanKg))) *
          _sedentary;
}
