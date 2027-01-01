/// Keeps the weight in the budget file in step with the weight log.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:python_compat/python_compat.dart';

const double _sameKg = 0.05;

/// Writes [kg] into the budget file; false when there is no budget.
bool updateWeight(DietHome home, double kg) {
  final store = BudgetStore(home);
  final record = store.readRecord();
  if (record == null) return false;
  store.writeRecord({
    ...record,
    'w': pythonRound(kg, 1),
    't': isoLocalSeconds(home.now()),
  });
  return true;
}

/// Takes the last weigh-in if it is newer than the last edit of the budget.
void refreshWeightFromLog(DietHome home, void Function(String) emit) {
  final newest = BodyStore(home).newestWeight();
  final record = BudgetStore(home).readRecord();
  if (newest == null || record == null) return;
  final (day, kg) = newest;
  final edited = record.containsKey('t') ? pythonStrOf(record['t']) : '';
  final editDay = edited.length > 10 ? edited.substring(0, 10) : edited;
  if (day.compareTo(editDay) <= 0) return;
  if (record['w'] case final num held when (held - kg).abs() < _sameKg) return;
  updateWeight(home, kg);
  emit('weight: ${pythonStrOf(kg)} kg from the weight log ($day).');
}
