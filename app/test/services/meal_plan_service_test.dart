import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/services/sync_device_id.dart';
import 'package:diet_guard_app/services/sync_meal_plans.dart';
import 'package:diet_guard_app/services/sync_merge_meal_plans.dart';
import 'package:flutter_test/flutter_test.dart';

import 'body_test_support.dart';

const _dir = 'diet-guard-sync/devices-e2e';

Map<String, dynamic> _plan(String from, {String t = '2026-12-20T09:00:00Z'}) =>
    {'title': 'Plan $from', 'from': from, 'to': from, 'text': '# x', 't': t};

void main() {
  tearDown(MealPlanService.resetForTesting);

  test(
    'loads, lists newest first, hides tombstones, skips odd values',
    () async {
      final store = MemoryDocStore()
        ..documents[MealPlanService.documentName] = jsonEncode({
          'a': _plan('2026-11-01'),
          'b': _plan('2026-12-20'),
          'c': _plan('2026-12-20'),
          'gone': {'deleted': true, 't': '2026-12-20T09:00:00Z'},
          'odd': 3,
          'bare': <String, dynamic>{},
        });
      final svc = await MealPlanService.initForTesting(store);
      expect(svc.plans.keys, isNot(contains('odd')));
      final ids = [for (final p in svc.visible()) p.id];
      expect(ids, ['c', 'b', 'a', 'bare']);
      final bare = svc.visible().last;
      expect((bare.title, bare.from, bare.to, bare.text), ('bare', '', '', ''));
      expect(identical(await MealPlanService.init(), svc), isTrue);
    },
  );

  test('a corrupt, non-object or missing document reads empty', () async {
    for (final raw in ['{nope', '[1]', null]) {
      final store = MemoryDocStore();
      if (raw != null) store.documents[MealPlanService.documentName] = raw;
      final svc = await MealPlanService.initForTesting(store);
      expect(svc.plans, isEmpty);
    }
  });

  test('applyMerged writes only when something changed', () async {
    final store = MemoryDocStore();
    final svc = await MealPlanService.initForTesting(store);
    await svc.applyMerged({});
    expect(store.documents, isEmpty);
    await svc.applyMerged({'a': _plan('2026-12-20')});
    expect(
      store.documents[MealPlanService.documentName],
      contains('2026-12-20'),
    );
    MealPlanService.resetForTesting(store: store);
    expect(MealPlanService.isInitialized, isTrue);
  });

  test('wire round trip keeps plans, the stamp and tombstones', () {
    final log = mealPlansToLog({
      'a': _plan('2026-12-20'),
      'gone': {'deleted': true},
    });
    final back = logToMealPlans(
      parseRemoteMealPlans(encodeMealPlansForPush(log)),
    );
    expect(back['a']!['text'], '# x');
    expect(back['a']!['t'], '2026-12-20T09:00:00.000Z');
    expect(back['gone']!['deleted'], isTrue);
    expect(back['gone']!['t'], '1970-01-01T00:00:00.000Z');
    expect(() => parseRemoteMealPlans('[]'), throwsFormatException);
  });

  test('logToMealPlans skips crdt tombstones and non-map bodies', () {
    final hlc = Hlc.newTick('d', wallTimeMsOverride: 1);
    expect(
      logToMealPlans({
        'a': Record(
          id: 'a',
          fields: {
            'body': ({'x': 1}, hlc),
          },
          deleted: true,
        ),
        'b': Record(id: 'b', fields: {'body': ('text', hlc)}),
        'c': Record(id: 'c', fields: const {}),
      }),
      isEmpty,
    );
  });

  test('sync no-ops when the service is not initialised', () async {
    final remote = MemoryRemote();
    await syncMealPlans(remote, devicesDir: _dir);
    expect(remote.files, isEmpty);
  });

  test('sync takes a newer peer plan and pushes the merge', () async {
    await MealPlanService.initForTesting(MemoryDocStore());
    await MealPlanService.instance.applyMerged({
      'mine': _plan('2026-11-01'),
      'shared': _plan('2026-12-01'),
    });
    final peer = mealPlansToLog({
      'shared': {
        ..._plan('2026-12-01', t: '2026-12-21T09:00:00Z'),
        'title': 'New',
      },
      'pc': _plan('2026-12-20'),
    });
    final remote = MemoryRemote({
      '$_dir/pc-uuid/meal_plans.json': encodeMealPlansForPush(peer),
    });

    await syncMealPlans(remote, devicesDir: _dir);

    final plans = MealPlanService.instance.visible();
    expect([for (final p in plans) p.id], ['pc', 'shared', 'mine']);
    expect(plans[1].title, 'New');
    final pushed = remote.files['$_dir/$currentSyncDeviceId/meal_plans.json'];
    expect(logToMealPlans(parseRemoteMealPlans(pushed!)).keys.toSet(), {
      'mine',
      'shared',
      'pc',
    });
  });
}
