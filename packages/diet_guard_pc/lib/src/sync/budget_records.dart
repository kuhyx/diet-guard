/// The budget, its history and the meal times as one record.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/services/budget_schedule.dart';
import 'package:diet_guard/services/meal_schedule_history.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';

const String _id = 'budget';
const String _value = 'value';
const String _weight = 'weight';
const String _budgetDay = 'hist:';
const String _mealsDay = 'sched:';

/// What the budget record holds, as the files hold it.
typedef BudgetDoc = ({
  Map<String, Object?> record,
  List<BudgetEntry> budgets,
  List<ScheduleEntry> meals,
});

/// The budget of the device [node]; empty without a [record].
Log budgetToRecords(
  Map<String, Object?>? record,
  List<BudgetEntry> budgets,
  List<ScheduleEntry> meals,
  String node,
) {
  if (record == null) return {};
  final clock = clockAt(node, record['t'] ?? '');
  return {
    _id: Record(
      id: _id,
      fields: {
        _value: (
          {...record}
            ..remove('t')
            ..remove('w'),
          clock,
        ),
        if (record['w'] case final num kg) _weight: (kg.toDouble(), clock),
        for (final entry in budgets)
          '$_budgetDay${entry.effectiveFrom}': (
            entry.kcal,
            clockAt(node, entry.editedAt),
          ),
        for (final entry in meals)
          '$_mealsDay${entry.effectiveFrom}': (
            scheduleToWire(entry.schedule),
            clockAt(node, entry.editedAt),
          ),
      },
    ),
  };
}

/// The budget in [log], or null when there is none.
BudgetDoc? recordsToBudget(Log log) {
  final fields = log[_id]?.fields;
  if (fields == null) return null;
  final main = fields[_value];
  Iterable<(String, Object?, String)> dated(String prefix) => [
    for (final MapEntry(:key, value: (value, clock)) in fields.entries)
      if (key.startsWith(prefix))
        (key.substring(prefix.length), value, stampOf(clock)),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return (
    record: {
      if (main?.$1 case final Map<String, Object?> value) ...value,
      if (main != null) 't': stampOf(main.$2),
      if (fields[_weight]?.$1 case final num kg) 'w': kg.toDouble(),
    },
    budgets: [
      for (final (day, value, edited) in dated(_budgetDay))
        if (value is int)
          BudgetEntry(effectiveFrom: day, kcal: value, editedAt: edited),
    ],
    meals: [
      for (final (day, value, edited) in dated(_mealsDay))
        if (scheduleFromWire(value) case final schedule?)
          ScheduleEntry(
            effectiveFrom: day,
            schedule: schedule,
            editedAt: edited,
          ),
    ],
  );
}
