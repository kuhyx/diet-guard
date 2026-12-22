import 'dart:io';

import 'package:diet_guard_app/models/local_time.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/services/document_store_io.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/site/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('diet_guard_site_');
    LogStorageService.resetForTesting(store: FileDocumentStore(dir));
    FoodBankService.resetForTesting(store: FileDocumentStore(dir));
    BodyService.resetForTesting(store: FileDocumentStore(dir));
  });
  tearDown(() async {
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    BodyService.resetForTesting();
    await dir.delete(recursive: true);
  });

  final noon = DateTime(2030, 3, 15, 12, 30);

  test('fills past days and the elapsed slots of today', () async {
    await seedSampleData(now: noon);
    final log = await LogStorageService.instance.readLog();
    expect(log, hasLength(sampleDays + 1));
    final today = log[localDateKey(noon)]!;
    final full = log[localDateKey(DateTime(2030, 3, 14))]!;
    expect(today.length, inExclusiveRange(0, full.length));
  });

  test('an evening visit still finds meals eaten today', () async {
    final night = DateTime(2030, 3, 15, 23, 30);
    await seedSampleData(now: night);
    final log = await LogStorageService.instance.readLog();
    final full = log[localDateKey(DateTime(2030, 3, 14))]!;
    expect(log[localDateKey(night)], hasLength(full.length - 1));
  });

  test('leaves a log that holds anything alone', () async {
    await LogStorageService.instance.logMeal(
      'Toast',
      const Nutrition(
        kcal: 100,
        proteinG: 1,
        carbsG: 1,
        fatG: 1,
        grams: 50,
        source: 'manual',
      ),
    );
    await seedSampleData(now: noon);
    expect(await LogStorageService.instance.readLog(), hasLength(1));
  });
}
