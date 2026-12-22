import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/site/meal_lock_demo.dart';
import 'package:diet_guard_app/site/staples.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../services/body_test_support.dart';

void main() {
  setUp(() {
    LogStorageService.resetForTesting(store: MemoryDocStore());
    FoodBankService.resetForTesting(store: MemoryDocStore());
  });
  tearDown(() {
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
  });

  test('a staple is offered as one piece', () {
    final apple = searchStaples('appl').single.nutrition;
    expect(apple.grams, 182);
    expect(apple.kcal, closeTo(94.6, 0.1));
  });

  testWidgets('two meals open the lock; an empty one does not', (tester) async {
    var unlocked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MealLockDemo(onUnlock: () => unlocked++)),
      ),
    );
    await tester.pumpAndSettle();
    final ok = find.byType(FilledButton);
    Future<void> log(String query, String name) async {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      await tester.ensureVisible(ok);
      await tester.tap(ok);
      await tester.pumpAndSettle();
    }

    await tester.tap(ok);
    await tester.pump();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    await log('appl', 'apple');
    expect(unlocked, 0);
    expect(find.textContaining('2/2'), findsOneWidget);
    await log('bana', 'banana');
    expect(unlocked, 1);
  });
}
