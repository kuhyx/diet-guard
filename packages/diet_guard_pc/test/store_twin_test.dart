/// The same steps in Python and in Dart leave the same bytes on disk, and each
/// side reads what the other wrote.
library;

import 'dart:io';

import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/schedule_store.dart';
import 'package:test/test.dart';

import 'python_twin.dart';

const _now = 1798812345.25;

void main() {
  late Directory root;
  late DietHome ours;
  late String theirs;
  setUp(() {
    root = Directory.systemTemp.createTempSync('diet_twin');
    theirs = '${root.path}/python';
    ours = DietHome(
      '${root.path}/dart',
      clock: () => DateTime.fromMicrosecondsSinceEpoch((_now * 1e6).round()),
      warn: (_) {},
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  String data(String home, String name) =>
      File('$home/.local/share/diet_guard/$name').readAsStringSync();

  void expectSame(String name) =>
      expect(data(ours.home, name), data(theirs, name), reason: name);

  test('a budget, its history and its change', () {
    runPython(theirs, '''
from diet_guard import _budget as b
b.write_budget(2200, weight_kg=81.25)
b.write_raw_history({'v': 1, 'e': {}})
b.write_raw_record({'v': 2, 'b': 2200, 't': '2026-12-01T08:00:00+01:00'})
b.write_budget(1950, weight_kg=80.35)
''', now: _now);
    final store = BudgetStore(ours)
      ..write(2200, weightKg: 81.25)
      ..writeEntries(const [])
      ..writeRecord({'v': 2, 'b': 2200, 't': '2026-12-01T08:00:00+01:00'})
      ..write(1950, weightKg: 80.35);
    expectSame('.budget');
    expectSame('.budget_history');

    final read = BudgetStore(DietHome(theirs, clock: ours.clock));
    expect(read.daily(), 1950);
    expect(read.entries(), store.entries());
    expect(read.proteinTarget(), store.proteinTarget());
  });

  test('a meal schedule', () {
    runPython(theirs, '''
from diet_guard import _meal_schedule_store as s
from diet_guard._meal_schedule import MealSchedule
s.record_schedule_change(MealSchedule(435, 1230, 5))
''', now: _now);
    ScheduleStore(
      ours,
    ).record(const MealSchedule(firstMinute: 435, lastMinute: 1230, count: 5));
    expectSame('.meal_schedule');
    final read = ScheduleStore(DietHome(theirs, clock: ours.clock));
    expect(read.current(), ScheduleStore(ours).current());
  });

  test('a signed meal: same bytes, and each side accepts the other', () {
    const fields = Nutrition(
      kcal: 412.5,
      proteinG: 20,
      carbsG: 0.1,
      fatG: 1e-7,
      grams: 350,
      source: 'ręcznie ß',
    );
    final entry = FoodLog(ours).store('fixed-id', ours.now(), {
      'desc': 'Żurek "z jajkiem" 🥚',
      'grams': fields.grams,
      'kcal': fields.kcal,
      'protein_g': fields.proteinG,
      'carbs_g': fields.carbsG,
      'fat_g': fields.fatG,
      'source': fields.source,
      'slot': 7,
      'slot_min': 435,
    });
    final twin = runPython(theirs, '''
from diet_guard import _state as s
from diet_guard._slot_wire import slot_fields
e = s._store_entry('fixed-id', s.now_local(), {'desc': 'Żurek "z jajkiem" 🥚',
    'grams': 350.0, 'kcal': 412.5, 'protein_g': 20.0, 'carbs_g': 0.1,
    'fat_g': 1e-7, 'source': 'ręcznie ß', **slot_fields(435)})
print(json.dumps(e))
''', now: _now);
    expect(entry, twin);
    expect(entry['hmac'], isA<String>(), reason: 'this PC has the key');
    expectSame('food_log.json');
    expect(FoodLog(DietHome(theirs, clock: ours.clock)).load(), hasLength(1));
    expect(
      runPython(ours.home, '''
from diet_guard import _state as s
print(json.dumps(s.load_log()))
''', now: _now),
      FoodLog(ours).load(),
    );
  });

  test('a forged row and a deleted row do not count', () {
    final log = FoodLog(ours);
    final entry = log.store('a', ours.now(), {'kcal': 100.0});
    final day = log.readRaw().keys.single;
    final forged = {...entry, 'kcal': 1.0};
    log.writeRaw({
      day: [
        forged,
        {...entry, 'deleted': true},
        entry,
      ],
    });
    final counted = runPython(ours.home, '''
from diet_guard import _state as s
print(json.dumps(s.load_log()))
''', now: _now);
    expect(log.load(), counted);
    expect(log.load()[day], [entry]);
  });
}
