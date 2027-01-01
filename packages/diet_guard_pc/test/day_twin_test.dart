/// The day of now, its totals, its slots and its undo are those of Python.
library;

import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/schedule_store.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _seed = '''
from diet_guard import _budget, _state as s, _state_sync as y
from diet_guard._estimator import Nutrition
_budget.write_budget(1900)
for i, (kcal, slot) in enumerate([(0.1, 480), (0.2, 720), (1600.25, None), (7.05, 735)]):
    y.log_meal_as(f'id{i}', f'meal {i}', Nutrition(kcal, kcal/3, 1/3, 0.7, 100.0, 'manual'), slot)
''';

void _seedDart(TwinHomes twin) {
  BudgetStore(twin.ours).write(1900);
  final log = FoodLog(twin.ours);
  const meals = [(0.1, 480), (0.2, 720), (1600.25, null), (7.05, 735)];
  for (final (i, (kcal, slot)) in meals.indexed) {
    log.logMealAs(
      'id$i',
      'meal $i',
      Nutrition(
        kcal: kcal,
        proteinG: kcal / 3,
        carbsG: 1 / 3,
        fatG: 0.7,
        grams: 100,
        source: 'manual',
      ),
      slot: slot,
    );
  }
}

void main() {
  test('totals, band, slots and undo', () {
    final twin = TwinHomes()..python(_seed);
    _seedDart(twin);
    twin
      ..expectSame('food_log.json')
      ..expectSame('.budget');
    final today = Today(twin.ours);
    Object ours() {
      final macros = today.totalMacros();
      return {
        'kcal': today.totalKcal(),
        'macros': [macros.proteinG, macros.carbsG, macros.fatG],
        'left': today.remaining(),
        'band': today.band(),
        'slots': today.loggedSlots().toList()..sort(),
        'recent': [for (final row in today.recent(2)) row['id']],
      };
    }

    const ask = '''
from diet_guard import _state_today as t
print(json.dumps({'kcal': t.today_total_kcal(), 'macros': t.today_total_macros(),
  'left': t.remaining_budget(), 'band': t.consumption_band(),
  'slots': sorted(t.logged_slots_today()),
  'recent': [e['id'] for e in t.recent_entries(2)]}))
''';
    expect(plain(ours()), twin.python(ask));

    twin.python('''
from diet_guard import _state_sync as y
y.undo_last_today()
y.undo_last_today()
''');
    expect(today.log.undoLastToday()?['id'], 'id3');
    expect(today.log.undoLastToday()?['id'], 'id2');
    twin.expectSame('food_log.json');
    expect(plain(ours()), twin.python(ask));
  });

  test('due slots: none logged, one logged, and a schedule of today', () async {
    for (final hour in [7, 8, 11, 12, 16, 19, 21, 23]) {
      final twin = TwinHomes(now: kTwinNow + (hour - 15) * 3600);
      const ask = '''
from diet_guard import _gate as g
import freedays, sickdays
g.hold_covers = lambda at: False
freedays.is_free_day = lambda day: False
sickdays.stands_down = lambda *a: False
print(json.dumps([g.due_slots(), g.gate_message()]))
''';
      Future<Object?> ours() async {
        final due = await GateCheck(
          twin.ours,
          holdCovers: (_) => false,
          isDayOff: (_) async => false,
        ).dueSlots();
        return plain([due, GateCheck.message(due)]);
      }

      twin.python('print(1)');
      expect(await ours(), twin.python(ask), reason: 'hour $hour, empty');
      twin.python(_seed);
      _seedDart(twin);
      expect(await ours(), twin.python(ask), reason: 'hour $hour, logged');
      twin.python('''
from diet_guard import _meal_schedule_store as s
from diet_guard._meal_schedule import MealSchedule
s.record_schedule_change(MealSchedule(435, 1230, 6))
''');
      ScheduleStore(twin.ours).record(
        const MealSchedule(firstMinute: 435, lastMinute: 1230, count: 6),
      );
      expect(await ours(), twin.python(ask), reason: 'hour $hour, changed');
    }
  });

  test('a hold, a day off and a broken hold', () async {
    final twin = TwinHomes();
    Future<List<int>> due({bool Function(DateTime)? hold, bool off = false}) =>
        GateCheck(
          twin.ours,
          holdCovers: hold ?? (_) => false,
          isDayOff: (_) async => off,
        ).dueSlots();
    expect(await due(), [480, 720]);
    expect(await due(off: true), isEmpty);
    expect(await due(hold: (_) => true), isEmpty);
    expect(await due(hold: (at) => at.hour == 8), [720]);
    expect(await due(hold: (_) => throw StateError('x')), [480, 720]);
    expect(twin.warnings, isNotEmpty);
  });
}
