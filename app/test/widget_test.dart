import 'dart:io';

import 'package:diet_guard_app/services/document_store_io.dart';
import 'package:diet_guard_app/main.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/screens/log_meal_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'label_finders.dart';
import 'screens/log_meal_test_support.dart' show settleOpen;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('diet_guard_app_');
    LogStorageService.resetForTesting(store: FileDocumentStore(tempDir));
    FoodBankService.resetForTesting(store: FileDocumentStore(tempDir));
  });

  tearDown(() async {
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    await tempDir.delete(recursive: true);
  });

  testWidgets('app launches straight into the meal-logging screen', (
    tester,
  ) async {
    // LogMealScreen's initState does real dart:io file I/O; pumpAndSettle()
    // alone never lets that resolve (see log_meal_screen_test.dart).
    await tester.runAsync(() async {
      await tester.pumpWidget(const DietGuardApp());
      await settleOpen(tester);
    });

    expect(find.byType(LogMealScreen), findsOneWidget);
    expect(fieldByLabel('What did you eat?'), findsOneWidget);
  });
}
