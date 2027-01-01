import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard_pc/src/gate/calendar_model.dart';
import 'package:diet_guard_pc/src/gate/day_texts.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

Map<String, Object?> _row(String time, String desc, num kcal, String source) =>
    {
      'id': '$time-$desc',
      'time': time,
      'desc': desc,
      'grams': 100.0,
      'kcal': kcal,
      'protein_g': 12.5,
      'carbs_g': 30.0,
      'fat_g': 4.0,
      'source': source,
    };

void _seed(TwinHomes twins) => twins
  ..seed('.budget', {
    'v': 2,
    'b': 2000,
    't': '2026-12-01T08:00:00+01:00',
    'w': 80.5,
  })
  ..seed('food_log.json', {
    '2026-12-30': [_row('2026-12-30T12:00:00+01:00', 'soup', 1900.0, 'manual')],
    '2026-12-31': [_row('2026-12-31T12:00:00+01:00', 'pie', 2300.0, 'manual')],
    '2027-01-01': [
      _row(
        '2027-01-01T08:10:00+01:00',
        'oats with a very long name',
        350.5,
        'food bank',
      ),
      _row('2027-01-01T11:10:00+01:00', 'something', 0.0, 'rough'),
    ],
  });

void main() {
  test('the day is told in the same words', () {
    final twins = TwinHomes();
    _seed(twins);
    final today = Today(twins.ours);
    final theirs = twins.python('''
from diet_guard._gatelock_dashtext import dashboard_text
from diet_guard._gatelock_mealflow import _GateMealFlow
print(json.dumps([dashboard_text(), _GateMealFlow._cal_headline_text(None)]))
''');
    expect([dashboardText(today), headlineText(today)], theirs);
  });

  test('the history tab shows the same month, streaks and averages', () {
    final twins = TwinHomes();
    _seed(twins);
    final model = CalendarModel(Today(twins.ours))..turn(-1);
    final theirs =
        twins.python('''
from diet_guard import _calendar_view as v
from diet_guard._budget import current_schedule
from diet_guard._daystatus import status_map
from diet_guard._state import load_log
log, schedule = load_log(), current_schedule(default=2000)
s = status_map(log, schedule=schedule)
cells = [[c.day, c.status.value if c.status else None]
         for w in v.build_month_cells(2026, 12, s) for c in w]
print(json.dumps([v.streaks_text(s), v.ytd_text(s),
                  v.averages_text(log, schedule=schedule), cells]))
''')!
            as List<Object?>;
    expect([model.streaks, model.yearToDate, model.averages], theirs.take(3));
    final cells = theirs[3]! as List<Object?>;
    expect(
      [for (final c in model.cells.take(cells.length)) c.day],
      [for (final c in cells) (c! as List<Object?>)[0]],
    );
    expect(
      [
        for (final c in model.cells.take(cells.length))
          c.status?.name.toLowerCase(),
      ],
      [
        for (final c in cells)
          ((c! as List<Object?>)[1] as String?)?.replaceAll('_', ''),
      ],
    );
    expect(model.monthLabel, '12 · 2026');
  });

  test('times step and bad schedules are told in the same way', () {
    final twins = TwinHomes();
    const texts = ['07:07', '7', '00:00', '23:59', '23:45', 'x', '24:00'];
    const plans = [(480, 1200, 4), (480, 490, 2), (480, 1200, 9), (0, 30, 5)];
    final theirs = twins.python('''
from diet_guard._gatelock_calendar_schedule import step_time
from diet_guard._gatelock_scheduleedit import schedule_problem, schedule_summary
from diet_guard._meal_schedule import MealSchedule
texts = ${texts.map((t) => '"$t"').toList()}
plans = [MealSchedule(*p) for p in ${plans.map((p) => '[${p.$1},${p.$2},${p.$3}]').toList()}]
print(json.dumps([[step_time(t, 1) for t in texts],
                  [step_time(t, -1) for t in texts],
                  [schedule_problem(p) for p in plans],
                  schedule_summary(plans[0])]))
''');
    final ours = [
      for (final (first, last, count) in plans)
        MealSchedule(firstMinute: first, lastMinute: last, count: count),
    ];
    expect([
      [for (final t in texts) stepTime(t, isUp: true)],
      [for (final t in texts) stepTime(t, isUp: false)],
      [for (final plan in ours) scheduleProblem(plan)],
      scheduleSummary(ours.first),
    ], theirs);
  });
}
