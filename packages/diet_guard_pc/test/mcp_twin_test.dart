/// The tools for Claude against the Python ones, and the server itself.
library;

import 'dart:async';
import 'dart:convert';

import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/mcp/meal_server.dart';
import 'package:diet_guard_pc/src/mcp/meal_tools.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

MealTools _toolsOf(TwinHomes homes) => MealTools(
  GateCheck(homes.ours, holdCovers: (_) => false, isDayOff: (_) async => false),
  NutritionLookup(homes.ours),
  publish: () async => 'offline',
);

const ManualMacros _macros = (
  kcal: 300.0,
  proteinG: 20.0,
  carbsG: 0.0,
  fatG: 0.0,
  perGrams: null,
);

void _seed(TwinHomes homes) {
  final python = homes.python('''
import json
from diet_guard._budget import write_budget
from diet_guard._state import log_meal
from diet_guard._resolve import ManualMacros, resolve_nutrition
write_budget(2000)
food = resolve_nutrition('x', grams=200, manual_macros=ManualMacros(kcal=900, protein=50, carbs=60, fat=30))
log_meal('żurek', food, 720)
from diet_guard._state import load_log
print(json.dumps(load_log()))
''');
  final today = (python! as Map).values.single as List;
  homes
    ..seed('food_log.json', {
      '2026-12-31': [
        {
          'time': '2026-12-31T12:00:00+01:00',
          'desc': 'bigos',
          'kcal': 2500,
          'protein_g': 90,
          'carbs_g': 100,
          'fat_g': 70.5,
          'grams': 600,
          'source': 'manual',
          'slot': 12,
        },
      ],
      '2027-01-01': today,
    })
    ..seed('.budget', {'b': 2000})
    ..seed('.budget_history', <String, Object?>{});
}

void main() {
  test('the answers are those of Python', () async {
    for (final isSeeded in [false, true]) {
      final homes = TwinHomes();
      if (isSeeded) _seed(homes);
      final tools = _toolsOf(homes);
      final theirs = homes.python('''
import json
from diet_guard import _mcp as m
print(json.dumps([m.get_status(), m.list_today(), m.get_averages(), m.get_slots()]))
''');
      expect(
        plain([
          await tools.status(),
          tools.meals(),
          tools.averages(),
          tools.slots(),
        ]),
        theirs,
      );
    }
  });

  test('a meal is previewed, logged or refused as in Python', () async {
    final homes = TwinHomes();
    final tools = _toolsOf(homes);
    final theirs =
        homes.python('''
import json
from diet_guard import _mcp as m
x = m.Macros(kcal=300, protein=20)
out = []
for slot in [None, 12, '8:00', '07:15', 24, 13, 'noon', '25', '12:60', -1]:
    for confirm in [False, True]:
        out.append(m.log_meal('owsianka', 250, x, slot, confirm=confirm))
out.append(m.log_meal('owsianka', None, x))
print(json.dumps(out))
''')!
            as List;
    final ours = <Object?>[];
    for (final slot in [
      null,
      12,
      '8:00',
      '07:15',
      24,
      13,
      'noon',
      '25',
      '12:60',
      -1,
    ]) {
      for (final isConfirmed in [false, true]) {
        ours.add(
          await tools.log(
            'owsianka',
            grams: 250,
            macros: _macros,
            slot: slot,
            isConfirmed: isConfirmed,
          ),
        );
      }
    }
    ours.add(await tools.log('owsianka', macros: _macros));
    expect(plain(ours), theirs);
    expect(FoodLog(homes.ours).load().values.single, hasLength(3));
  });

  test('the server lists and runs the tools', () async {
    final homes = TwinHomes();
    final pipe = StreamChannelController<String>();
    final server = MealMcpServer(pipe.foreign, _toolsOf(homes));
    final answers = StreamIterator(pipe.local.stream);
    var id = 0;
    Future<Map<String, Object?>> ask(String method, Object params) async {
      pipe.local.sink.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': ++id,
          'method': method,
          'params': params,
        }),
      );
      expect(await answers.moveNext(), isTrue);
      final answer = jsonDecode(answers.current) as Map<String, Object?>;
      return answer['result']! as Map<String, Object?>;
    }

    await ask('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'test', 'version': '1'},
    });
    pipe.local.sink.add(
      jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
    );
    final tools = (await ask('tools/list', <String, Object?>{}))['tools'];
    expect(
      [for (final tool in tools! as List) (tool as Map)['name']],
      unorderedEquals([
        'get_status',
        'list_today',
        'get_averages',
        'get_slots',
        'log_meal',
      ]),
    );
    final logged = await ask('tools/call', {
      'name': 'log_meal',
      'arguments': {
        'description': 'owsianka',
        'slot': 12,
        'grams': null,
        'macros': {'kcal': 300},
        'confirm': true,
      },
    });
    expect(logged['structuredContent'], containsPair('applied', true));
    final wrong = await ask('tools/call', {
      'name': 'log_meal',
      'arguments': {'grams': 5},
    });
    expect(wrong['isError'], isTrue);
    final day = await ask('tools/call', {'name': 'list_today'});
    expect(day['structuredContent'], containsPair('count', 1));
    await pipe.local.sink.close();
    await server.done;
  });
}
