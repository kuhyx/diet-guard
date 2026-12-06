// Regression for `sync.failed: FirebaseSyncError: network error writing
// diet-guard-sync/devices-e2e/<uuid>/budget.json: Software caused connection
// abort`, top frame `_syncBudget`. One dropped PUT must not fail the tick.

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show AppErrors, AppErrorsConfig, ErrorQueue;
import 'package:diet_guard_app/services/app_settings_service.dart';
import 'package:diet_guard_app/services/budget_history_service.dart';
import 'package:diet_guard_app/services/document_store_io.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/sync_attempt.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:diet_guard_app/services/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_secure_storage.dart';
import 'sync_service_test_support.dart';

const _budgetPath = 'diet-guard-sync/devices-e2e/phone/budget.json';

/// Fails the first [failures] budget PUTs the way the real client words a
/// dropped connection (or with [message] when given).
class _DroppingStore implements RemoteStore {
  _DroppingStore(this._inner, this.failures, {this.message});

  final RemoteStore _inner;
  int failures;
  final String? message;
  int budgetPuts = 0;

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    if (path.endsWith('/budget.json')) {
      budgetPuts++;
      if (failures > 0) {
        failures--;
        throw FirebaseSyncError(
          this.message ??
              'network error writing $path: Software caused connection abort',
        );
      }
    }
    await _inner.putFileText(path, text, message: message);
  }

  @override
  Future<List<String>> listDirectory(String path) => _inner.listDirectory(path);

  @override
  Future<String?> getFileText(String path) => _inner.getFileText(path);

  @override
  Future<void> deleteFile(String path, {String message = ''}) =>
      _inner.deleteFile(path, message: message);

  @override
  Future<bool> canAccessRemote() => _inner.canAccessRemote();

  @override
  void close() => _inner.close();
}

void main() {
  late Directory tempDir;
  late ErrorQueue queue;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    installFakeSecureStorage();
    queue = await ErrorQueue.open(await SharedPreferences.getInstance());
    AppErrors.instance = AppErrors.forTest(
      const AppErrorsConfig(
        app: 'diet-guard',
        repo: 'kuhyx/diet-guard',
        package: 'diet_guard_app',
      ),
      queue,
    );
    tempDir = await Directory.systemTemp.createTemp('diet_guard_drop_');
    LogStorageService.resetForTesting(store: FileDocumentStore(tempDir));
    FoodBankService.resetForTesting(store: FileDocumentStore(tempDir));
    await AppSettingsService.initForTesting(FileDocumentStore(tempDir));
    BudgetHistoryService.resetForTesting(store: FileDocumentStore(tempDir));
    await AppSettingsService.instance.saveDailyKcalGoal(2100);
  });

  tearDown(() async {
    AppErrors.instance = null;
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    AppSettingsService.resetForTesting();
    BudgetHistoryService.resetForTesting();
    await tempDir.delete(recursive: true);
  });

  test('one dropped budget write is retried and lands quietly', () async {
    final fake = FakeGitHub();
    final store = _DroppingStore(fake.buildClient(), 1);
    final landed = await attemptSync(
      () async => await runSync(store),
      retryDelay: Duration.zero,
    );

    expect(landed, isTrue);
    expect(store.budgetPuts, 2);
    expect(fake.putsByPath.containsKey(_budgetPath), isTrue);
    expect(queue.entries, isEmpty);
    expect((await SyncHealth.read()).failureKind, isNull);
  });

  test('a persistent drop shows the banner but files nothing', () async {
    final store = _DroppingStore(FakeGitHub().buildClient(), 99);
    final landed = await attemptSync(
      () async => await runSync(store),
      retryDelay: Duration.zero,
    );

    expect(landed, isFalse);
    expect((await SyncHealth.read()).failureKind, SyncFailureKind.failed);
    expect(queue.entries, isEmpty);
  });

  test('a non-network write error is still filed exactly once', () async {
    final store = _DroppingStore(
      FakeGitHub().buildClient(),
      99,
      message: 'HTTP 401 writing budget.json',
    );
    final landed = await attemptSync(
      () async => await runSync(store),
      retryDelay: Duration.zero,
    );

    expect(landed, isFalse);
    expect(store.budgetPuts, 1, reason: 'not retried');
    expect(queue.entries.single.kind, 'sync.failed');
  });
}
