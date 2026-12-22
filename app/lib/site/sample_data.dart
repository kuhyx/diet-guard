/// Invented sample days for the public browser build, relative to today.
///
/// Written once, into an empty log, so the first screen is the normal app with
/// some history behind it. None of it comes from a real record.
library;

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/local_time.dart';
import 'package:diet_guard_app/models/slot.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/meal_schedule_service.dart';

/// name, grams, kcal, protein, carbs, fat.
typedef _Meal = (String, double, double, double, double, double);

const List<List<_Meal>> _menu = [
  [
    ('Oatmeal with banana', 350, 420, 14, 72, 9),
    ('Scrambled eggs on toast', 250, 450, 24, 30, 26),
    ('Greek yogurt with berries', 250, 260, 20, 28, 7),
  ],
  [
    ('Chicken, rice and vegetables', 450, 620, 45, 70, 16),
    ('Lentil soup with bread', 500, 540, 26, 82, 11),
    ('Pasta with tomato sauce', 400, 600, 20, 104, 11),
  ],
  [
    ('Apple and peanut butter', 180, 280, 7, 30, 16),
    ('Cottage cheese sandwich', 200, 340, 24, 36, 10),
    ('Handful of almonds', 40, 240, 9, 9, 21),
  ],
  [
    ('Salmon with potatoes', 420, 640, 39, 48, 31),
    ('Vegetable stir fry with tofu', 450, 480, 25, 45, 23),
    ('Turkey salad', 380, 410, 36, 18, 21),
  ],
];

/// How many days before today get sample meals.
const int sampleDays = 10;

/// Fills an empty log with [sampleDays] past days, plus a meal for each slot
/// of today that has already elapsed at [now] (all but the last one in the
/// evening). A log that holds anything, even
/// only undone entries, is left alone.
Future<void> seedSampleData({DateTime? now}) async {
  if ((await LogStorageService.instance.readLog()).isNotEmpty) return;
  final at = now ?? DateTime.now();
  final schedule = MealScheduleService.current;
  final slots = daySlots(schedule);
  final log = <String, List<FoodEntry>>{};
  for (var back = sampleDays; back >= 0; back--) {
    final day = DateTime(at.year, at.month, at.day - back);
    // After the eating window the last slot stays open for the visitor.
    final evening = minuteOfDay(at) >= schedule.enforcementEndMinute;
    final done = back > 0
        ? slots
        : evening
        ? slots.sublist(0, slots.length - 1)
        : elapsedSlots(at, schedule);
    for (final slot in done) {
      final index = slots.indexOf(slot);
      final options = _menu[index % _menu.length];
      final (desc, grams, kcal, protein, carbs, fat) =
          options[(back + index) % options.length];
      final time = DateTime(day.year, day.month, day.day, 0, slot);
      log
          .putIfAbsent(localDateKey(day), () => [])
          .add(
            FoodEntry(
              id: 'sample-$back-$slot',
              time: isoLocalSeconds(time),
              desc: desc,
              grams: grams,
              kcal: kcal,
              proteinG: protein,
              carbsG: carbs,
              fatG: fat,
              source: 'manual',
              slotMinute: slot,
            ),
          );
    }
    if (back.isOdd || back == 0) {
      await BodyService.instance.setWeight(
        localDateKey(day),
        70 + back * 0.12,
        now: day,
      );
    }
  }
  await LogStorageService.instance.writeLog(log);
  await FoodBankService.instance.rebuildAndPersist(log);
}
