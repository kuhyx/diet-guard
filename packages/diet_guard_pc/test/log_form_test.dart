/// The flows of the log tab: when the lock opens, and when it must not.
library;

import 'dart:async';
import 'dart:io';

import 'package:diet_guard/models/kuchnia_dish.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate/log_form.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const Nutrition _soup = Nutrition(
  kcal: 300,
  proteinG: 10,
  carbsG: 30,
  fatG: 12,
  grams: 400,
  source: 'claude',
);

KuchniaDish _dish(String name, int priority) => KuchniaDish(
  name: name,
  kcal: 400,
  proteinG: 20,
  carbsG: 40,
  fatG: 15,
  grams: 350,
  priority: priority,
  slotLabel: 'meal $priority',
);

class _Lookup extends NutritionLookup {
  new(super.home);

  Completer<List<FoodHit>> answer = Completer();

  @override
  Future<List<FoodHit>> candidates(String description, {double? grams}) =>
      answer.future;
}

class _Catering extends Kuchnia {
  new(super.home);

  Delivery delivery = (dishes: const [], reason: null);

  @override
  Future<Delivery> refresh(DateTime day) async => delivery;

  @override
  Future<Delivery> refreshOnce(DateTime day) async => delivery;
}

/// One form over an empty home at 15:45, with everything around it faked.
class _Bench {
  new _(this.twins, this.form, this.lookup, this.catering);

  static Future<_Bench> open({
    bool isDemo = false,
    AskClaude? askClaude,
    Future<String?> Function()? pull,
  }) async {
    final twins = TwinHomes();
    final gate = GateCheck(
      twins.ours,
      holdCovers: (_) => false,
      isDayOff: (_) async => false,
    );
    final lookup = _Lookup(twins.ours);
    final catering = _Catering(twins.ours);
    late final _Bench bench;
    final form = LogForm(
      gate,
      pending: await gate.dueSlots(),
      lookup: lookup,
      kuchnia: catering,
      pull: pull ?? () async => null,
      askClaude: askClaude ?? (_) async => throw StateError('not asked'),
      close: () => bench.closed++,
      isDemo: isDemo,
      unlockDelay: Duration.zero,
      claudeLimit: const Duration(milliseconds: 50),
    );
    addTearDown(form.dispose);
    expect(form.pending.length, greaterThan(1));
    return bench = _Bench._(twins, form, lookup, catering);
  }

  final TwinHomes twins;
  final LogForm form;
  final _Lookup lookup;
  final _Catering catering;
  int closed = 0;

  File get logFile =>
      File('${twins.ours.home}/.local/share/diet_guard/food_log.json');

  List<Entry> get meals => [
    for (final day in FoodLog(twins.ours).load().values) ...day,
  ];

  void type(String name, [String kcal = '100']) => form
    ..typed(.desc, name)
    ..typed(.kcal, kcal);

  void log(String name) {
    type(name);
    form.submit();
  }

  /// Another device logs the slots [owed].
  void logElsewhere(Iterable<int> owed) {
    for (final slot in owed) {
      FoodLog(twins.ours).logMeal('phone meal', _soup, slot: slot);
    }
  }

  Future<void> settle() => pumpEventQueue();
}

void main() {
  test(
    'the lock opens once, after the last owed meal and not before',
    () async {
      final bench = await _Bench.open();
      final owed = [...bench.form.pending];
      for (final slot in owed) {
        await bench.settle();
        expect(bench.closed, 0);
        bench.log('meal $slot');
      }
      bench.log('one more');
      await bench.settle();
      expect(bench.closed, 1);
      expect([
        for (final meal in bench.meals) meal['slot'],
      ], hasLength(owed.length));
      expect(await bench.form.gate.dueSlots(), isEmpty);
    },
  );

  test('the demo logs no slot and touches no network', () async {
    var pulls = 0;
    final bench = await _Bench.open(
      isDemo: true,
      pull: () async {
        pulls++;
        return null;
      },
    );
    final owed = [...bench.form.pending];
    await bench.form.sync();
    await bench.form.pullQuietly();
    await bench.form.loadDelivery();
    await bench.form.fillAll();
    expect(pulls, 0);
    for (final slot in owed) {
      bench.log('meal $slot');
    }
    await bench.settle();
    expect(bench.closed, 1);
    expect(await bench.form.gate.dueSlots(), owed);
  });

  test('a log that cannot be written keeps the lock shut', () async {
    final bench = await _Bench.open();
    Directory(bench.logFile.path).createSync(recursive: true);
    final owed = [...bench.form.pending];
    for (final _ in owed) {
      bench.log('meal');
    }
    await bench.settle();
    expect(bench.form.pending, owed);
    expect(bench.form.isError, isTrue);
    expect(bench.closed, 0);
    // The disk is back: the same form still works.
    Directory(bench.logFile.path).deleteSync(recursive: true);
    for (final _ in owed) {
      bench.log('meal');
    }
    await bench.settle();
    expect(bench.closed, 1);
  });

  test('a food bank that cannot be written does not hold the lock', () async {
    final bench = await _Bench.open();
    final folder = bench.logFile.parent..createSync(recursive: true);
    Directory('${folder.path}/food_bank.json').createSync();
    for (final _ in [...bench.form.pending]) {
      bench.log('meal');
    }
    await bench.settle();
    expect(bench.twins.warnings, contains(contains('food bank')));
    expect(bench.closed, 1);
  });

  test('a late lookup counts only for the meal it was asked for', () async {
    final bench = await _Bench.open();
    final owed = [...bench.form.pending];
    bench.lookup.bank.remember('soup', _soup);
    bench.form
      ..typed(.desc, 'soup')
      ..submit()
      ..typed(.desc, 'bread');
    bench.lookup.answer.complete([('soup', _soup)]);
    await bench.settle();
    expect(bench.form.fields.text(.kcal), isEmpty);

    bench.lookup.answer = Completer()..complete([('soup', _soup)]);
    bench.form
      ..typed(.desc, 'soup')
      ..submit();
    await bench.settle();
    expect(bench.form.fields.current?.kcal, 300);
    expect(bench.form.pending, owed);
  });

  test('a late Claude answer does not pay for the next meal', () async {
    final answer = Completer<FoodHit>();
    final bench = await _Bench.open(askClaude: (_) => answer.future);
    bench.form.typed(.desc, 'soup');
    final asked = bench.form.claude();
    bench.log('typed by hand');
    final left = [...bench.form.pending];
    answer.complete(('Soup', _soup));
    await asked;
    expect(bench.form.pending, left);
    expect(bench.meals.map((meal) => meal['desc']), ['typed by hand']);
  });

  test('Claude logs the meal; silent or broken, it logs nothing', () async {
    final answers = <Future<FoodHit>>[
      Completer<FoodHit>().future,
      Future.error(StateError('no login'))..ignore(),
      Future.syncValue(('Soup', _soup)),
    ];
    final bench = await _Bench.open(askClaude: (_) => answers.removeAt(0));
    final owed = bench.form.pending.length;
    bench.form.typed(.desc, 'soup');
    await bench.form.claude();
    await bench.form.claude();
    expect(bench.form.pending, hasLength(owed));
    expect(bench.meals, isEmpty);
    await bench.form.claude();
    expect(bench.form.pending, hasLength(owed - 1));
    expect(bench.meals.single['desc'], 'Soup');
  });

  test('meals of another device pay, all of them open the lock', () async {
    final bench = await _Bench.open();
    final owed = [...bench.form.pending];
    await bench.form.sync();
    expect(bench.form.pending, owed);

    bench.logElsewhere(owed.take(1));
    expect(await bench.form.isCovered(), isFalse);
    await bench.form.sync();
    expect(bench.form.pending, owed.skip(1));
    await bench.settle();
    expect(bench.closed, 0);

    bench.logElsewhere(owed.skip(1));
    expect(await bench.form.isCovered(), isTrue);
    await bench.form.reconcile();
    await bench.settle();
    expect(bench.closed, 1);
  });

  test('a pull that fails or throws changes nothing', () async {
    for (final pull in <Future<String?> Function()>[
      () async => 'offline',
      () async => throw const SocketException('offline'),
    ]) {
      final bench = await _Bench.open(pull: pull);
      final owed = [...bench.form.pending];
      await bench.form.sync();
      await bench.form.pullQuietly();
      await bench.settle();
      expect(bench.form.isError, isTrue);
      expect(bench.form.pending, owed);
      expect(bench.closed, 0);
    }
  });

  test('the whole delivery is logged by the second click', () async {
    final bench = await _Bench.open();
    final owed = [...bench.form.pending];
    bench.catering.delivery = (
      dishes: [for (var at = 1; at <= 5; at++) _dish('dish $at', at)],
      reason: null,
    );
    await bench.form.fillAll();
    expect(bench.meals, isEmpty);
    expect(bench.form.pending, owed);
    await bench.form.fillAll();
    await bench.settle();
    expect(bench.meals, isNotEmpty);
    expect(bench.form.pending, isEmpty);
    expect(bench.closed, 1);
  });

  test(
    'a delivery that fails by itself is silent, asked for it is not',
    () async {
      final bench = await _Bench.open();
      bench.catering.delivery = (dishes: const [], reason: 'no login');
      await bench.form.autoloadDelivery();
      expect(bench.form.status, isEmpty);
      await bench.form.loadDelivery();
      expect(bench.form.isError, isTrue);
    },
  );
}
