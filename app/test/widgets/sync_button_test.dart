import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/screens/meal_plans_screen.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/body_test_support.dart';

const _plan = {
  'title': 'Delio',
  'from': '2026-12-30',
  'to': '2026-12-30',
  'days': [
    {
      'day': '2026-12-30',
      'meals': [
        {
          'name': 'Lasagne',
          'kcal': 556,
          'protein_g': 29,
          'fat_g': 28,
          'carbs_g': 44,
        },
      ],
    },
  ],
  't': '2026-12-30T12:28:46+01:00',
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(MealPlanService.resetForTesting);

  testWidgets('a tap syncs, spins meanwhile and shows the plan that came', (
    tester,
  ) async {
    await MealPlanService.initForTesting(MemoryDocStore());
    final gate = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MealPlansScreen(
          today: DateTime(2026, 12, 30),
          onSync: () async {
            calls++;
            await gate.future;
            await MealPlanService.instance.applyMerged({'p': _plan});
            await SyncHealth.recordSuccess();
          },
        ),
      ),
    );
    expect(find.text('Wed 30.12'), findsNothing);

    await tester.tap(find.byIcon(Icons.sync));
    await tester.pump();
    expect(find.byType(AppProgress), findsOneWidget);
    // A second tap while it runs starts nothing.
    await tester.tap(find.byTooltip('Sync'), warnIfMissed: false);

    gate.complete();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Wed 30.12'), findsOneWidget);
    expect(find.byIcon(Icons.sync), findsOneWidget);
  });

  testWidgets('a failed sync shows the crossed-out cloud, a retry clears it', (
    tester,
  ) async {
    var fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: MealPlansScreen(
          onSync: () =>
              fail ? SyncHealth.recordFailure() : SyncHealth.recordSuccess(),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);

    fail = false;
    await tester.tap(find.byIcon(Icons.cloud_off));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.sync), findsOneWidget);
  });

  testWidgets('without onSync there is no button', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MealPlansScreen()));
    expect(find.byIcon(Icons.sync), findsNothing);
  });
}
