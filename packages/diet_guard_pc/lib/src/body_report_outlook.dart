/// The trend, prediction and accuracy lines of the body report.
// Each part is a list of whole lines; the long ones are split only here.
// ignore_for_file: no_adjacent_strings_in_list
library;

import 'package:diet_guard/services/body_accuracy.dart';
import 'package:diet_guard/services/body_calc.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/body_trend.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/text_wrap.dart';
import 'package:python_compat/python_compat.dart';

const int _nameWidth = 18;
const int _wrapAt = 88;
const String _modelNote =
    'Model: Hall 2011 energy balance (each kg lost lowers the burn by about '
    '24 kcal/day, so loss slows); the rate is fitted on the range above.';

/// [value] rounded half up, with [digits] places.
String fixedText(double value, [int digits = 0]) =>
    pythonFixed(halfUp(value, digits), digits);

/// A weight with one place at most.
String kgText(double value) => pythonGeneral(halfUp(value, 1));

/// [value] with its sign; zero has none.
String signedText(double value, [int digits = 1]) {
  final text = fixedText(value, digits);
  final rounded = halfUp(value, digits);
  if (rounded == 0) return pythonFixed(0, digits);
  return rounded > 0 ? '+$text' : text;
}

/// What the line is fitted on, in words.
String rangeLabel(int? days) =>
    days == null ? 'all weigh-ins' : 'the last $days days';

/// What the calibration still needs.
String calibrationNeed(Accuracy? accuracy) =>
    'needs $minCalibrationDays food-logged days with a weigh-in in the last '
    '$accuracyWindowDays; have ${accuracy?.weighedDays ?? 0}';

String _targetLine(Outlook outlook) {
  final target = outlook.targetKg;
  if (target == null) {
    return 'Target weight: not set (set the profile for the ideal default).';
  }
  final note = outlook.targetIsDefault
      ? '(default: ideal-weight average, rounded up)'
      : '(set)';
  return 'Target weight: ${kgText(target)} kg $note';
}

String _rateLine(Outlook outlook, Projection line) {
  String week(double rate) => signedText(-rate * 7, 2);
  return 'Trend change over ${rangeLabel(outlook.rangeDays)} '
      '(${outlook.fitPoints} weigh-ins): ${week(line.rate)} kg/week '
      '(95%: ${week(line.rateFast)} to ${week(line.rateSlow)})';
}

String _dateOrFar(Projection line, double? days) {
  if (days == null) return 'not on track';
  return days > horizonDays ? '> 2 y' : line.dayAfter(days);
}

List<String> _prediction(Outlook outlook, Projection line, double target) {
  final aim = kgText(target);
  if (line.reached) {
    return ['Target reached: the trend is at or under $aim kg.'];
  }
  final days = line.days;
  final level = outlook.equilibriumKg;
  final why = line.rate <= 0 || level == null
      ? 'the trend is flat or rising'
      : 'at this rate the trend levels off at ${kgText(level)} kg';
  return [
    if (outlook.reached)
      'Target reached earlier: maintaining until the trend tops '
          '${kgText(target + reachedHysteresisKg)} kg.',
    if (days == null)
      'Not on track for $aim kg: '
          '$why.'
    else if (outlook.beyondHorizon)
      'Predicted: $aim kg more than 2 years away (> 2 y).'
    else
      'Predicted: $aim kg on ${line.dayAfter(days)} (95% range '
          '${_dateOrFar(line, line.daysFast)} to '
          '${_dateOrFar(line, line.daysSlow)}).',
  ];
}

/// The trend and when the target comes.
List<String> outlookLines(BodyView view) {
  final outlook = view.outlook;
  if (outlook == null) return ['Trend: no weight logged yet.'];
  final MapEntry(key: day, value: weight) = view.weights.entries.last;
  final lines = [
    _targetLine(outlook),
    'Trend weight: ${fixedText(outlook.trendKg ?? 0, 1)} kg (smoothed; last '
        'weigh-in ${pythonFixed(weight, 1)} kg on $day)',
  ];
  final (line, target) = (outlook.projection, outlook.targetKg);
  if (target == null) return lines;
  if (line == null) {
    return [
      ...lines,
      'Prediction: needs 3 weigh-ins in ${rangeLabel(outlook.rangeDays)} '
          '(have ${outlook.fitPoints}).',
    ];
  }
  return [
    ...lines,
    _rateLine(outlook, line),
    ..._prediction(outlook, line, target),
    ...wrapText(_modelNote, _wrapAt, indent: '  '),
  ];
}

/// How well each formula fits what the log shows.
List<String> accuracyLines(BodyView view) {
  final (accuracy, numbers) = (view.outlook?.accuracy, view.numbers);
  if (accuracy == null || numbers == null) {
    return [
      'Accuracy (last $accuracyWindowDays days): no food-logged days with a '
          'weight trend yet.',
    ];
  }
  final measured = numbers.calibratedKcal;
  return [
    'Accuracy, last $accuracyWindowDays days: ${accuracy.days} food-logged '
        'days (${accuracy.weighedDays} with a weigh-in).',
    '  Actual trend change ${signedText(accuracy.actualKg)} kg; implied '
        'maintenance ${fixedText(accuracy.impliedTdee)} kcal/day.',
    '  ${'Formula'.padRight(_nameWidth)}${'kcal/day'.padLeft(9)}  predicted',
    for (final check in accuracy.checks)
      '  ${activityLabel(check.choice).padRight(_nameWidth)}'
          '${fixedText(check.tdee).padLeft(9)}  '
          '${signedText(check.predictedKg).padLeft(6)} kg'
          '${check.choice == accuracy.closest ? '  <- closest' : ''}',
    if (measured == null)
      'Calibrated: not enough data (${calibrationNeed(accuracy)}).'
    else
      'Calibrated maintenance: ${fixedText(measured)} kcal/day at '
          '${kgText(numbers.atKg)} kg (--activity calibrated to use it).',
  ];
}
