/// What was eaten today, and how that stands against the budget.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/services/meal_schedule_history.dart';
import 'package:diet_guard/services/slot_waiver.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:diet_guard_pc/src/schedule_store.dart';
import 'package:python_compat/python_compat.dart';

/// From this part of the budget on, the day is near its limit.
const double kBudgetWarnFraction = 0.8;

/// Reads the day that is now.
class Today {
  /// Creates it over the files of [home].
  new(this.home)
    : log = FoodLog(home),
      budget = BudgetStore(home),
      schedule = ScheduleStore(home);

  /// Where the files are.
  final DietHome home;

  /// The food log.
  final FoodLog log;

  /// The budget.
  final BudgetStore budget;

  /// The meal times.
  final ScheduleStore schedule;

  /// The date of today, as the log has it.
  String get key => localDateKey(home.now());

  /// The rows of today that count.
  List<Entry> entries() => log.load()[key] ?? const [];

  /// The last [count] rows of all days, oldest first.
  List<Entry> recent(int count) {
    String time(Entry entry) => switch (entry['time']) {
      null when !entry.containsKey('time') => '',
      final value => pythonStrOf(value),
    };
    final rows = [
      for (final day in log.load().values)
        for (final entry in day) (time(entry), entry),
    ];
    final order = [for (var i = 0; i < rows.length; i++) i]
      ..sort((a, b) {
        final byTime = rows[a].$1.compareTo(rows[b].$1);
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    return [
      for (final i in order.skip(
        order.length > count ? order.length - count : 0,
      ))
        rows[i].$2,
    ];
  }

  double _sum(String field) => pythonRound(
    pythonSum([for (final entry in entries()) asFloat(entry[field])]),
    1,
  );

  /// The calories of today.
  double totalKcal() => _sum('kcal');

  /// The grams of protein, carbohydrate and fat of today.
  ({double proteinG, double carbsG, double fatG}) totalMacros() => (
    proteinG: _sum('protein_g'),
    carbsG: _sum('carbs_g'),
    fatG: _sum('fat_g'),
  );

  /// The slots that need no meal any more: one is logged, or the schedule
  /// changed today after their time.
  Set<int> loggedSlots([MealSchedule? of]) {
    final times = of ?? schedule.current();
    final rows = entries().map(toFoodEntry).toList();
    final waived = editWaiver(
      MealScheduleHistory(schedule.entries()),
      key,
      times,
      rows,
    );
    final minutes = [for (final row in rows) ?row.slotMinute];
    return satisfiedSlots(minutes, times, waived: waived).union(waived);
  }

  /// The calories that are left today.
  double remaining() => pythonRound(budget.daily() - totalKcal(), 1);

  /// How the day stands, in the words of the command line.
  String band() {
    final limit = budget.daily();
    final eaten = totalKcal();
    if (eaten >= limit) return 'OVER BUDGET';
    if (eaten >= limit * kBudgetWarnFraction) return 'approaching limit';
    return 'on track';
  }
}
