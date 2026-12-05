/// Which of a day's slots a same-day schedule edit leaves unowed.
///
/// The rule itself is pure slot arithmetic ([waivedSlots]); this only digs its
/// inputs out of the schedule history and the day's log: when the day's
/// schedule entry was saved, what applied before it, and which meals were
/// already logged by then. Every input is an argument, so it stays clock-free.
///
/// KEEP IN SYNC WITH `diet_guard/_slot_waiver.py`.
library;

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/local_time.dart';
import 'package:diet_guard_app/models/meal_schedule.dart';
import 'package:diet_guard_app/models/slot.dart';
import 'package:diet_guard_app/services/meal_schedule_history.dart';

/// Returns an ISO-8601 [stamp] as a local wall-clock time, or null.
///
/// An offset-carrying stamp (the PC's) is converted to local time; a naive
/// one (this app's `toIso8601String` of a local `DateTime`) already is.
/// Mirrors `_slot_waiver.local_wall_time`.
DateTime? localWallTime(String stamp) => DateTime.tryParse(stamp)?.toLocal();

/// Returns the slots of [schedule] not owed on [day] after a same-day edit.
///
/// Empty unless [history] holds an entry effective from [day] itself, saved on
/// that day, whose schedule is [schedule]. A meal with no readable time is not
/// counted as logged before the edit, which can only keep more slots owed --
/// the fail-closed direction. Mirrors `_slot_waiver.edit_waiver`.
Set<int> editWaiver(
  MealScheduleHistory history,
  String day,
  MealSchedule schedule,
  Iterable<FoodEntry> entries,
) {
  final edit = history.entries
      .where((entry) => entry.effectiveFrom == day)
      .firstOrNull;
  if (edit == null || edit.schedule != schedule) return <int>{};
  final edited = localWallTime(edit.editedAt);
  if (edited == null || localDateKey(edited) != day) return <int>{};
  final earlier = MealScheduleHistory([
    for (final entry in history.entries)
      if (entry.effectiveFrom != day) entry,
  ]);
  final preEdit = <int>[
    for (final entry in entries)
      if (entry.slotMinute case final minute?)
        if (localWallTime(entry.time) case final logged?)
          if (!logged.isAfter(edited)) minute,
  ];
  return waivedSlots(
    minuteOfDay(edited),
    earlier.forDay(day),
    schedule,
    preEdit,
  );
}
