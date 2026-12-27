/// Which slot a meal eaten a little *before* the next checkpoint belongs to.
///
/// Mirrors `diet_guard/_slot_early.py`, which holds the reasoning; the `early`
/// section of `tests/fixtures/meal_schedule_vectors/` gates the two.
library;

import 'package:diet_guard_app/models/meal_schedule.dart';
import 'package:diet_guard_app/models/slot.dart';

/// How long before a checkpoint a meal may already count for it.
const int kEarlyMinutes = 60;

/// Returns the slot a meal logged at [now] should be attributed to.
///
/// The next slot takes over from [slotForLog]'s only when that one is in
/// [logged], at most [kEarlyMinutes] are left, and the next slot is strictly
/// the nearer of the two.
int slotForMeal(DateTime now, Set<int> logged, MealSchedule schedule) {
  final base = slotForLog(now, schedule);
  final later = daySlots(schedule).where((slot) => slot > base);
  if (!logged.contains(base) || later.isEmpty) return base;
  final minute = minuteOfDay(now);
  final left = later.first - minute;
  return left <= kEarlyMinutes && left < minute - base ? later.first : base;
}

/// How long before a checkpoint the phone may offer the camera.
///
/// The background tick is 15 min apart at best, so two ticks fit in here and
/// a late one still lands before the meal.
const int kUpcomingMinutes = 30;

/// Returns the slot to remind about *before* it is due, or null.
///
/// Only when nothing is overdue and a meal logged at [now] would fill that
/// slot: a reminder that a meal does not answer would be a false alarm.
/// Phone only, so `_slot_early.py` has no twin of it.
int? upcomingSlot(DateTime now, Set<int> logged, MealSchedule schedule) {
  if (missingSlots(now, logged, schedule).isNotEmpty) return null;
  final slot = slotForMeal(now, logged, schedule);
  final left = slot - minuteOfDay(now);
  final near = left > 0 && left <= kUpcomingMinutes;
  return near && !logged.contains(slot) ? slot : null;
}
