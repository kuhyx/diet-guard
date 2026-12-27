/// What a tick says when it knows less, or when a meal is only near.
library;

import 'dart:io';

import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/services/app_settings_service.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/services/budget_history_service.dart';
import 'package:diet_guard_app/services/document_store_io.dart';
import 'package:diet_guard_app/services/due_slot_check.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/kuchnia_credential_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/services/meal_schedule_service.dart';
import 'package:diet_guard_app/services/notification_backend_io.dart';
import 'package:diet_guard_app/services/notification_service.dart';
import 'package:diet_guard_app/services/sync_device_id.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../e2e_github_header.dart';
import '../fake_notifications.dart';
import '../fake_secure_storage.dart';

const _meal = Nutrition(
  kcal: 200,
  proteinG: 10,
  carbsG: 20,
  fatG: 5,
  grams: 100,
  source: 'manual',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late List<MethodCall> log;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('diet_guard_hold_');
    final store = FileDocumentStore(dir);
    LogStorageService.resetForTesting(store: store);
    FoodBankService.resetForTesting(store: store);
    AppSettingsService.resetForTesting(store: store);
    BudgetHistoryService.resetForTesting(store: store);
    MealScheduleService.resetForTesting(store: store);
    BodyService.resetForTesting(store: store);
    MealPlanService.resetForTesting(store: store);
    KuchniaCredentialService.resetForTesting(store: store);
    SharedPreferences.setMockInitialValues({
      'sync.owner': 'o',
      'sync.repo': 'r',
    });
    installFakeSecureStorage(initial: {'sync.token': 't'});
    log = installFakeAndroidNotifications();
    NotificationService.resetForTesting(
      backend: LocalNotificationsBackend(FlutterLocalNotificationsPlugin()),
    );
  });

  tearDown(() async {
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    AppSettingsService.resetForTesting();
    BudgetHistoryService.resetForTesting();
    MealScheduleService.resetForTesting();
    BodyService.resetForTesting();
    MealPlanService.resetForTesting();
    KuchniaCredentialService.resetForTesting();
    NotificationService.resetForTesting();
    resetSyncDeviceIdForTest(); // the tick's sync mints one
    await dir.delete(recursive: true);
  });

  // The repo itself answers (three path segments); every file in it is absent.
  final online = e2eMock((req) async {
    final found = req.method == 'PUT' || req.url.pathSegments.length == 3;
    return found ? http.Response('{}', 200) : http.Response('', 404);
  });
  final offline = e2eMock((_) async => throw const SocketException('offline'));

  /// One tick at [hour]:[minute]; returns id -> title of what it posted.
  Future<Map<int, String>> tick(
    int hour,
    int minute, {
    bool synced = true,
    bool pull = true,
  }) async {
    log.clear();
    await checkAndNotify(
      now: DateTime(2026, 1, 1, hour, minute),
      httpClient: synced ? online : offline,
      pullWhenDue: pull,
    );
    return {
      for (final call in log)
        if (call.method == 'show')
          (call.arguments as Map)['id'] as int:
              (call.arguments as Map)['title'] as String,
    };
  }

  Set<Object?> cancelled() => {
    for (final call in log)
      if (call.method == 'cancel') (call.arguments as Map)['id'],
  };

  Future<void> eat(int slot) =>
      LogStorageService.instance.logMeal('meal', _meal, slotMinute: slot);

  test('a failed sync gives a slot 30 min before it nags', () async {
    // 08:00 may be logged on the PC; this phone cannot know.
    expect(await tick(8, 29, synced: false), isEmpty);
    expect(await tick(8, 30, synced: false), {480: '08:00'});
  });

  test('a failed sync leaves the reminder already showing', () async {
    expect(await tick(8, 5), {480: '08:00'});
    expect(await tick(8, 20, synced: false), isEmpty);
    expect(cancelled(), isEmpty);
  });

  test('reminds before a slot, and the same id turns overdue', () async {
    await eat(480);
    expect(await tick(11, 40), {720: '\u23F3 12:00'});
    expect(await tick(12, 1), {720: '12:00'});
    expect(cancelled(), isEmpty);
  });

  test('no early reminder from a stale log or right after a log', () async {
    await eat(480);
    expect(await tick(11, 40, synced: false), isEmpty);
    expect(await tick(11, 40, pull: false), isEmpty);
  });

  test('a meal logged early takes the early reminder down', () async {
    await eat(480);
    await tick(11, 40);
    await tick(11, 41, pull: false);
    expect(cancelled(), isEmpty); // some other write: still not eaten
    await eat(720);
    expect(await tick(11, 42, pull: false), isEmpty);
    expect(cancelled(), {720});
  });
}
