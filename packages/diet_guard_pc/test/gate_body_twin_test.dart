/// The body tab of the lock window against the Python one over a fake Tk: both
/// do the same steps, and show and write the same.
library;

import 'dart:io';

import 'package:diet_guard_pc/src/gate/body_graph.dart';
import 'package:diet_guard_pc/src/gate/body_model.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

// A step is a name with its values; each side reads it in its own way.
const _python = '''
from unittest.mock import patch
from diet_guard import _gatelock_body as m, _gatelock_glyphs as g
from diet_guard._gatelock_body_glyphs import ACTIVITY
from diet_guard.tests._gate_fixtures import fake_tk
from diet_guard.tests._tk_fakes import FakeNotebook

class Canvas:
    def __init__(self): self.seen = []
    def delete(self, _all): self.seen = []
    def __getattr__(self, name):
        def call(*at, **look):
            self.seen.append([name[7:], [round(c, 6) for c in at],
                              look.get('text')])
        return call

class Menu:
    state = None
    def __getitem__(self, _key): return self
    def entryconfigure(self, _index, state): self.state = state

def fields(v):
    return {'birth': v.profile.birth, 'height': v.profile.height,
            'weight': v.logs.weight, 'weightDay': v.logs.weight_day,
            'fat': v.logs.body_fat, 'fatDay': v.logs.fat_day,
            'amount': v.goal.amount, 'floor': v.goal.floor,
            'atKg': v.goal.at_kg, 'target': v.goal.target,
            'planTarget': v.plan.target}

def step(tab, name, *values):
    v = tab.vars
    if name in fields(v): fields(v)[name].set(values[0]); return
    if name == 'sex': v.profile.sex.set(values[0]); return
    if name == 'day': v.plan.days[values[0]].set(values[1]); return
    if name == 'range': tab.set_range(values[0]); return
    if name == 'graph': v.logs.graph.set(values[0]); tab.refresh(); return
    if name == 'goal':
        for part, value in values[0].items():
            {'direction': lambda: v.goal.direction.set(g.DIRECTION[value]),
             'amount': lambda: v.goal.amount.set(value),
             'weightUnit': lambda: v.goal.weight_unit.set(value),
             'timeUnit': lambda: v.goal.time_unit.set(g.SPAN[value]),
             'activity': lambda: v.goal.activity.set(ACTIVITY[value]),
             'auto': lambda: v.goal.auto.set('1' if value else '0')}[part]()
        tab.goal_changed(); return
    {'saveTarget': tab.save_target, 'saveProfile': tab.save_profile,
     'saveWeight': tab.save_weight, 'deleteWeight': tab.delete_weight,
     'saveBodyFat': tab.save_body_fat, 'deleteBodyFat': tab.delete_body_fat,
     'refresh': tab.refresh}[name]()

out = []
with fake_tk(), patch.object(m, 'publish_after_log_detached'):
    tab = m.BodyTab(FakeNotebook())
    tab._canvas, tab._activity_menu = Canvas(), Menu()
    for name, *values in STEPS:
        step(tab, name, *values)
        if name in fields(tab.vars) or name in ('sex', 'day'): continue
        out.append([name, tab.vars.status.get(), tab.vars.goal.answer.get(),
                    {k: f.get() for k, f in fields(tab.vars).items()},
                    [b.get() for b in tab.vars.blocks.values()],
                    tab._activity_menu.state == 'normal', tab._canvas.seen])
print(json.dumps(out))
''';

double _round(double value) => double.parse(pythonFixed(value, 6));

List<Object?> _flat(List<Spot> spots) => [
  for (final (x, y) in spots) ...[_round(x), _round(y)],
];

/// What Python would draw for [graph], in its order.
List<Object?> _drawn(WeightGraph? graph) {
  if (graph == null) {
    return [
      [
        'text',
        <num>[360, 150],
        '∅',
      ],
    ];
  }
  final box = graph.box;
  final (left, right) = (box.x(0), box.x(1));
  List<Object?> item(String kind, List<double> at, [String? text]) => [
    kind,
    at.map(_round).toList(),
    text,
  ];
  return [
    if (graph.band case (final top, final bottom)) ...[
      item('rectangle', [left, top, right, bottom]),
      item('text', [right - 4, top + 2], '✓'),
    ],
    for (final (y, text) in graph.ticks) ...[
      item('line', [left, y, right, y]),
      item('text', [GraphBox.left - 6, y], text),
    ],
    if (graph.points.length > 1) ['line', _flat(graph.points), null],
    for (final (x, y) in graph.points)
      item('oval', [x - 3, y - 3, x + 3, y + 3]),
    if (graph.fan.isNotEmpty) ['polygon', _flat(graph.fan), null],
    if (graph.targetY case final y?) item('line', [left, y, right, y]),
    if (graph.trend.length > 1) ['line', _flat(graph.trend), null],
    if (graph.central.isNotEmpty) ['line', _flat(graph.central), null],
    if (graph.marker case (at: (final x, final y), :final label)) ...[
      item('line', [x, y, x, box.y(0)]),
      item('oval', [x - 4, y - 4, x + 4, y + 4]),
      item('text', [x - 6, y - 6], label),
    ],
    if (graph.cue case final cue?)
      item('text', [left + 6, GraphBox.top + 4], cue),
    item('text', [left, box.height - GraphBox.bottom + 14], graph.firstDay),
    item('text', [right, box.height - GraphBox.bottom + 14], graph.lastDay),
  ];
}

void _step(BodyModel tab, String name, List<Object?> values) {
  final field = BodyField.values.asNameMap()[name];
  if (field != null) {
    tab.typed(field, values.single! as String);
    return;
  }
  switch (name) {
    case 'sex':
      tab.sex = values.single! as String;
    case 'day':
      tab.planDays[values.first! as int] = values.last! as String;
    case 'range':
      tab.setRange(values.single as int?);
    case 'graph':
      tab.showFat(isFat: values.single == 'fat');
    case 'goal':
      final parts = values.single! as Map<String, Object>;
      tab.setGoal(
        direction: parts['direction'] as String?,
        amount: parts['amount'] as String?,
        weightUnit: parts['weightUnit'] as String?,
        timeUnit: parts['timeUnit'] as String?,
        activity: parts['activity'] as String?,
        auto: parts['auto'] as bool?,
      );
    default:
      <String, void Function()>{
        'saveTarget': tab.saveTarget,
        'saveProfile': tab.saveProfile,
        'saveWeight': tab.saveWeight,
        'deleteWeight': tab.deleteWeight,
        'saveBodyFat': tab.saveBodyFat,
        'deleteBodyFat': tab.deleteBodyFat,
        'refresh': tab.refresh,
      }[name]!();
  }
}

const _quiet = {'sex', 'day'};

void _expectSame(TwinHomes twins, List<List<Object?>> steps) {
  final theirs =
      twins.python('STEPS = ${pythonStrOf(steps)}\n$_python')! as List<Object?>;
  final tab = BodyModel(twins.ours, publish: () async => null);
  var at = 0;
  for (final [first, ...values] in steps) {
    final name = first! as String;
    _step(tab, name, values);
    if (BodyField.values.asNameMap().containsKey(name) ||
        _quiet.contains(name)) {
      continue;
    }
    expect(
      plain([
        name,
        tab.status,
        tab.answer,
        {for (final field in BodyField.values) field.name: tab.text(field)},
        [for (final block in BodyBlock.values) tab.block(block)],
        tab.canCalibrate,
        _drawn(tab.graph),
      ]),
      theirs[at],
      reason: 'step ${at++}: $name $values',
    );
  }
  expect(at, theirs.length);
  expect(twins.warnings, isEmpty);
  twins.expectSame('body.json');
}

String _day(int back) => '${Day.of(DateTime(2027)) - back}';

/// A person whose weight goes down by [slope] kg each day.
void _seedPerson(TwinHomes twins, double slope, {int fed = 25}) => twins
  ..seed('.budget', {'v': 2, 'b': 2100, 't': '2026-12-01T08:00:00+01:00'})
  ..seed('body.json', {
    'v': 1,
    'profile': {
      'birth': {'v': '2000-05-22', 't': 'x'},
      'height_cm': {'v': 169.0, 't': 'x'},
      'sex': {'v': 'm', 't': 'x'},
    },
    'weights': {
      for (var back = 0; back < 100; back += 1 + back % 3)
        _day(back): {
          'kg': double.parse(
            (78 + slope * back + (back % 5) * 0.2).toStringAsFixed(2),
          ),
          'src': 'manual',
          't': 'x',
        },
    },
    'bodyfat': {
      _day(40): {'pct': 21.5, 't': 'x'},
      _day(3): {'pct': 20.3, 't': 'x'},
    },
    'steps': {
      for (var back = 0; back < 20; back++)
        _day(back): {'n': 5000 + back * 311, 't': 'x'},
    },
    'activity': {
      't': '2026-12-31T20:11:12+01:00',
      'sessions': [
        for (var back = 1; back < 26; back += 2)
          {
            'day': _day(back),
            'kind': back % 4 == 1 ? 'run' : 'strength',
            'min': 31.5 + back,
            'km': back % 4 == 1 ? 5.25 : null,
            'label': '',
            'src': 'phone',
            'start': null,
            'end': null,
          },
      ],
    },
  })
  ..seed('food_log.json', {
    for (var back = 0; back < fed; back++)
      _day(back): [
        {
          'id': '$back',
          'time': '${_day(back)}T12:00:00+01:00',
          'desc': 'food',
          'grams': 100.0,
          'kcal': 1900.0 + back * 7,
          'protein_g': 1.0,
          'carbs_g': 1.0,
          'fat_g': 1.0,
          'source': 'manual',
        },
      ],
  });

void main() {
  test('an empty body: the profile, then each field and its mistakes', () {
    final twins = TwinHomes()
      ..seed('.budget', {'v': 2, 'b': 2000, 't': '2026-12-01T08:00:00+01:00'});
    _expectSame(twins, [
      ['refresh'],
      ['height', '9'],
      ['saveProfile'],
      ['birth', '2000-05-22'],
      ['height', ' 169,5 '],
      ['sex', 'm'],
      ['saveProfile'],
      ['weight', '7'],
      ['saveWeight'],
      ['weight', '80,45'],
      ['weightDay', 'soon'],
      ['saveWeight'],
      ['deleteWeight'],
      ['weightDay', '20261230'],
      ['saveWeight'],
      ['weight', '79.9'],
      ['weightDay', '2026-12-28'],
      ['saveWeight'],
      ['fat', '2'],
      ['saveBodyFat'],
      ['fat', '22.25'],
      ['saveBodyFat'],
      ['graph', 'fat'],
      ['fatDay', 'x'],
      ['deleteBodyFat'],
      ['fatDay', '2027-01-01'],
      ['deleteBodyFat'],
      ['graph', 'weight'],
      ['target', '1'],
      ['saveTarget'],
      ['target', '72,5'],
      ['saveTarget'],
      ['target', ''],
      ['saveTarget'],
      ['weightDay', '2026-12-30'],
      ['deleteWeight'],
    ]);
    twins.expectSame('.budget');
  });

  for (final slope in [0.06, 0.004, 0.0, -0.05]) {
    test('the outlook, the graph and the goal at $slope kg a day', () {
      final twins = TwinHomes();
      _seedPerson(twins, slope, fed: slope == 0 ? 3 : 25);
      _expectSame(twins, [
        ['refresh'],
        for (final days in [30, 365, null, 90]) ['range', days],
        ['target', '70'],
        ['saveTarget'],
        ['target', '90'],
        ['saveTarget'],
        [
          'goal',
          <String, Object>{'auto': true},
        ],
        ['floor', '1500'],
        [
          'goal',
          <String, Object>{'activity': 'calibrated'},
        ],
        [
          'goal',
          <String, Object>{'activity': 'measured:ACSM'},
        ],
        ['floor', 'x'],
        [
          'goal',
          <String, Object>{
            'auto': false,
            'direction': 'gain',
            'amount': '0.75',
            'weightUnit': 'lb',
            'timeUnit': 'month',
          },
        ],
        [
          'goal',
          <String, Object>{'amount': '-3', 'direction': 'maintain'},
        ],
        [
          'goal',
          <String, Object>{'amount': '9', 'direction': 'lose'},
        ],
        ['atKg', '100'],
        ['refresh'],
        ['atKg', 'x'],
        ['planTarget', '1500.9'],
        ['day', 0, '3000'],
        ['day', 1, '3000'],
        ['day', 6, '2500,5'],
        ['refresh'],
        ['planTarget', ''],
        for (var day = 0; day < 7; day++) ['day', day, '2000'],
        ['refresh'],
        ['graph', 'fat'],
      ]);
    });
  }

  test('a failing sync is told, and the change stays', () async {
    final twins = TwinHomes();
    _seedPerson(twins, 0.05);
    var calls = 0;
    final tab =
        BodyModel(
            twins.ours,
            publish: () async => ++calls == 1 ? 'no net' : null,
          )
          ..typed(.weight, '77')
          ..saveWeight();
    expect(tab.status, '✓ 77 kg  2027-01-01');
    await tab.published;
    expect(tab.status, '✓   ✗ ⟳');
    expect(tab.text(.atKg), '77');
  });

  test('a broken disk is told and does not throw', () {
    final twins = TwinHomes();
    _seedPerson(twins, 0.05);
    var isShown = false;
    final tab = BodyModel(twins.ours, publish: () async => null)
      ..changed = (() => isShown = true)
      ..typed(.weight, '77');
    // A file where the folder should be.
    final folder = twins.ours.body.parent..deleteSync(recursive: true);
    File(folder.path).createSync();
    tab.saveWeight();
    expect(tab.status, '⚠');
    expect(isShown, isTrue);
  });
}
