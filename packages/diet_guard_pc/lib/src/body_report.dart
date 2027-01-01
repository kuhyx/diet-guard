/// The body report: one list of lines for each part.
// Each part is a list of whole lines; the long ones are split only here.
// ignore_for_file: no_adjacent_strings_in_list
library;

import 'package:diet_guard/services/activity_kcal.dart';
import 'package:diet_guard/services/body_calc.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/body_steps.dart';
import 'package:diet_guard/services/week_plan.dart';
import 'package:diet_guard_pc/src/body_report_outlook.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/text_wrap.dart';
import 'package:python_compat/python_compat.dart';

const int _nameWidth = 24;
const int _sessionsShown = 10;
const int _wrapAt = 88;
const List<String> _needs = [
  'Set birth date, height, sex and a weight to see the numbers.',
];
const String _primeNote =
    'BMI Prime = BMI / 25: 1.00 is the top of the healthy range, so 1.02 '
    'means 2% above it.';
const String _trefethenNote =
    "Trefethen's new BMI = 1.3 x kg / m^2.5: corrects classic BMI, which "
    'over-reads tall people and under-reads short ones.';
const String _methodsNote =
    'MET = standard activity values x your weight x time. ACSM = American '
    'College of Sports Medicine running/walking equation from your speed. '
    'Per-km = ~0.9 kcal per kg per km running, ~0.5 walking. All are energy '
    'above resting.';

/// Who the numbers are for.
List<String> profileLines(BodyView view, DateTime today) {
  final profile = view.profile;
  final birth = profile.birth;
  final height = profile.heightCm;
  final born = birth == null
      ? 'birth date not set'
      : 'born $birth (${ageOn(Day.parse(birth).start, today)} y)';
  final tall = height == null ? 'height not set' : '${fixedText(height)} cm';
  final sex = switch (profile.sex) {
    'm' => 'male',
    'f' => 'female',
    _ => 'sex not set',
  };
  final newest = view.weights.entries.lastOrNull;
  return [
    'Profile: $born, $tall, $sex',
    if (newest == null)
      'Weight:  no weight logged yet'
    else
      'Weight:  ${fixedText(newest.value, 1)} kg on ${newest.key} '
          '(${view.weights.length} weigh-ins)',
  ];
}

/// The last body-fat reading.
List<String> bodyFatLines(BodyView view) => [
  if (view.bodyFats.entries.lastOrNull case final newest?)
    'Body fat: ${fixedText(newest.value, 1)}% on ${newest.key} '
        '(${view.bodyFats.length} readings) -- targets use Katch-McArdle.'
  else
    'Body fat: not logged (log one to use Katch-McArdle).',
];

/// The body mass index and the healthy weights.
List<String> bmiLines(BodyView view) {
  final numbers = view.numbers;
  if (numbers == null) return _needs;
  final bmi = numbers.bmi;
  final (low, high) = numbers.healthy;
  return [
    'BMI ${fixedText(bmi.bmi, 1)} (${bmi.category})',
    'Healthy weight for your height (BMI 18.5-24.9): '
        '${fixedText(low, 1)}-${fixedText(high, 1)} kg',
    'BMI Prime ${fixedText(bmi.prime, 2)}   '
        'Trefethen ${fixedText(bmi.trefethen, 1)}',
    ...wrapText(_primeNote, _wrapAt, indent: '  '),
    ...wrapText(_trefethenNote, _wrapAt, indent: '  '),
  ];
}

/// The ideal weight by each formula.
List<String> idealLines(BodyView view) {
  final ideal = view.numbers?.ideal;
  if (ideal == null) return _needs;
  String row(String name, String value) =>
      '  ${name.padRight(_nameWidth)}$value';
  return [
    'Ideal weight:',
    for (final Formula(:name, :value) in ideal)
      row(name, value == null ? 'n/a (< 152 cm)' : '${fixedText(value, 1)} kg'),
    if (idealSummary(ideal) case (final mean, final low, final high)) ...[
      row('Average of all', '${fixedText(mean, 1)} kg'),
      row('Ideal range', '${fixedText(low, 1)}-${fixedText(high, 1)} kg'),
    ],
  ];
}

/// The resting burn by each formula.
List<String> bmrLines(BodyView view) => switch (view.numbers) {
  null => _needs,
  final numbers => [
    'Resting metabolism (kcal/day):',
    for (final Formula(:name, :value) in numbers.bmr)
      '  ${name.padRight(_nameWidth + 8)}'
          '${value == null ? 'n/a -- log a body-fat %' : fixedText(value)}',
  ],
};

/// The goal in words.
String goalSentence(Goal goal, [Target? target]) {
  final activity = activityLabel(goal.activity);
  if (target != null && target.maintained) {
    return 'Target weight reached: to maintain on $activity';
  }
  if (goal.direction == 'maintain') return 'To maintain on $activity';
  final auto = goal.auto && goal.direction == 'lose';
  final amount = target?.kcal != null && auto ? target!.amount : goal.amount;
  final extra = auto ? ' (auto, floor ${goal.floor} kcal)' : '';
  return 'To ${goal.direction} ${pythonGeneral(amount)} ${goal.weightUnit} / '
      '${goal.timeUnit}$extra on $activity';
}

/// How much to eat for the goal.
List<String> targetLines(BodyView view) {
  final numbers = view.numbers;
  if (numbers == null) return _needs;
  final target = numbers.target;
  final (kcal, tdee) = (target.kcal, target.tdee);
  if (kcal == null || tdee == null) {
    final why = view.goal.activity == calibrated
        ? 'not enough data (${calibrationNeed(view.outlook?.accuracy)})'
        : 'no workouts published yet (the PC publishes them on sync)';
    return ['${goalSentence(view.goal)}: $why.'];
  }
  return [
    '${goalSentence(view.goal, target)} eat $kcal kcal a day.',
    if (target.belowFloor) '  That is below the $minTargetKcal kcal floor.',
    '  Maintenance ${fixedText(tdee)} kcal (${target.bmrName} resting burn x '
        'activity); 1 kg of fat = ${pythonGeneral(kcalPerKg)} kcal.',
    if (numbers.atKg != view.weight)
      '  Computed at ${kgText(numbers.atKg)} kg (not saved).',
    ...wrapText(
      'Informational only -- the budget is never changed here.',
      _wrapAt,
      indent: '  ',
    ),
  ];
}

/// The workouts and what they burn.
List<String> activityLines(BodyView view) {
  final stamp = view.activityStamp ?? '';
  if (view.activityStamp == null && view.steps.isEmpty) {
    return ['No workouts published yet (the PC publishes them on sync).'];
  }
  final shown = stamp.length > 16 ? stamp.substring(0, 16) : stamp;
  final exercise = view.exercise;
  final newest = view.steps.entries.lastOrNull;
  final sessions = view.sessions.reversed.take(_sessionsShown);
  return [
    'Workouts published '
        '${shown.isEmpty ? 'not yet' : shown.replaceAll('T', ' ')}',
    if (exercise != null)
      'Last ${exercise.days} full days, net exercise kcal/day: '
          '${_means(exercise.means)}',
    if (exercise != null && newest != null)
      'Steps outside workouts: ${newest.value} on ${newest.key}; above '
          '$stepBaseline/day they add ${fixedText(exercise.stepsKcal)} '
          'kcal/day (included above).',
    for (final session in sessions) _sessionLine(session, view.weight),
    ...wrapText('(M = MET, A = ACSM, P = Per-km) $_methodsNote', _wrapAt),
  ];
}

String _means(Map<String, double> means) => [
  for (final MapEntry(:key, :value) in means.entries)
    '$key ${fixedText(value)}',
].join('  ');

String _initials(Map<String, double> burned) => [
  for (final name in activityFormulas) '${name[0]}${fixedText(burned[name]!)}',
].join(' ');

String _sessionLine(Session session, double? weight) {
  final km = session.km;
  final far = km == null || km == 0 ? '' : ' ${fixedText(km, 1)} km';
  final burned = weight == null ? null : sessionKcal(session, weight).kcal;
  final kcal = burned == null ? '' : '  ${_initials(burned)}';
  return '  ${session.day} ${session.kind.padRight(8)}'
      '${fixedText(session.minutes).padLeft(4)} min$far$kcal';
}

/// The week, day by day.
List<String> planLines(WeekPlan plan) {
  final per = plan.perRemaining;
  final low = plan.belowFloor ? ' -- below the $minTargetKcal floor!' : '';
  return [
    'Week plan for an average of ${plan.targetAvg} kcal/day:',
    for (final day in plan.days)
      '  ${day.weekday} ${day.day}  ${'${day.kcal}'.padLeft(5)}  '
          '${day.source}'
          '${day.source == 'unlogged' ? '  (no log - type it?)' : ''}',
    if (per == null)
      'Every day is known: the week averages ${fixedText(plan.weekAvg)} kcal.'
    else
      'Eat $per kcal on each remaining day$low',
  ];
}
