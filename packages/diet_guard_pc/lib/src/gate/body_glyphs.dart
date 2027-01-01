/// The lines of the body tab, which has almost no words.
///
/// The Python twins are `_gatelock_body_glyphs.py` and
/// `_gatelock_body_glyphs_outlook.py`; the texts must be the same.
// Each part is a list of whole lines; the long ones are split only here.
// ignore_for_file: no_adjacent_strings_in_list
library;

import 'package:diet_guard/services/activity_kcal.dart';
import 'package:diet_guard/services/body_accuracy.dart';
import 'package:diet_guard/services/body_calc.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/body_trend.dart';
import 'package:diet_guard/services/week_plan.dart';
import 'package:diet_guard_pc/src/body_report_outlook.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/gate/day_texts.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:python_compat/python_compat.dart';

const int _sessionsShown = 10;
const int _glyphWidth = 7;

/// The sign of each formula for workouts.
const Map<String, String> _method = {
  'MET': 'MET',
  'ACSM': '↗',
  'Per-km': '/km',
};

/// What the log itself says the body burns.
const String kCalibratedSign = '◈';

/// The target weight.
const String kTargetSign = '⊙';

/// The target weight is reached.
const String kReachedSign = '$kTargetSign ${Sign.ok}';

/// The target weight is never reached at this rate.
const String kOffTrackSign = '$kTargetSign ${Sign.infinite}';

/// Too far away to say when.
const String kFarText = '> 2 y';

/// The goal follows the lowest calories.
const String kAutoSign = '⚙';

const String _trend = '∿';

/// The sign of each [activityChoices] entry.
final Map<String, String> kActivitySigns = {
  'sedentary': '▁',
  'light': '▂',
  'moderate': '▄',
  'very': '▆',
  'extra': '█',
  for (final name in activityFormulas)
    '$measuredPrefix$name': '${Sign.measured} ${_method[name]}',
  calibrated: kCalibratedSign,
};

String _band(String category) {
  const signs = {
    'thinness': '▽',
    'normal': Sign.ok,
    'overweight': '△',
    'obese': '▲',
  };
  for (final MapEntry(key: word, value: sign) in signs.entries) {
    if (category.contains(word)) return sign;
  }
  return Sign.dash;
}

/// The calories that [goal] allows, or what is missing.
String answerText(Target? target, Goal goal) {
  final kcal = target?.kcal;
  if (target == null || kcal == null) {
    final needsLog = goal.activity == calibrated;
    return needsLog ? '$kCalibratedSign ${Sign.empty}' : '';
  }
  final lead = target.maintained
      ? '$kReachedSign  '
      : goal.auto && goal.direction == 'lose'
      ? '$kAutoSign ${short(target.amount)}  '
      : '';
  return '$lead→ $kcal kcal';
}

/// Who the body belongs to, and its newest weight.
List<String> profileGlyphs(BodyView view, DateTime today) {
  final profile = view.profile;
  final (born, tall) = (profile.birth, profile.heightCm);
  final birth = born == null
      ? Sign.dash
      : '$born (${ageOn(Day.parse(born).start, today)})';
  final height = tall == null ? Sign.dash : fixedText(tall);
  final sex = Sign.sex[profile.sex] ?? Sign.dash;
  final newest = view.weights.entries.lastOrNull;
  final weight = newest == null
      ? '${Sign.dash} kg'
      : '${fixedText(newest.value, 1)} kg  ${newest.key}  '
            '${Sign.times}${view.weights.length}';
  return ['${Sign.birth} $birth   $height cm   $sex', '${Sign.amount} $weight'];
}

/// The newest body fat.
List<String> bodyFatGlyphs(BodyView view) {
  final newest = view.bodyFats.entries.lastOrNull;
  if (newest == null) return ['% ${Sign.dash}'];
  final count = '${Sign.times}${view.bodyFats.length}';
  return ['${fixedText(newest.value, 1)}%  ${newest.key}  $count'];
}

/// The BMI and the healthy weights.
List<String> bmiGlyphs(BodyView view) {
  final numbers = view.numbers;
  if (numbers == null) return ['${Sign.body} ?'];
  final (low, high) = numbers.healthy;
  final bmi = numbers.bmi;
  return [
    '${Sign.body} ${fixedText(bmi.bmi, 1)} ${_band(bmi.category)}',
    '${Sign.ok} ${fixedText(low, 1)}${Sign.dash}${fixedText(high, 1)} kg',
  ];
}

/// The ideal weight.
List<String> idealGlyphs(BodyView view) {
  final summary = switch (view.numbers) {
    final numbers? => idealSummary(numbers.ideal),
    null => null,
  };
  if (summary == null) return ['${Sign.ideal} ?'];
  final (average, low, high) = summary;
  final span = '${fixedText(low, 1)}${Sign.dash}${fixedText(high, 1)}';
  return ['${Sign.ideal} ${fixedText(average, 1)} kg  ($span)'];
}

/// What the body burns at rest, by each formula.
List<String> bmrGlyphs(BodyView view) {
  final numbers = view.numbers;
  if (numbers == null) return ['${Sign.resting} ?'];
  final values = [
    for (final Formula(:value) in numbers.bmr)
      if (value != null) fixedText(value),
  ];
  return ['${Sign.resting} ${values.join('  ')} kcal'];
}

/// What the body burns in all, and whether the goal is too low.
List<String> targetGlyphs(BodyView view) {
  final target = view.numbers?.target;
  if (target == null) return ['?'];
  final burned = target.tdee;
  if (target.kcal == null || burned == null) {
    return ['${Sign.measured} ${Sign.empty}'];
  }
  return [
    '= ${fixedText(burned)} kcal',
    if (target.belowFloor) '${Sign.warn} < $minTargetKcal kcal',
  ];
}

/// The workouts and steps.
List<String> activityGlyphs(BodyView view) {
  final stamp = view.activityStamp;
  if (stamp == null && view.steps.isEmpty) {
    return ['${Sign.measured} ${Sign.empty}'];
  }
  final held = stamp ?? '';
  final at = (held.length > 16 ? held.substring(0, 16) : held).replaceAll(
    'T',
    ' ',
  );
  final sessions = view.sessions.reversed.take(_sessionsShown);
  return [
    '${Sign.sync} ${at.isEmpty ? Sign.dash : at}',
    ..._exercise(view),
    for (final session in sessions) _session(session, view.weight),
  ];
}

List<String> _exercise(BodyView view) {
  final exercise = view.exercise;
  if (exercise == null) return const [];
  final means = [
    for (final MapEntry(key: name, value: kcal) in exercise.means.entries)
      '${_method[name] ?? name} ${fixedText(kcal)}',
  ];
  final newest = view.steps.entries.lastOrNull;
  return [
    '${Sign.average} ${exercise.days}   ${means.join('   ')} kcal',
    if (newest != null)
      '${Sign.steps} ${newest.value}  ${newest.key}   '
          '+${fixedText(exercise.stepsKcal)} kcal',
  ];
}

String _session(Session session, double? weight) {
  final km = session.km;
  final far = km == null || km == 0 ? '' : ' ${fixedText(km, 1)} km';
  final burned = weight == null ? null : sessionKcal(session, weight).kcal;
  final kcal = [
    if (burned != null)
      for (final name in activityFormulas)
        '${_method[name]} ${fixedText(burned[name]!)}',
  ];
  return '  ${session.day} ${session.kind.padRight(8)}'
      '${fixedText(session.minutes).padLeft(4)} min$far'
      '${kcal.isEmpty ? '' : '   ${kcal.join('  ')}'}';
}

/// What to eat on the days of this week.
List<String> planGlyphs(WeekPlan plan) {
  const sources = {
    'logged': Sign.ok,
    'typed': Sign.food,
    'plan': '○',
    'unlogged': '?',
  };
  final left = plan.perRemaining;
  return [
    '${Sign.average} ${plan.targetAvg} kcal',
    for (final day in plan.days)
      '  ${day.day.substring(8)}  ${'${day.kcal}'.padLeft(5)}  '
          '${sources[day.source] ?? '?'}',
    if (left == null)
      '${Sign.ok} ${Sign.average} ${fixedText(plan.weekAvg)} kcal'
    else
      '→ $left kcal${plan.belowFloor ? '  ${Sign.warn}' : ''}',
  ];
}

String _dayText(String iso) => iso.split('-').reversed.join('.');

String _when(Projection line, double? days) {
  if (days == null) return Sign.infinite;
  return days > horizonDays ? kFarText : _dayText(line.dayAfter(days));
}

String _prediction(Projection line) {
  if (line.reached) return kReachedSign;
  final days = line.days;
  if (days == null) return kOffTrackSign;
  if (days > horizonDays) return '→ $kFarText';
  final first = _when(line, line.daysFast);
  final last = _when(line, line.daysSlow);
  return '→ ${_dayText(line.dayAfter(days))}  ($first${Sign.dash}$last)';
}

/// The trend, and when the target weight comes.
List<String> outlookGlyphs(BodyView view) {
  final outlook = view.outlook;
  if (outlook == null) return ['$_trend ${Sign.dash} kg'];
  final trend = '$_trend ${kgText(outlook.trendKg ?? 0)} kg';
  final (target, line) = (outlook.targetKg, outlook.projection);
  if (target == null) return [trend];
  final source = outlook.targetIsDefault ? Sign.ideal : Sign.food;
  String week(double rate) => signedText(-rate * DateTime.daysPerWeek, 2);
  return [
    '$kTargetSign ${kgText(target)} kg $source',
    trend,
    if (line == null)
      '${Sign.amount} ${Sign.times}${outlook.fitPoints} < 3'
    else ...[
      '${week(line.rate)} kg/${Sign.span['week']}  '
          '(${week(line.rateFast)}${Sign.dash}${week(line.rateSlow)})',
      _prediction(line),
    ],
  ];
}

/// How well each formula fits what the log shows.
List<String> accuracyGlyphs(BodyView view) {
  final (accuracy, numbers) = (view.outlook?.accuracy, view.numbers);
  if (accuracy == null || numbers == null) {
    return ['${Sign.clock} ${Sign.empty}'];
  }
  final measured = numbers.calibratedKcal;
  return [
    '${Sign.clock} $accuracyWindowDays  ${Sign.food} ${accuracy.days}  '
        '${Sign.amount} ${accuracy.weighedDays}',
    '$_trend ${signedText(accuracy.actualKg)} kg   '
        '= ${fixedText(accuracy.impliedTdee)} kcal',
    for (final check in accuracy.checks)
      _check(check, isClosest: check.choice == accuracy.closest),
    if (measured == null)
      '$kCalibratedSign ${Sign.empty}  '
          '${accuracy.weighedDays}/$minCalibrationDays'
    else
      '$kCalibratedSign ${fixedText(measured)} kcal',
  ];
}

String _check(FormulaCheck check, {required bool isClosest}) {
  final sign = kActivitySigns[check.choice] ?? check.choice;
  return '  ${sign.padRight(_glyphWidth)}${fixedText(check.tdee).padLeft(6)}  '
      '${signedText(check.predictedKg).padLeft(5)} kg'
      '${isClosest ? ' ${Sign.ok}' : ''}';
}
