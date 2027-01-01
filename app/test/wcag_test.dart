// Every screen holds WCAG 2.2 AAA, with data and empty.

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:diet_guard/models/food_bank_record.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_app/screens/body_screen.dart';
import 'package:diet_guard_app/screens/calendar_screen.dart';
import 'package:diet_guard_app/screens/edit_entry_screen.dart';
import 'package:diet_guard_app/screens/food_bank_screen.dart';
import 'package:diet_guard_app/screens/github_mirror_screen.dart';
import 'package:diet_guard_app/screens/history_screen.dart';
import 'package:diet_guard_app/screens/log_meal_screen.dart';
import 'package:diet_guard_app/screens/meal_plans_screen.dart';
import 'package:diet_guard_app/screens/settings_screen.dart';
import 'package:diet_guard_app/services/app_settings_service.dart';
import 'package:diet_guard_app/services/budget_history_service.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/services/meal_schedule_service.dart';
import 'package:diet_guard_app/widgets/pickers/pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_secure_storage.dart';
import 'screens/body_screen_support.dart';
import 'services/body_test_support.dart';

const _porridge = Nutrition(
  kcal: 350,
  proteinG: 12,
  carbsG: 50,
  fatG: 8,
  grams: 300,
  source: 'manual',
);

void main() {
  late MemoryDocStore store;

  setUp(() async {
    store = MemoryDocStore();
    FoodBankService.resetForTesting(store: store);
    BudgetHistoryService.resetForTesting(store: store);
    await setUpBodyServices(store);
    await MealScheduleService.initForTesting(store);
    await MealPlanService.initForTesting(store);
    installFakeSecureStorage();
  });

  tearDown(() {
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    AppSettingsService.resetForTesting();
    BudgetHistoryService.resetForTesting();
    MealScheduleService.resetForTesting();
    MealPlanService.resetForTesting();
  });

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      MaterialApp(
        // The debug banner is not in a release, and lies over the top right.
        debugShowCheckedModeBanner: false,
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        home: screen,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> seed() async {
    await LogStorageService.instance.logMeal('porridge', _porridge);
    await FoodBankService.instance.addManualEntry(
      const FoodBankRecord(
        desc: 'Manual oat',
        kcal: 370,
        proteinG: 13,
        carbsG: 66,
        fatG: 7,
        grams: 100,
        count: 0,
      ),
    );
  }

  final screens = <String, Widget Function()>{
    'log meal': LogMealScreen.new,
    'history': HistoryScreen.new,
    'calendar': CalendarScreen.new,
    'settings': SettingsScreen.new,
    'food bank': FoodBankScreen.new,
    'meal plans': MealPlansScreen.new,
    'GitHub mirror': GitHubMirrorScreen.new,
  };
  for (final MapEntry(key: name, value: build) in screens.entries) {
    testWidgets('$name holds WCAG AAA with no data', (tester) async {
      await show(tester, build());
      await expectWcagAaa(tester);
    });
    testWidgets('$name holds WCAG AAA with a meal', (tester) async {
      await seed();
      await show(tester, build());
      await expectWcagAaa(tester);
    });
  }

  testWidgets('editing a meal holds WCAG AAA, also when refused', (
    tester,
  ) async {
    final entry = await LogStorageService.instance.logMeal(
      'porridge',
      _porridge,
    );
    await show(tester, EditEntryScreen(entry: entry));
    await expectWcagAaa(tester);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.byIcon(Icons.check).first);
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  testWidgets('a meal plan, its day and its text hold WCAG AAA', (
    tester,
  ) async {
    const meal = {
      'name': 'Skyr',
      'kcal': 200,
      'protein_g': 10,
      'fat_g': 2,
      'carbs_g': 30,
    };
    await MealPlanService.instance.applyMerged({
      'new': {
        'title': 'Delio',
        'from': '2026-12-19',
        'days': [
          {
            'day': '2026-12-19',
            'meals': [meal],
          },
          {
            'day': '2026-12-21',
            'meals': [meal],
          },
        ],
      },
      'text': {
        'title': 'Free text',
        'from': '2026-11-01',
        'text': '# Monday\n\nEat well.\n\n| Meal | kcal |\n| Skyr | 200 |',
      },
    });
    await show(tester, MealPlansScreen(today: DateTime(2026, 12, 20)));
    await expectWcagAaa(tester);
    await tester.tap(find.byIcon(Icons.history));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    for (final title in ['Mon 21.12', 'Free text']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the date, range and time dialogs hold WCAG AAA', (tester) async {
    final day = DateTime(2026, 12, 20);
    await show(tester, const Scaffold(appBar: null, body: SizedBox.expand()));
    final context = tester.element(find.byType(Scaffold));
    for (final open in <Future<Object?> Function()>[
      () => pickDate(
        context: context,
        initialDate: day,
        firstDate: DateTime(2026),
        lastDate: DateTime(2027),
      ),
      () => pickDateRange(
        context: context,
        firstDate: DateTime(2026),
        lastDate: DateTime(2027),
      ),
      () => pickTime(
        context: context,
        initialTime: const TimeOfDay(hour: 8, minute: 0),
      ),
    ]) {
      unawaited(open());
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the sheets and dialogs of the lists hold WCAG AAA', (
    tester,
  ) async {
    await seed();
    await show(tester, const FoodBankScreen());
    for (final opener in [
      find.byIcon(Icons.filter_list),
      find.byIcon(Icons.add),
      find.text('Manual oat'),
    ]) {
      await tester.tap(opener.first);
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await show(tester, const SizedBox());
    await show(tester, const HistoryScreen());
    await tester.tap(find.byIcon(Icons.filter_list).first);
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  for (final seeded in [false, true]) {
    testWidgets('body tiles and sheets hold WCAG AAA (seeded: $seeded)', (
      tester,
    ) async {
      if (seeded) await seedPerson(store);
      // pumpBody has no theme of its own; audit with the app's.
      tester.view.physicalSize = const Size(1200, 12000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await show(tester, const BodyScreen());
      await expectWcagAaa(tester);
      for (final title in tileTitles(tester)) {
        await openTile(tester, title);
        await expectWcagAaa(tester);
        await closeSheet(tester);
      }
    });
  }
}
