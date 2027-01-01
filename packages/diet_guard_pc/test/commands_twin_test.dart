/// The other commands against Python: the same words, exit codes and files.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard_pc/src/cli/diet_cli.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

/// What the user types on the questions, and the command line.
typedef Call = (List<String> answers, List<String> arguments);

const _stubs = '''
import contextlib, io, sys
import freedays, sickdays
from diet_guard import _cli, _cli_gate, _cli_kuchnia, _cli_log, _cli_meal_plans
from diet_guard import _gate, _resolve, _sync_events
later = []
_gate.hold_covers = lambda at: False
freedays.is_free_day = lambda day: False
sickdays.stands_down = lambda *day: False
_resolve.estimate_off = lambda *food: None
_cli._errors.install = lambda: None
_sync_events.pull_shared_log = lambda: 'no net'
_cli_log.publish_after_log_detached = later.append
_cli_log._warm_catering_bank_detached = lambda: None
_cli_gate.pull_peer_logs = lambda: 'phone asleep'
_cli_gate._run_window = lambda emit, demo: emit(f'lock {demo}')
''';

/// Runs [calls] in Python; returns the exit code and the words of each.
Object? _theirs(TwinHomes homes, List<Call> calls) {
  final plain = [
    for (final (answers, arguments) in calls) [answers, arguments],
  ];
  return homes.python('''
$_stubs
out = []
for answers, call in ${pythonStrOf(plain)}:
    said = io.StringIO()
    sys.stdin = io.StringIO(''.join(line + '\\n' for line in answers))
    with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
        try:
            code = _cli.main(call)
        except SystemExit as stop:
            code = stop.code
        for failed in later:
            _sync_events.publish_after_log()
            failed('no net')
        later.clear()
    text = said.getvalue()
    out.append([code, text.split('error: ')[-1] if code == 2 and 'usage' in text else text])
print(json.dumps(out))
''');
}

/// Runs [calls] in Dart.
Future<Object?> _ours(TwinHomes homes, List<Call> calls) async {
  final home = homes.ours;
  final out = <Object?>[];
  for (final (answers, arguments) in calls) {
    final said = StringBuffer();
    final left = answers.iterator;
    final offline = MockClient((_) async => http.Response('', 503));
    final code = await DietCli(
      home,
      emit: said.writeln,
      complain: (line) => said.writeln(line.split('error: ').last),
      ask: (question) {
        said.writeln(question);
        return left.moveNext() ? left.current : '';
      },
      publisher: Publisher(home, sync: () async => 'no net'),
      pullLogs: () async => 'phone asleep',
      gate: GateCheck(
        home,
        holdCovers: (_) => false,
        isDayOff: (_) async => false,
      ),
      lookup: NutritionLookup(home, client: offline),
      kuchnia: Kuchnia(home, newClient: () => offline),
      lockScreen: ({required isDemo}) async {
        said.writeln('lock ${isDemo ? 'True' : 'False'}');
        return false;
      },
    ).run(arguments);
    out.add([code, '$said']);
  }
  return out;
}

/// The log of [home] without the ids and the signatures over them.
Object? _log(String home) => jsonDecode(
  File('$home/.local/share/diet_guard/food_log.json').readAsStringSync(),
  reviver: (key, value) => key == 'id' || key == 'hmac' ? null : value,
);

Future<void> _expectSame(TwinHomes homes, List<Call> calls) async {
  final theirs = _theirs(homes, calls)! as List<Object?>;
  final ours = (await _ours(homes, calls))! as List<Object?>;
  for (var i = 0; i < calls.length; i++) {
    expect(ours[i], theirs[i], reason: 'call $i: ${calls[i]}');
  }
}

const Map<String, Object?> _dish = {
  'name': 'Żurek z jajkiem',
  'kcal': 412.5,
  'protein_g': 20.0,
  'carbs_g': 31.5,
  'fat_g': 12.0,
  'grams': 350.0,
  'priority': 1,
  'slot_label': 'Obiad',
  'dish_key': '501',
};

void main() {
  test('meals: init, ate, status, undo, averages', () async {
    final homes = TwinHomes();
    await _expectSame(homes, const [
      ([], ['status']),
      ([], ['averages']),
      ([], ['undo']),
      (['78', 'tall'], ['init']),
      (['78', '169', '26', 'x', '1.375', '200'], ['init']),
      ([' 78.44 ', '169', '26.5', 'M', '1.375', '200'], ['init']),
      ([], ['ate', 'egg', '--count', '3']),
      ([], ['ate', 'nothing known']),
      ([], ['ate', 'big mac', '--kcal', '503.25', '--protein', '25']),
      ([], ['ate', 'big mac', '--count', '2']),
      ([], ['ate', 'soup', '--kcal=40', '--per', '100', '--grams', '350']),
      ([], ['ate', 'a very long description with ąęć', '--kcal', '1']),
      ([], ['ate', 'egg', '--date', '2027-01-02']),
      ([], ['ate', 'egg', '--date', '2027-01-02', '--hour', '25']),
      ([], ['ate', 'egg', '--date', '2027-01-02', '--hour', 'noon']),
      ([], ['ate', 'egg', '--date', '2027-01-02', '--hour', '3']),
      ([], ['ate', 'egg', '--date', 'soon', '--hour', '12']),
      ([], ['status']),
      ([], ['undo']),
      ([], ['status']),
      ([], ['averages']),
      ([], ['ate']),
      ([], ['ate', 'egg', '--kcal', 'many']),
      ([], ['status', 'now']),
    ]);
    homes
      ..expectSame('.budget')
      ..expectSame('.budget_history')
      ..expectSame('body.json')
      ..expectSame('food_bank.json');
    expect(_log(homes.ours.home), _log(homes.theirs));
  });

  test('a meal for a day to come, and the weeks behind', () async {
    final homes = TwinHomes()
      ..seed('.budget', {'v': 2, 'b': 2000, 't': '2026-12-01T08:00:00+01:00'});
    final slots =
        homes.python('''
from diet_guard._meal_schedule_store import current_schedule
from diet_guard._slots import day_slots, slot_label
print(json.dumps([slot_label(slot) for slot in day_slots(current_schedule())]))
''')!
            as List<Object?>;
    await _expectSame(homes, [
      for (final slot in slots)
        (const [], ['ate', 'apple', '--date', '20270102', '--hour', '$slot']),
      ([], ['ate', 'apple', '--date', '2026-12-31', '--hour', '${slots[0]}']),
      (const [], ['status']),
    ]);
    expect(_log(homes.ours.home), _log(homes.theirs));
  });

  test('catering and the gate', () async {
    final homes = TwinHomes();
    await _expectSame(homes, const [
      ([], ['gate', '--check']),
      ([], ['gate', '--demo']),
    ]);
    homes.seed('kuchnia_delivery.json', {
      'day': '2027-01-01',
      'dishes': [
        _dish,
        {..._dish, 'name': 'Ryż', 'priority': 2, 'dish_key': '502'},
        {..._dish, 'name': 'Kasza', 'priority': 3, 'dish_key': '503'},
      ],
    });
    await _expectSame(homes, const [
      ([], ['kuchnia']),
      (['n'], ['kuchnia', '--log']),
      ([], ['gate']),
      ([], ['status']),
      (['Y'], ['kuchnia', '--log']),
      ([], ['kuchnia', '--log', '--yes']),
      ([], ['status']),
      ([], ['gate']),
    ]);
    expect(_log(homes.ours.home), _log(homes.theirs));
  });

  test('catering without a login says how to add one', () async {
    final homes = TwinHomes();
    final [code, text] =
        (_theirs(homes, const [
                      ([], ['kuchnia']),
                    ])!
                    as List<Object?>)
                .single!
            as List<Object?>;
    expect(
      await _ours(homes, const [
        ([], ['kuchnia']),
      ]),
      [
        [code, '$text'.replaceAll(homes.theirs, homes.ours.home)],
      ],
    );
  });

  test('meal plans', () async {
    final homes = TwinHomes();
    final folder = Directory.systemTemp.createTempSync('diet_plans');
    addTearDown(() => folder.deleteSync(recursive: true));
    String file(String name, String text) {
      final path = '${folder.path}/$name';
      File(path).writeAsStringSync(text);
      return path;
    }

    final plain = file('2027-01-04-week.md', 'intro\r\n#  Cuts \r\n## Żurek\n');
    final made = file(
      'made.json',
      '{"title": "Made", "from": "2027-01-11", "days": [{"d": 1.0}]}',
    );
    await _expectSame(homes, [
      (const [], ['meal-plan']),
      (const [], ['meal-plan', 'add']),
      (const [], ['meal-plan', 'add', '${folder.path}/./none.md']),
      (const [], ['meal-plan', 'add', folder.path]),
      (const [], ['meal-plan', 'add', plain]),
      (const [], ['meal-plan', 'add', made]),
      (const [], ['meal-plan', 'add', file('bad.json', '[1]')]),
      (const [], ['meal-plan', 'add', file('x.md', 'no day')]),
      (
        const [],
        ['meal-plan', 'add', plain, '--id', 'b', '--to', '2027-01-01'],
      ),
      (const [], ['meal-plan', 'add', plain, '--id', 'b', '--from=2027-02-01']),
      (const [], ['meal-plan', 'list']),
      (const [], ['meal-plan', 'show', '2027-01-04-week']),
      (const [], ['meal-plan', 'show', 'made']),
      (const [], ['meal-plan', 'show']),
      (const [], ['meal-plan', 'delete', 'made']),
      (const [], ['meal-plan', 'delete', 'made']),
      (const [], ['meal-plan']),
      (const [], ['meal-plan', 'eat']),
    ]);
    homes.expectSame('meal_plans.json');
  });

  test('help and wrong commands', () async {
    final homes = TwinHomes();
    final said =
        (await _ours(homes, const [
              ([], ['--help']),
              ([], ['ate', '-h']),
              ([], []),
              ([], ['eat']),
            ]))!
            as List<Object?>;
    expect([for (final row in said) (row! as List<Object?>)[0]], [0, 0, 2, 2]);
    expect('${said[0]}', contains('meal-plan [action] [target]'));
    expect('${said[1]}', contains('usage: diet_guard ate description'));
    expect('${said[3]}', contains("invalid choice: 'eat'"));
  });
}
