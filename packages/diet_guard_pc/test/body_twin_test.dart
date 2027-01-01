/// The body part against its Python twin: the same file after the same edits,
/// and the same report for the same file.
library;

import 'dart:io';
import 'dart:math';

import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/week_plan.dart';
import 'package:diet_guard_pc/src/body_report.dart';
import 'package:diet_guard_pc/src/body_report_outlook.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/phone_weight.dart';
import 'package:diet_guard_pc/src/text_wrap.dart';
import 'package:diet_guard_pc/src/workout_log.dart';
import 'package:diet_guard_pc/src/workout_sources.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _report = '''
from diet_guard import _body_report as r, _body_report_outlook as o
from diet_guard import _body_view as v, _week_plan as w, _body_energy as e
from diet_guard._body_outlook import kcal_by_day
from datetime import timedelta
t = _d.datetime.fromtimestamp(_now).date()
def lines(goal=None, **kw):
    b = v.build_view(t, goal, **kw)
    return [r.target_lines(b), o.outlook_lines(b), o.accuracy_lines(b),
        r.bmi_lines(b), r.ideal_lines(b), r.bmr_lines(b), r.activity_lines(b),
        r.profile_lines(b, t), r.bodyfat_lines(b)]
def plan(target, typed):
    return r.plan_lines(w.plan_week(t, target, kcal_by_day(), typed))
''';

List<List<String>> _lines(
  TwinHomes homes, {
  Goal? goal,
  double? atKg,
  int? days = kDefaultRangeDays,
}) {
  final today = Day.of(homes.ours.now()).start;
  final view = BodyView.of(
    homes.ours,
    today: today,
    goal: goal,
    atKg: atKg,
    days: days,
  );
  return [
    targetLines(view),
    outlookLines(view),
    accuracyLines(view),
    bmiLines(view),
    idealLines(view),
    bmrLines(view),
    activityLines(view),
    profileLines(view, today),
    bodyFatLines(view),
  ];
}

Map<String, Object?> _stamped(Object? value) => {
  'v': value,
  't': '2026-09-27T20:31:09+02:00',
};

/// A body of [days] days with gaps, seeded by [seed].
void _seedBody(TwinHomes homes, int seed, {int days = 120, double slope = 0}) {
  final random = Random(seed);
  final today = Day.of(homes.ours.now());
  final weights = <String, Object?>{};
  final food = <String, Object?>{};
  final steps = <String, Object?>{};
  final sessions = <Object?>[];
  double tenth(double value) => (value * 10).roundToDouble() / 10;
  for (var back = days; back >= 0; back--) {
    final day = '${today - back}';
    if (random.nextDouble() < 0.7) {
      weights[day] = {
        'kg': tenth(80 - slope * (days - back) + random.nextDouble() * 2),
        'src': 'manual',
        't': '${day}T08:00:00+01:00',
      };
    }
    if (random.nextDouble() < 0.9) {
      food[day] = [
        for (var i = 0; i < 3; i++)
          {'id': '$day$i', 'kcal': tenth(500 + random.nextDouble() * 500)},
      ];
    }
    steps[day] = {'n': random.nextInt(15000), 't': '${day}T20:00:00+01:00'};
    if (random.nextDouble() < 0.3) {
      final kind = ['run', 'walk', 'strength', 'cycle', 'x'][random.nextInt(5)];
      sessions.add({
        'day': day,
        'kind': kind,
        'min': 20 + random.nextDouble() * 60,
        'km': kind == 'run' || kind == 'walk' ? random.nextDouble() * 9 : null,
        'label': kind,
        'src': 'manual',
        'start': null,
        'end': null,
      });
    }
  }
  final gone = {'kg': null, 'src': 'manual', 't': '2026-12-30'};
  homes
    ..seed('body.json', {
      'v': 1,
      'profile': {
        'birth': _stamped('2000-05-22'),
        'height_cm': _stamped(149 + seed * 7.5),
        'sex': _stamped(seed.isEven ? 'm' : 'f'),
        'tbl_act': _stamped(['measured']),
      },
      'weights': {...weights, '2026-12-30': gone},
      'bodyfat': seed % 3 == 0
          ? {
              '2026-12-01': {'pct': 21.5, 't': '2026-12-01T08:00:00+01:00'},
            }
          : <String, Object?>{},
      'activity': {'sessions': sessions, 't': '2026-12-31T13:00:00+01:00'},
      'steps': steps,
    })
    ..seed('food_log.json', food);
}

String _tcx(String id, String sport, List<(double, double)> laps) {
  String lap((double, double) it) =>
      '<Lap><TotalTimeSeconds>${it.$1}</TotalTimeSeconds>'
      '<DistanceMeters>${it.$2}</DistanceMeters></Lap>';
  return '<?xml version="1.0"?><TrainingCenterDatabase '
      'xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">'
      '<Activities><Activity Sport="$sport"><Id>$id</Id>${laps.map(lap).join()}'
      '</Activity></Activities></TrainingCenterDatabase>';
}

void main() {
  test('the same edits write the same file', () {
    final homes = TwinHomes()
      ..seed('.budget', {'v': 2, 'b': 2000, 't': '2026-12-01T08:00:00+01:00'})
      ..python('''
from diet_guard import _body_store as s, _body_fat_store as f
from diet_guard import _body_prefs as p, _phone_weight as w
from diet_guard._body_energy import Goal
s.set_profile(birth='2000-05-22', height_cm=169.0, sex='m')
s.set_weight('2026-12-31', 78.456)
s.set_weight('2026-12-30', 78.0, 'phone')
s.set_weight('2026-12-29', None)
f.set_body_fat('2026-12-31', 20.25)
p.set_goal(Goal('lose', 0.3, 'kg', 'week', 'light', True, 1900))
p.set_target_kg(None)
C = s.WeightCandidate
s.apply_weight_candidates([C('2026-12-31', 1.5, 'phone', '2026-12-31T00:00:00'),
    C('2026-12-28', 79.0, 'phone', '2026-12-28T00:00:00+00:00'),
    C('2026-12-30', 77.0, 'phone', '2099-12-28T00:00:00+00:00')])
w.refresh_weight_from_log(lambda _: None)
''');
    final store = BodyStore(homes.ours)
      ..setProfile({'birth': '2000-05-22', 'height_cm': 169.0, 'sex': 'm'})
      ..setWeight('2026-12-31', 78.456)
      ..setWeight('2026-12-30', 78, src: 'phone')
      ..setWeight('2026-12-29', null)
      ..setBodyFat('2026-12-31', 20.25)
      ..setGoal(
        const Goal('lose', 0.3, 'kg', 'week', 'light', auto: true, floor: 1900),
      )
      ..setTargetKg(null);
    final applied = store.applyWeightCandidates([
      (day: '2026-12-31', kg: 1.5, src: 'phone', t: '2026-12-31T00:00:00'),
      (day: '2026-12-28', kg: 79, src: 'phone', t: '2026-12-28T00:00:00+00:00'),
      (day: '2026-12-30', kg: 77, src: 'phone', t: '2099-12-28T00:00:00+00:00'),
    ]);
    expect(applied, 2);
    final said = <String>[];
    refreshWeightFromLog(homes.ours, said.add);
    expect(said, ['weight: 78.46 kg from the weight log (2026-12-31).']);
    homes
      ..expectSame('body.json')
      ..expectSame('.budget');
  });

  test('stamps count the same milliseconds', () {
    final homes = TwinHomes();
    const stamps = [
      '2026-12-31T00:00:00',
      '2026-12-31T00:00:00Z',
      '2026-12-31T10:00:00.123456+01:00',
      '2026-07-31',
      '2026-07-31T10:00:00-0330',
      'nonsense',
      '',
      '1969-07-31T10:00:00.5Z',
    ];
    final theirs = homes.python(
      'from diet_guard._body_store import stamp_ms\n'
      'print(json.dumps([stamp_ms(s) for s in ${pythonStrOf(stamps)}]))',
    );
    expect(stamps.map(stampMs).toList(), theirs);
  });

  for (var seed = 0; seed < 6; seed++) {
    test('the report of body $seed is the same', () {
      final homes = TwinHomes();
      _seedBody(
        homes,
        seed,
        days: [120, 60, 30, 400, 5, 90][seed],
        slope: <double>[0.05, -0.02, 0.2, 0.01, 0, 0.1][seed],
      );
      final choice = activityChoices[(seed * 2 + 1) % activityChoices.length];
      final theirs = homes.python('''
$_report
print(json.dumps([lines(), lines(days=None, at_kg=70.0),
  lines(e.Goal('lose', 1.0, 'lb', 'month', 'calibrated', True, 1500)),
  lines(e.Goal('gain', 0.25, 'st', 'year', '$choice'), days=20),
  lines(e.Goal('maintain', 0.25, 'kg', 'week', 'measured:MET')),
  [plan(2000, {}), plan(900, {0: 2500, 6: 100}),
   plan(2100, {i: 2000 + i for i in range(7)})]]))''');
      const lose = Goal(
        'lose',
        1,
        'lb',
        'month',
        'calibrated',
        auto: true,
        floor: 1500,
      );
      List<String> plan(int target, Map<int, int> typed) => planLines(
        planWeek(
          Day.of(homes.ours.now()).start,
          target,
          kcalByDay(homes.ours),
          typed,
        ),
      );
      expect([
        _lines(homes),
        _lines(homes, days: null, atKg: 70),
        _lines(homes, goal: lose),
        _lines(homes, goal: Goal('gain', 0.25, 'st', 'year', choice), days: 20),
        _lines(
          homes,
          goal: const Goal('maintain', 0.25, 'kg', 'week', 'measured:MET'),
        ),
        [
          plan(2000, {}),
          plan(900, {0: 2500, 6: 100}),
          plan(2100, {for (var i = 0; i < 7; i++) i: 2000 + i}),
        ],
      ], theirs);
    });
  }

  test('an empty body says what is missing, in the same words', () {
    final homes = TwinHomes();
    expect([
      _lines(homes),
    ], homes.python('$_report\nprint(json.dumps([lines()]))'));
    expect(budgetOrDefault(homes.ours), kDefaultTargetKcal);
  });

  test('lines break where Python breaks them', () {
    final homes = TwinHomes();
    const text =
        'One over-reads two -- a self-made word, 18.5-24.9 is x-ray and '
        'well-known-thing (half-way) end-to-end Per-km = ~0.9 a/b-c dd-ee.';
    for (var width = 14; width < 60; width++) {
      expect(
        wrapText(text, width, indent: '  '),
        homes.python(
          'import textwrap; print(json.dumps(textwrap.wrap("$text", $width, '
          "initial_indent='  ', subsequent_indent='  ')))",
        ),
        reason: '$width',
      );
    }
  });

  test('workouts come from the recordings and the lock log', () {
    final homes = TwinHomes();
    Map<String, Object?> entry(Map<String, Object?> data, [String? at]) => {
      'timestamp': at ?? '2026-12-20T13:37:26.476620+00:00',
      'workout_data': data,
    };
    final log = {
      '2026-11-01': entry({'type': 'pc_workout_verified', 'source': '(50 min'}),
      '2026-12-20': [
        entry({
          'type': 'pc_workout_verified',
          'source': 'StrongLifts workout B (113 min, partial)',
          'duration_minutes': '113.3',
        }),
        entry({'type': 'phone_verified', 'source': 'ok (113 min)'}),
      ],
      '2026-12-21': entry({'type': 'phone_verified', 'source': 'ok (61 min)'}),
      '2026-12-22': [
        entry({
          'type': 'manual_workout',
          'activity_type': 'padel',
          'notes': 'then a walk of 2,5 km',
          'duration_minutes': 90,
          'start_time': '23:10',
          'end_time': '00:40',
        }),
        entry({'type': 'manual_workout', 'duration_minutes': 0}),
        entry({'type': 'relaxed_day_skip'}),
        'junk',
      ],
      '2026-12-23': entry({
        'type': 'manual_workout',
        'activity_type': 'walking',
        'duration_minutes': 30,
        'source': 'walk 800 m',
      }),
      '2026-12-24': entry({
        'type': 'runnerup_verified',
        'source': 'Auto-scanned: Walking: 8.3 km in 89 min',
        'distance_km': 8.27,
        'duration_minutes': 89.2,
        'completed_at': 1798067600.0,
      }),
      '2026-12-26': entry({
        'type': 'runnerup_verified',
        'duration_minutes': 50,
      }),
    };
    for (final home in [homes.ours.home, homes.theirs]) {
      final runs = Directory('$home/data/cloud/RunnerUp/processed')
        ..createSync(recursive: true);
      File('${runs.path}/a.tcx').writeAsStringSync(
        _tcx('2026-12-26T22:30:00Z', 'Running', [(1800.5, 5000), (20, 46)]),
      );
      File(
        '${runs.path}/b.tcx',
      ).writeAsStringSync(_tcx('2026-12-26T23:30:00Z', 'Biking', [(600, 0)]));
      File('${runs.path}/c.tcx').writeAsStringSync('<broken');
      File(
        '${runs.path}/../d.tcx',
      ).writeAsStringSync(_tcx('2026-12-26T22:30:00Z', 'Walking', [(60, 100)]));
      File(
        '${runs.path}/old.tcx',
      ).writeAsStringSync(_tcx('2026-10-26T22:30:00Z', 'Running', [(60, 100)]));
      workoutLogFile(homes.homeAt(home))
        ..createSync(recursive: true)
        ..writeAsStringSync(pythonJsonEncode(log));
    }
    homes.python('''
from pathlib import Path
from diet_guard import _activity_sources as a, _body_activity_store as s
a.screen_locker_log_file = lambda: (
    Path.home() / 'src/screen-locker/screen_locker/log.json')
s.set_activity(a.collect_sessions(_d.datetime.fromtimestamp(_now).date()))
''');
    final sources = WorkoutSources(homes.ours);
    expect(sources.available, isTrue);
    final store = BodyStore(homes.ours);
    final found = sources.collect();
    expect(found, hasLength(6));
    expect(store.setActivity(found), isTrue);
    expect(store.setActivity(store.activity().sessions), isFalse);
    homes.expectSame('body.json');
    expect(homes.warnings.single, contains('c.tcx'));
  });
}
