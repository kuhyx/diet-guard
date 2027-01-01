/// The "send to Claude" worker against Python: the rules, the help of the food
/// bank, and the meals that it logs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart' show E2eCipher;
import 'package:diet_guard_pc/src/claude/claude_home.dart';
import 'package:diet_guard_pc/src/claude/estimate.dart';
import 'package:diet_guard_pc/src/claude/estimator.dart';
import 'package:diet_guard_pc/src/claude/meal_handler.dart';
import 'package:diet_guard_pc/src/claude/meal_request.dart';
import 'package:diet_guard_pc/src/claude/meal_server.dart';
import 'package:diet_guard_pc/src/claude/rough_sweeper.dart';
import 'package:diet_guard_pc/src/claude/turns.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'python_twin.dart';
import 'twin_homes.dart';

final Map<String, Object?> _contract = jsonDecode(
  File('${repoRoot.path}/tests/fixtures/claude_relay_contract.json')
      .readAsStringSync(),
) as Map<String, Object?>;

final Directory _skill = Directory('${repoRoot.path}/skills/diet-food');

const Map<String, Object?> _answer = {
  'desc': ' Jajka i chleb ',
  'grams': 190,
  'kcal': 410.5,
  'protein_g': 17,
  'carbs_g': 22.25,
  'fat_g': 26,
  'components': [
    {
      'name': 'Jajka',
      'grams': 120,
      'kcal': 300,
      'protein_g': 14,
      'carbs_g': 1,
      'fat_g': 25,
    },
  ],
};

String _reason(Object? Function() work) {
  try {
    work();
    return 'ok';
  } on BadRequest catch (error) {
    return error.message;
  } on InvalidEstimate catch (error) {
    return error.message;
  }
}

GateCheck _gate(TwinHomes homes) => GateCheck(
  homes.ours,
  holdCovers: (_) => false,
  isDayOff: (_) async => false,
);

void main() {
  test('the same bodies are good, and bad for the same reason', () {
    final cases = [
      for (final row in _contract['body_cases']! as List<Object?>)
        row! as Map<String, Object?>,
    ];
    final bodies = [
      for (final row in cases) row['body']! as Map<String, Object?>,
      {'text': 7, 'client_slot_min': 1, 'mode': 'due'},
      {'text': 'ż' * 2000, 'client_slot_min': true, 'mode': 'due'},
      {'text': 'a', 'client_slot_min': 1.0, 'mode': 'due'},
      {'photo_jpeg_b64': '_9j_', 'client_slot_min': 1, 'mode': 'due'},
    ];
    final ours = [
      for (final body in bodies) _reason(() => MealRequest.from(body)),
    ];
    expect(
      [for (final row in cases) row['valid']],
      [for (final reason in ours.take(cases.length)) reason == 'ok'],
    );
    expect(
      ours,
      TwinHomes().python('''
from diet_guard._claude_contract import parse_body, BadRequestError
def reason(body):
    try:
        parse_body(body)
    except BadRequestError as err:
        return str(err)
    return 'ok'
print(json.dumps([reason(b) for b in json.loads(${jsonEncode(jsonEncode(bodies))})]))
'''),
    );
  });

  test('the same answers of the model are good, with the same numbers', () {
    final answers = <Object?>[
      _answer,
      {..._answer, 'grams': 0},
      {..._answer, 'kcal': 5001},
      {..._answer, 'fat_g': -0.5},
      {..._answer, 'carbs_g': '3'},
      {..._answer, 'protein_g': true},
      {..._answer, 'desc': '  '},
      {..._answer, 'desc': 'x' * 121},
      {..._answer, 'components': 'none'},
      {
        ..._answer,
        'components': [1],
      },
      {..._answer, 'components': null},
      [1],
    ];
    expect(
      [
        for (final answer in answers)
          switch (_reason(() => Estimate.from(answer))) {
            'ok' => () {
              final Estimate(:desc, :numbers, :components) = .from(answer);
              return [desc, ...numbers.values, components];
            }(),
            final reason => reason,
          },
      ],
      TwinHomes().python('''
from diet_guard._claude_schema import parse_estimate, InvalidEstimateError
def read(data):
    try:
        e = parse_estimate(data)
    except InvalidEstimateError as err:
        return str(err)
    return [e.desc, e.grams, e.kcal, e.protein_g, e.carbs_g, e.fat_g, list(e.components or [])]
print(json.dumps([read(a) for a in json.loads(${jsonEncode(jsonEncode(answers))})]))
'''),
    );
  });

  test('the same rules and the same help for the model', () {
    final homes = TwinHomes()
      ..seed('food_bank.json', {
        for (final (i, name) in const [
          'Jajko sadzone',
          'Chleb żytni',
          'Kawa z mlekiem',
          'Żurek',
          'Ryż',
          'Zupa',
          'Masło',
        ].indexed)
          name.toLowerCase(): {
            'desc': name,
            'kcal': 100.5 + i,
            'protein_g': 3.0,
            'carbs_g': 1e-5,
            'fat_g': 1234567.0,
            'grams': 50,
            'count': i,
          },
      });
    const texts = [
      '2 jajka sadzone i chleb',
      'ryż,żurek + KAWA Z MLEKIEM',
      '',
      null,
      'zupa oraz masło; kiwi',
      'izbazi and z',
    ];
    expect(
      [
        ClaudeHome(homes.ours, _skill).skillText(),
        kEstimateSchema,
        for (final text in texts)
          ClaudeEstimator.contentOf(FoodBank(homes.ours), text, null),
      ],
      homes.python('''
from diet_guard import _claude_estimate, _claude_sandbox, _claude_schema
print(json.dumps([_claude_sandbox.skill_text(), _claude_schema.SCHEMA] +
    [_claude_estimate._content(t, None) for t in json.loads(${jsonEncode(jsonEncode(texts))})]))
'''),
    );
  });

  test('a request logs the same meal, and only once', () async {
    final homes = TwinHomes();
    final handler = MealHandler(
      _gate(homes),
      (_, _) async => Estimate.from(_answer),
      Turns(),
      log: (_, _) {},
    );
    final rid = _contract['rid']! as String;
    for (final (id, mode, slot) in [
      (rid, 'due', 1),
      (rid, 'due', 1),
      ('${rid.substring(0, 25)}F', 'normal', 1100),
    ]) {
      final body = {
        'rid': id,
        'created': kTwinNow * 1000,
        'text': 'jajka',
        'client_slot_min': slot,
        'mode': mode,
      };
      expect(
        plain(await handler.handle(body)),
        homes.python('''
import asyncio, time
from diet_guard import _claude_worker, _claude_schema, _state
from diet_guard._state import now_local
answer = _claude_schema.parse_estimate(json.loads(${jsonEncode(jsonEncode(_answer))}))
async def estimate(text, photo):
    return answer
handler = _claude_worker.MealHandler(estimate, now_local, lambda: $kTwinNow)
print(json.dumps(asyncio.run(handler.handle(json.loads(${jsonEncode(jsonEncode(body))})))))
'''),
      );
      homes.expectSame('food_log.json');
    }
    expect(FoodLog(homes.ours).load().values.single, hasLength(2));
    expect(entryIdOf(rid), _contract['entry_id']);
  });

  test('a quick note becomes the same meal', () async {
    final homes = TwinHomes()
      ..seed('food_log.json', {
        '2026-12-31': [
          for (final id in ['n1', 'n2'])
            {
              'id': id,
              'time': '2026-12-31T12:00:00+01:00',
              'desc': 'miska $id',
              'kcal': 0,
              'source': 'rough',
              'slot': 12,
            },
        ],
      });
    Future<String?> fine() async => null;
    final sweeper = RoughSweeper(
      FoodLog(homes.ours),
      (text, _) async => text!.contains('n1')
          ? Estimate.from(_answer)
          : throw const EstimateError(EstimateError.invalid, 'no'),
      Turns(),
      pull: fine,
      publish: fine,
      log: (_, _) {},
    );
    final done = [for (var i = 0; i < 4; i++) await sweeper.sweep()];
    expect(
      done,
      homes.python('''
import asyncio
from diet_guard import _rough_sweep, _claude_sync, _claude_schema
from diet_guard._claude_estimate import EstimateError, INVALID
_claude_sync.pull_peers = _claude_sync.publish = lambda: None
answer = _claude_schema.parse_estimate(json.loads(${jsonEncode(jsonEncode(_answer))}))
async def estimate(text, photo):
    if 'n1' in text: return answer
    raise EstimateError(INVALID, 'no')
async def rounds():
    sweeper = _rough_sweep.RoughSweeper(asyncio.Lock(), estimate)
    return [await sweeper.sweep() for _ in range(4)]
print(json.dumps(asyncio.run(rounds())))
'''),
    );
    homes.expectSame('food_log.json');
  });

  test('the sealed nodes of the contract open', () async {
    final key = _contract['key_hex']! as String;
    final sealer = RelaySealer(
      E2eCipher([
        for (var i = 0; i < key.length; i += 2)
          int.parse(key.substring(i, i + 2), radix: 16),
      ]),
      layout: kMealLayout,
    );
    expect(kMealLayout.root, _contract['root']);
    final results = _contract['results']! as Map<String, Object?>;
    for (final node in [_contract['request'], ...results.values]) {
      final row = node! as Map<String, Object?>;
      expect(await sealer.open(row['path']! as String, row['node']), {
        ...row['plain']! as Map<String, Object?>,
        ...row['clear']! as Map<String, Object?>,
      });
    }
  });
}
