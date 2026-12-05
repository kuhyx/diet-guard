// Mirrors diet_guard/tests/test_slot_waiver.py: digging a same-day schedule
// edit, the schedule before it and the pre-edit meals out of storage. The
// pure rule itself is pinned by the shared `waived` vectors.

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/meal_schedule.dart';
import 'package:diet_guard_app/services/meal_schedule_history.dart';
import 'package:diet_guard_app/services/slot_waiver.dart';
import 'package:flutter_test/flutter_test.dart';

const _day = '2026-12-05';
const _old = MealSchedule(firstMinute: 630, lastMinute: 1200, count: 5);
const _new = MealSchedule(firstMinute: 480, lastMinute: 1140, count: 5);

FoodEntry _meal(String time, int? slotMinute) => FoodEntry(
  time: time,
  desc: 'meal',
  grams: 100,
  kcal: 400,
  proteinG: 20,
  carbsG: 50,
  fatG: 10,
  source: 'manual',
  slotMinute: slotMinute,
);

final _pancakes = _meal('2026-12-05T10:00:25', 600);

MealScheduleHistory _history({
  String editedAt = '2026-12-05T10:00:36',
  MealSchedule before = _old,
}) => MealScheduleHistory([
  ScheduleEntry(
    effectiveFrom: '2026-11-21',
    schedule: before,
    editedAt: '2026-11-21T19:04:03',
  ),
  ScheduleEntry(effectiveFrom: _day, schedule: _new, editedAt: editedAt),
]);

void main() {
  group('localWallTime', () {
    test('a naive stamp is already local', () {
      expect(
        localWallTime('2026-12-05T10:00:36.123'),
        DateTime(2026, 12, 5, 10, 0, 36, 123),
      );
    });

    test('an offset stamp is converted to local', () {
      final instant = DateTime.utc(2026, 12, 5, 9);
      expect(localWallTime('2026-12-05T10:00:00+01:00'), instant.toLocal());
    });

    test('garbage is null', () {
      expect(localWallTime('yesterday'), isNull);
    });
  });

  group('editWaiver', () {
    test('the reported case: 10:30 -> 08:00 at 10:00 waives 08:00', () {
      expect(editWaiver(_history(), _day, _new, [_pancakes]), {480});
    });

    test('the next day applies the new schedule in full', () {
      expect(editWaiver(_history(), '2026-12-06', _new, [_pancakes]), isEmpty);
    });

    test('another schedule gets no waiver', () {
      expect(editWaiver(_history(), _day, kDefaultSchedule, []), isEmpty);
    });

    test('an unreadable edit stamp waives nothing', () {
      expect(
        editWaiver(_history(editedAt: 'garbage'), _day, _new, []),
        isEmpty,
      );
    });

    test('an edit stamped on another day waives nothing', () {
      final history = _history(editedAt: '2026-12-04T23:00:00');
      expect(editWaiver(history, _day, _new, []), isEmpty);
    });

    test('the old debt counts only meals logged before the edit', () {
      final history = _history(
        editedAt: '2026-12-05T10:20:00',
        before: const MealSchedule(
          firstMinute: 600,
          lastMinute: 1200,
          count: 5,
        ),
      );
      final late = _meal('2026-12-05T10:30:00', 600);
      final noTime = _meal('', 600);
      final noSlot = _meal('2026-12-05T10:00:00', null);
      expect(editWaiver(history, _day, _new, [late, noTime, noSlot]), isEmpty);
      final onTime = _meal('2026-12-05T10:05:00', 600);
      expect(editWaiver(history, _day, _new, [onTime]), {480});
    });
  });
}
