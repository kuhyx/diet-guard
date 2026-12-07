// Per-test state and the tick driver for sync_both_backends_drop_test.dart,
// split out for the repo's 250-line cap.
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show AppErrors, AppErrorsConfig, ErrorQueue;
import 'package:diet_guard_app/services/app_settings_service.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/services/budget_history_service.dart';
import 'package:diet_guard_app/services/document_store_io.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/kuchnia_credential_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/sync_attempt.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:diet_guard_app/services/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_secure_storage.dart';
import 'sync_service_test_support.dart';

/// What MirrorStore says, unexplained, when both backends fail a read.
const bareMessage =
    'RemoteSyncError: both primary and mirror backends failed during';

/// What one attemptSync call did.
class Tick {
  int attempts = 0;
  bool landed = false;
  final List<String> errors = [];
}

/// The app state a tick needs, the error queue reports land in, and helpers.
class DropHarness {
  late Directory _tempDir;

  /// Where `AppErrors` files `sync.failed` reports.
  late ErrorQueue queue;

  Future<void> setUp() async {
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
    _tempDir = await Directory.systemTemp.createTemp('diet_guard_both_drop_');
    final store = FileDocumentStore(_tempDir);
    LogStorageService.resetForTesting(store: store);
    FoodBankService.resetForTesting(store: store);
    await AppSettingsService.initForTesting(store);
    BudgetHistoryService.resetForTesting(store: store);
    // Both steps under test no-op unless their service is initialised.
    await BodyService.initForTesting(store);
    await KuchniaCredentialService.initForTesting(store);
    await KuchniaCredentialService.instance.save('kuhy', 'secret');
    await LogStorageService.instance.logMeal('oatmeal', manualNutrition);
  }

  Future<void> tearDown() async {
    AppErrors.instance = null;
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    AppSettingsService.resetForTesting();
    BudgetHistoryService.resetForTesting();
    BodyService.resetForTesting();
    KuchniaCredentialService.resetForTesting();
    await _tempDir.delete(recursive: true);
  }

  /// One real tick through attemptSync, as the app runs it ([run] replaces
  /// runSync for a replay of an older build's step).
  Future<Tick> tick(RemoteStore store, {Future<void> Function()? run}) async {
    final tick = Tick();
    tick.landed = await attemptSync(() async {
      tick.attempts++;
      try {
        await (run ??
            () => runSync(store, stateStore: InMemorySyncStateStore()))();
      } on Object catch (error) {
        tick.errors.add('$error');
        rethrow;
      }
    }, retryDelay: Duration.zero);
    return tick;
  }

  /// Prints one greppable outcome line for the evidence log.
  ///
  /// [seen] lists errors a step raised but swallowed (from a `ReadSpy`).
  Future<void> say(String tag, Tick tick, {List<String>? seen}) async {
    final health = (await SyncHealth.read()).failureKind;
    String frame(List<String> stack) =>
        '${stack.where((f) => f.contains('diet_guard_app/')).firstOrNull}';
    final reports = [
      for (final e in queue.entries)
        '${e.kind}: ${e.error} @ ${frame(e.stack)}',
    ];
    print(
      '$tag: landed=${tick.landed} attempts=${tick.attempts} '
      'health=${health?.name ?? 'ok'} reports=$reports '
      'lastError=${tick.errors.lastOrNull}'
      '${seen == null ? '' : ' swallowed=$seen'}',
    );
  }

  /// Retried once, recorded as a failed tick (the banner), nothing filed.
  Future<void> expectOffline(Tick tick) async {
    expect(tick.landed, isFalse);
    expect(tick.attempts, 2, reason: 'a drop is retried exactly once');
    expect(
      tick.errors,
      everyElement(
        startsWith('RemoteSyncError: network error: both backends unreachable'),
      ),
    );
    expect(queue.entries, isEmpty, reason: 'being offline files nothing');
    expect((await SyncHealth.read()).failureKind, SyncFailureKind.failed);
  }

  /// Exactly the 1.0.204 report: `sync.failed`, the bare message for [op].
  void expectReported(String op) {
    expect(queue.entries.single.kind, 'sync.failed');
    expect(queue.entries.single.error, '$bareMessage $op');
  }
}
