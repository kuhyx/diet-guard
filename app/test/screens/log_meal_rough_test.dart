/// The check button without calories: a rough note, a known food, a typed 0,
/// and the question a repeated "nothing" gets.
library;

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/screens/log_meal_screen.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../label_finders.dart';
import 'log_meal_test_support.dart';

Nutrition _kcal(double kcal) => nutritionForPortion(
  kcal: kcal,
  proteinG: 0,
  carbsG: 0,
  fatG: 0,
  perGrams: 0,
  ateGrams: 100,
  source: 'manual',
);

void main() {
  late Future<void> Function() restore;

  setUp(() async => restore = await isolateLogScreenState());
  tearDown(() => restore());

  /// Opens the screen, types [desc] (and [kcal]) and taps the check.
  Future<void> check(WidgetTester tester, String desc, {String? kcal}) async {
    await tester.pumpWidget(const MaterialApp(home: LogMealScreen()));
    await settle(tester);
    await tester.enterText(find.byType(TextField).at(0), desc);
    if (kcal != null) {
      await tester.enterText(find.byType(TextField).at(2), kcal);
    }
    await settle(tester);
    await tester.tap(controlByLabel('Log meal'));
    await settle(tester);
  }

  Future<List<FoodEntry>> logged() => LogStorageService.instance.todayEntries();

  Future<void> seedNothing(int times) async {
    for (var i = 0; i < times; i++) {
      await LogStorageService.instance.logMeal('nothing', _kcal(0));
    }
  }

  testWidgets('blank kcal logs a rough note that is not banked', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await check(tester, 'some chicken and potatoes');
      final entry = (await logged()).single;
      expect((entry.source, entry.kcal), ('rough', 0));
      expect(entry.slotMinute, 480, reason: 'the note takes its slot at once');
      expect(await FoodBankService.instance.search('chicken'), isEmpty);
    });
  });

  testWidgets('a typed 0 is a real 0', (tester) async {
    await tester.runAsync(() async {
      await check(tester, 'water', kcal: '0');
      expect((await logged()).single.source, 'manual');
    });
  });

  testWidgets('blank kcal takes the numbers of a food with that name', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await check(tester, 'Oats', kcal: '300');
      await check(tester, 'oats');
      expect((await logged()).map((e) => e.kcal), [300, 300]);
    });
  });

  testWidgets('a first "nothing" is logged without a question', (tester) async {
    await tester.runAsync(() async {
      await check(tester, 'nothing');
      expect(find.byType(AlertDialog), findsNothing);
      expect((await logged()).single.source, 'manual');
    });
  });

  for (final (label, source) in [
    ('Did not eat', 'skipped'),
    ('Ate, not sure what', 'unsure'),
  ]) {
    testWidgets('a repeated "nothing" asks: $label', (tester) async {
      await tester.runAsync(() async {
        await seedNothing(2);
        await check(tester, 'nothing');
        expect(await logged(), hasLength(2), reason: 'it waits for an answer');
        await tester.tap(controlByLabel(label));
        await settle(tester);
        expect((await logged()).last.source, source);
      });
    });
  }

  testWidgets('dismissing the question logs nothing and keeps the text', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await seedNothing(2);
      await check(tester, 'nothing');
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      expect(await logged(), hasLength(2));
      expect(find.text('nothing'), findsWidgets);
    });
  });
}
