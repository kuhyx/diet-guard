/// The log tab of the lock window against the Python one over a fake Tk: the
/// same typing gives the same texts and the same meals.
library;

import 'dart:convert';

import 'package:diet_guard_pc/src/gate/log_form.dart';
import 'package:diet_guard_pc/src/gate/meal_fields.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const List<int> _slots = [480, 720, 960];

const _python = '''
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
from diet_guard import _gatelock as m
from diet_guard.tests._gate_fixtures import fake_tk
from diet_guard.tests._tk_fakes import FakeNotebook
import diet_guard.tests._tk_fakes as fakes

class Lock:
    def __init__(self, _root, _config, hooks, arbiter): self.hooks = hooks
    def setup(self):
        self.hooks.build_surface(fakes._FAKE_TK.Frame(),
                                 SimpleNamespace(output_name='a'))
    def grab_input(self): pass

def step(gate, name, *values):
    w = gate._widgets
    entries = {'amount': w.amount_entry, 'per': w.per_entry,
               'kcal': w.macros.kcal, 'protein': w.macros.protein,
               'carbs': w.macros.carbs, 'fat': w.macros.fat}
    if name == 'desc':
        gate._set_desc(values[0]); gate._on_desc_keyrelease(None)
    elif name in entries:
        gate._set_entry(entries[name], values[0])
        if name in ('amount', 'per'): gate._on_amount_change(None)
        else: gate._on_macro_edit(None)
    elif name == 'pieces':
        gate._vars.unit.set('items' if values[0] else 'grams')
        gate._on_unit_change(gate._vars.unit.get())
    elif name == 'pick':
        w.suggestion_box.selection_set(values[0])
        gate._on_suggestion_select(None)
    elif name == 'nothing': gate._nothing.pick(values[0])
    else: gate._on_submit()

out = []
with (fake_tk(), patch.object(m, 'LockWindow', Lock),
      patch.object(m, 'Arbiter'), patch.object(m, 'GateRoot'),
      patch.object(m, 'take_turn', lambda *_: list(SLOTS))):
    gate = m.MealGate(demo_mode=DEMO)
    for name, *values in STEPS:
        step(gate, name, *values)
        w, v = gate._widgets, gate._vars
        out.append([v.slot_header.get(), v.status.get(), v.preview.get(),
                    v.projection.get(), v.cal_headline.get(),
                    v.dashboard.get(), gate._get_desc(),
                    [e.get() for e in (w.amount_entry, w.per_entry,
                     w.macros.kcal, w.macros.protein, w.macros.carbs,
                     w.macros.fat)],
                    [n for n, _ in gate._state.suggestions],
                    len(gate._pending),
                    any(c.args[:1] == (1200,)
                        for c in gate.root.after.call_args_list)])
print(json.dumps(out))
''';

LogForm _form(TwinHomes twins, {required bool isDemo}) {
  final offline = MockClient((_) async => http.Response('', 503));
  final form = LogForm(
    GateCheck(
      twins.ours,
      holdCovers: (_) => false,
      isDayOff: (_) async => false,
    ),
    pending: _slots,
    lookup: NutritionLookup(twins.ours, client: offline),
    kuchnia: Kuchnia(twins.ours, newClient: () => offline),
    pull: () async => null,
    askClaude: (_) async => throw StateError('not asked'),
    close: () {},
    isDemo: isDemo,
  );
  addTearDown(form.dispose);
  return form;
}

void _step(LogForm form, String name, Object? value) {
  final field = MealField.values.asNameMap()[name];
  if (field != null) {
    form.typed(field, value! as String);
    return;
  }
  switch (name) {
    case 'pieces':
      form.setPieces(pieces: value! as bool);
    case 'pick':
      form.pickSuggestion(value! as int);
    case 'nothing':
      form.pickNothing(value! as String);
    default:
      form.submit();
  }
}

/// The log without the ids and seals, which are chance and key.
Object? _meals(String home) {
  final days = jsonDecode(home) as Map<String, Object?>;
  return days.map(
    (day, rows) => MapEntry(day, [
      for (final row in rows! as List<Object?>)
        {...row! as Map<String, Object?>}
          ..remove('id')
          ..remove('hmac'),
    ]),
  );
}

void _expectSame(
  TwinHomes twins,
  List<List<Object?>> steps, {
  bool isDemo = false,
}) {
  final theirs =
      twins.python(
            'SLOTS, DEMO = $_slots, ${isDemo ? 'True' : 'False'}\n'
            'STEPS = ${pythonStrOf(steps)}\n$_python',
          )!
          as List<Object?>;
  final form = _form(twins, isDemo: isDemo);
  final fields = form.fields;
  for (final (at, step) in steps.indexed) {
    _step(form, step.first! as String, step.elementAtOrNull(1));
    // Python left the slot and the forecast of the last meal standing.
    final last = theirs[at]! as List<Object?>;
    expect(
      plain([
        if (form.isDone) last.first else form.header,
        form.status,
        form.preview,
        if (form.isDone) last[3] else form.projection,
        form.headline,
        form.dashboard,
        fields.desc,
        [for (final field in MealField.values.skip(1)) fields.text(field)],
        [for (final (name, _) in fields.suggestions) name],
        form.pending.length,
        form.isDone,
      ]),
      last,
      reason: 'step $at: $step',
    );
  }
  expect(theirs, hasLength(steps.length));
  expect(form.header == '✓', form.isDone);
  const read =
      "print(json.dumps(open(os.environ['HOME'] + "
      "'/.local/share/diet_guard/food_log.json').read()))";
  expect(
    _meals(twins.pythonOnOurs(read)! as String),
    _meals(twins.python(read)! as String),
  );
}

void main() {
  const meals = <List<Object?>>[
    ['submit'],
    ['desc', 'shoarma'],
    ['kcal', '250'],
    ['amount', '330'],
    ['protein', '12.5'],
    ['per', ''],
    ['per', '150'],
    ['submit'],
    // The bank knows it now.
    ['desc', 'sho'],
    ['pick', 0],
    ['amount', '50'],
    ['pieces', true],
    ['amount', '2'],
    ['pieces', false],
    ['kcal', '1'],
    ['submit'],
    ['desc', 'apple'],
    ['pieces', true],
    ['amount', '3'],
    ['kcal', '95'],
    ['submit'],
  ];

  for (final isDemo in [false, true]) {
    test('meals typed by hand, demo $isDemo', () {
      final twins = TwinHomes()
        ..seed('.budget', {
          'v': 2,
          'b': 2000,
          't': '2026-12-01T08:00:00+01:00',
          'w': 80.5,
        });
      _expectSame(twins, meals, isDemo: isDemo);
    });
  }

  test('meals without numbers, and "nothing" asked again and again', () {
    _expectSame(TwinHomes(), [
      ['desc', 'something grandma made'],
      ['amount', '200'],
      ['submit'],
      ['desc', 'nothing'],
      ['submit'],
      ['desc', 'nothing'],
      ['submit'],
    ]);
  });

  test('the third "nothing" in a row asks: skipped or unsure', () {
    // Logged by the form: an entry without a seal does not count.
    for (final answer in ['unsure', 'skipped']) {
      _expectSame(TwinHomes(), [
        for (var meal = 0; meal < 3; meal++) ...[
          ['desc', 'nothing'],
          ['submit'],
        ],
        ['nothing', answer],
      ]);
    }
  });
}
