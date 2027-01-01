/// The lines of the lock window that say what the day holds so far.
///
/// The Python twin is `_gatelock_dashtext.py`, with the headline of
/// `_gatelock_mealflow.py`; the texts must be the same.
library;

import 'package:diet_guard/models/food_entry.dart';
import 'package:diet_guard/services/rough.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:python_compat/python_compat.dart';

const int _rows = 5;
const int _descWidth = 22;

/// [value] as short as it can be said: `435`, `1.5`.
String short(num value) => pythonGeneral(value.toDouble());

/// The budget of [today], or null when none can be read.
int? budgetOf(Today today) {
  try {
    return today.budget.daily();
  } on BudgetError {
    return null;
  }
}

/// What was eaten and what is left.
String headlineText(Today today) {
  final eaten = today.totalKcal();
  final budget = budgetOf(today);
  if (budget == null) return '${short(eaten)} kcal';
  final left = pythonRound(budget - eaten, 1);
  return '${short(eaten)} / ${short(budget)} kcal   '
      '${Sign.budget} ${short(left)}';
}

/// What is left now, and after a meal of [kcal].
String projectionText(Today today, double kcal) {
  final eaten = today.totalKcal();
  final budget = budgetOf(today);
  if (budget == null) {
    return '${short(eaten)} kcal${kcal == 0 ? '' : '  + ${short(kcal)}'}';
  }
  final left = pythonRound(budget - eaten, 1);
  final now =
      '${short(eaten)} / ${short(budget)} kcal  ${Sign.budget} ${short(left)}';
  if (kcal == 0) return now;
  final after = pythonRound(budget - eaten - kcal, 1);
  return '$now   →   ${Sign.budget} ${short(after)}';
}

/// The last meals of the day and its macros.
String dashboardText(Today today) {
  final entries = today.entries();
  final macros = today.totalMacros();
  final protein = '${Sign.protein} ${short(macros.proteinG)}';
  final carbs = '${Sign.carbs} ${short(macros.carbsG)}';
  final fat = '${Sign.fat} ${short(macros.fatG)}';
  final target = today.budget.proteinTarget();
  final lines = [
    '─' * 40,
    if (entries.isEmpty)
      '  ${Sign.empty}'
    else
      for (final entry in entries.skip(
        entries.length > _rows ? entries.length - _rows : 0,
      ))
        _row(entry),
    '  $protein  $carbs  $fat  g',
  ];
  if (target != null) {
    final left = short(pythonRound(target - macros.proteinG, 1));
    lines.add('  $protein / ${short(target)} g  ${Sign.budget} $left g');
  }
  return lines.join('\n');
}

String _row(Entry entry) {
  String text(String key, String none) =>
      entry.containsKey(key) ? pythonStrOf(entry[key]) : none;
  final time = text('time', '');
  final clock = String.fromCharCodes(time.runes.skip(11).take(5));
  final desc = text('desc', '?').runes.take(_descWidth).toList();
  final name = String.fromCharCodes(desc) + ' ' * (_descWidth - desc.length);
  return '  ${clock.padLeft(5)}  $name  ${_amount(toFoodEntry(entry))}';
}

String _amount(FoodEntry entry) => switch (entryKind(entry)) {
  .food || .nothing => '${pythonFixed(entry.kcal, 0).padLeft(5)} kcal',
  _ => sourceSign(entry.source).padLeft(5),
};
