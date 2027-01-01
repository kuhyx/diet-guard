/// The average intake of the last weeks and months.
library;

import 'package:diet_guard/models/period_average.dart';
import 'package:diet_guard/services/average_service.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/today.dart';

/// This week and month and the last ones, named as `this week`. Days are
/// measured against the budget of their own time; [fallback] is for the days
/// before the first known one.
Map<String, PeriodAverage> recentAverages(
  Today today, {
  required int fallback,
}) {
  final schedule = today.budget.schedule(fallback: fallback);
  final now = today.home.now();
  final log = {
    for (final MapEntry(:key, :value) in today.log.load().entries)
      key: value.map(toFoodEntry).toList(),
  };
  return {
    for (final (name, back) in const [('this', 0), ('last', 1)])
      '$name week': weeklyAverage(
        log,
        schedule: schedule,
        weeksAgo: back,
        today: now,
      ),
    for (final (name, back) in const [('this', 0), ('last', 1)])
      '$name month': monthlyAverage(
        log,
        schedule: schedule,
        monthsAgo: back,
        today: now,
      ),
  };
}
