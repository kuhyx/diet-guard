/// When the meals are, and since which day.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/services/meal_schedule_history.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:diet_guard_pc/src/python_math.dart';

/// Reads and writes `.meal_schedule`.
class ScheduleStore {
  /// Creates it over the files of [home].
  const new(this.home);

  /// Where the file is.
  final DietHome home;

  /// The file as it is; null if it cannot be read.
  Map<String, Object?>? readHistory() => readJsonObject(home.mealSchedule);

  /// Each change of the schedule, oldest first.
  List<ScheduleEntry> entries() {
    final raw = readHistory();
    final stored = raw?['e'];
    if (stored is! Map<String, Object?>) return const [];
    return [
      for (final entry in MealScheduleHistory.parse(raw))
        if (stored[entry.effectiveFrom] case {'t': String _})
          entry
        else
          ScheduleEntry(
            effectiveFrom: entry.effectiveFrom,
            schedule: entry.schedule,
            editedAt: kEpochIso,
          ),
    ];
  }

  /// Replaces the file.
  void writeEntries(List<ScheduleEntry> entries) =>
      writeJsonFile(home.mealSchedule, MealScheduleHistory.encode(entries));

  /// The schedule of today.
  MealSchedule current() =>
      MealScheduleHistory(entries()).forDay(localDateKey(home.now()));

  /// Sets the schedule from today on; the days before keep theirs.
  void record(MealSchedule schedule) {
    final now = home.now();
    final day = localDateKey(now);
    final before = entries();
    writeEntries(
      [
        if (!before.any((entry) => entry.effectiveFrom == kScheduleEpochDay))
          const ScheduleEntry(
            effectiveFrom: kScheduleEpochDay,
            schedule: kDefaultSchedule,
            editedAt: kEpochIso,
          ),
        for (final entry in before)
          if (entry.effectiveFrom != day) entry,
        ScheduleEntry(
          effectiveFrom: day,
          schedule: schedule.normalized(),
          editedAt: isoLocalMicros(now, isoLocalSeconds),
        ),
      ]..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom)),
    );
  }
}
