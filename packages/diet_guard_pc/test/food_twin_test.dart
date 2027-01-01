/// The food bank, the staples and the searches are those of Python.
library;

import 'dart:convert';

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/meal_plans.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/staples.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

List<Object?> _flat(Nutrition? n) =>
    n == null ? [] : [n.kcal, n.proteinG, n.carbsG, n.fatG, n.grams, n.source];

const _flatPy = '''
def flat(n): return [] if n is None else [n.kcal, n.protein_g, n.carbs_g, n.fat_g, n.grams, n.source]
''';

Nutrition _food(double kcal, {String source = 'manual', double grams = 250}) =>
    Nutrition(
      kcal: kcal,
      proteinG: 1.25,
      carbsG: 2.35,
      fatG: 0.45,
      grams: grams,
      source: source,
    );

const _names = ['Żurek', 'zurek z jajkiem', 'Banan ', 'kanapka z serem'];

void main() {
  test('remember, add by hand, look up, search', () {
    final twin = TwinHomes()
      ..python('''
from diet_guard import _foodbank as b, _foodbank_manual as m
from diet_guard._estimator import Nutrition
def food(kcal, source='manual', grams=250.0): return Nutrition(kcal, 1.25, 2.35, 0.45, grams, source)
for i, name in enumerate(['Żurek', 'zurek z jajkiem', 'Banan ', 'kanapka z serem']):
    for _ in range(i % 3 + 1): b.remember_food(name, food(100.25 * (i + 1)))
b.remember_food('nothing', food(0.0))
b.remember_food('guess', food(1.0, 'rough'))
m.add_manual_entry(' Zupa Dnia', {'desc': 'Zupa Dnia', 'kcal': 99.5, 'count': 0})
''');
    final bank = FoodBank(twin.ours);
    for (final (i, name) in _names.indexed) {
      for (var n = 0; n < i % 3 + 1; n++) {
        bank.remember(name, _food(100.25 * (i + 1)));
      }
    }
    bank
      ..remember('nothing', _food(0))
      ..remember('guess', _food(1, source: 'rough'))
      ..addManual(' Zupa Dnia', {
        'desc': 'Zupa Dnia',
        'kcal': 99.5,
        'count': 0,
      });
    twin
      ..expectSame('food_bank.json')
      ..expectSame('food_bank_manual.json');

    const queries = [
      '', 'zurek', 'żurek', 'banan', 'bannana', 'egg', 'slice', 'zupa', //
      'kanapka', 'xyz', 'ser', 'apples',
    ];
    final theirs = twin.python('''
$_flatPy
from diet_guard import _resolve as r, _foodbank_search as f, _portions as p
out = []
for q in json.loads(r\'\'\'${jsonEncode(queries)}\'\'\'):
    out.append([
        [[n, flat(x)] for n, x in f.search_foods(q)],
        [[n, flat(x)] for n, x in r.suggest_foods(q)],
        [[n, flat(x)] for n, x in p.suggest_staples(q, closest=True)],
        flat(f.lookup_food(q)), flat(p.staple_nutrition(q)),
    ])
print(json.dumps(out))
''');
    final lookup = NutritionLookup(twin.ours);
    Object? hits(List<FoodHit> found) => [
      for (final (name, food) in found) [name, _flat(food)],
    ];
    expect(
      plain([
        for (final q in queries)
          [
            hits(bank.search(q)),
            hits(lookup.suggest(q)),
            hits(suggestStaples(q, closest: true)),
            _flat(bank.lookup(q)),
            _flat(stapleFor(q)?.nutrition),
          ],
      ]),
      theirs,
    );
  });

  test('a rebuilt bank', () {
    final log = {
      '2026-12-31': [
        {
          'id': 'b',
          'time': '2026-12-31T12:00:00+01:00',
          'desc': 'Obiad',
          'kcal': 500.0,
          'source': 'meal',
          'components': [
            {'name': 'ryż', 'kcal': 200.0},
            3,
            {'name': 'kura', 'kcal': 300},
          ],
        },
        {
          'id': 'a',
          'time': '2026-12-31T12:00:00+01:00',
          'desc': 'ryż',
          'kcal': 210,
          'source': 'manual',
        },
        {
          'id': 'c',
          'time': '2026-12-31T13:00:00+01:00',
          'desc': 'x',
          'kcal': 1,
          'deleted': true,
        },
        {
          'id': 'd',
          'time': '2026-12-31T14:00:00+01:00',
          'desc': 'y',
          'kcal': 1,
          'source': 'unsure',
        },
      ],
    };
    final twin = TwinHomes()
      ..seed('log.json', log)
      ..python('''
from diet_guard import _foodbank_rebuild as r
r.rebuild_food_bank(json.load(open(os.environ['HOME'] + '/.local/share/diet_guard/log.json')))
''');
    final typed = <String, List<Entry>>{
      for (final day in (plain(log)! as Map<String, Object?>).entries)
        day.key: (day.value! as List<Object?>).cast<Entry>(),
    };
    FoodBank(twin.ours).rebuild(typed);
    twin.expectSame('food_bank.json');
  });

  test('a broken bank is moved aside, not lost', () {
    final twin = TwinHomes()..seed('food_bank.json', '{broken');
    expect(FoodBank(twin.ours).read(), isEmpty);
    expect(twin.ours.foodBank.existsSync(), isFalse);
    expect(
      twin.ours.foodBank.parent.listSync().single.path,
      endsWith('food_bank.json.corrupt-${kTwinNow.toInt()}'),
    );
  });

  test('typed numbers and Open Food Facts', () async {
    final twin = TwinHomes();
    final body = jsonEncode({
      'hits': [
        {
          'product_name': 'Baton z',
          'nutriments': {
            'energy-kcal_100g': '412.25',
            'proteins_100g': 7.25,
            'fat_100g': true,
          },
          'serving_quantity': '45',
        },
        {'nutriments': <String, Object?>{}},
        {
          'product_name': ' ',
          'nutriments': {'energy-kcal_100g': 0},
        },
      ],
    });
    final theirs = twin.python('''
$_flatPy
from diet_guard import _resolve as r, _estimator_off as o
class R:
    def raise_for_status(self): pass
    def json(self): return json.loads(r\'\'\'$body\'\'\')
class Q:
    RequestException = OSError
    get = staticmethod(lambda *a, **k: R())
o.requests = Q
M = r.ManualMacros
print(json.dumps([
  flat(r.resolve_nutrition('q', manual_macros=M(100.25, 1.15))),
  flat(r.resolve_nutrition('q', grams=150, manual_macros=M(100.25, 1.15, per_grams=100))),
  flat(r.resolve_nutrition('q', grams=75.0)), flat(r.resolve_nutrition('q')),
  flat(r.resolve_nutrition('egg', grams=33)),
  [[n, flat(x)] for n, x in r.lookup_candidates('q')],
]))
''');
    final lookup = NutritionLookup(
      twin.ours,
      client: MockClient(
        (_) async => http.Response(
          body,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    ManualMacros macros({double? per}) =>
        (kcal: 100.25, proteinG: 1.15, carbsG: 0, fatG: 0, perGrams: per);
    expect(
      plain([
        _flat(await lookup.resolve('q', macros: macros())),
        _flat(await lookup.resolve('q', grams: 150, macros: macros(per: 100))),
        _flat(await lookup.resolve('q', grams: 75)),
        _flat(await lookup.resolve('q')),
        _flat(await lookup.resolve('egg', grams: 33)),
        [
          for (final (name, food) in await lookup.candidates('q'))
            [name, _flat(food)],
        ],
      ]),
      theirs,
    );
    final offline = NutritionLookup(
      twin.ours,
      client: MockClient((_) async => http.Response('no', 503)),
    );
    expect(await offline.resolve('q'), isNull);
    expect(twin.warnings.single, contains('503'));
  });

  test('meal plans', () {
    final twin = TwinHomes()
      ..python('''
from diet_guard import _meal_plans as m
m.save_meal_plan('a', {'title': 'Tydzień', 'from': '2027-01-01', 'junk': 1, 'text': 'x'})
m.save_meal_plan('b', {'title': 'B', 'from': '2027-01-08'})
m.save_meal_plan('c', {'title': 'C', 'from': '2027-01-08'})
m.delete_meal_plan('b')
''');
    final plans = MealPlanStore(twin.ours)
      ..save('a', {
        'title': 'Tydzień',
        'from': '2027-01-01',
        'junk': 1,
        'text': 'x',
      })
      ..save('b', {'title': 'B', 'from': '2027-01-08'})
      ..save('c', {'title': 'C', 'from': '2027-01-08'});
    expect(plans.delete('b'), isTrue);
    expect(plans.delete('b'), isFalse);
    twin.expectSame('meal_plans.json');
    expect([for (final (id, _) in plans.visible()) id], ['c', 'a']);
  });
}
