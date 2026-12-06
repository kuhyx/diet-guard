// Regression for the kuchnia credential step of a sync tick.
//
// The error spool reported `sync.failed` with `RemoteSyncError: both primary
// and mirror backends failed during listDirectory ...` and `... during
// getFileText .../desktop/kuchnia.json`, top frame `_syncKuchniaCredential`.
// MirrorStore raises that only when the primary AND the mirror both fail one
// read. The faults here are injected into exactly that one step, so every
// earlier step of the tick still runs against healthy backends.

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/app_settings_service.dart';
import 'package:diet_guard_app/services/budget_history_service.dart';
import 'package:diet_guard_app/services/document_store_io.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/kuchnia_credential_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/sync_attempt.dart';
import 'package:diet_guard_app/services/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_secure_storage.dart';
import 'sync_service_test_support.dart';

/// Shared fault switches for both backends of one [MirrorStore].
class _Plan {
  /// Set when the manual food bank is pushed: the very next listings (one
  /// per backend) are the kuchnia step's, and they fail.
  bool listingsDownAfterManualBank = false;

  /// Makes the primary fail reads of the kuchnia credential file.
  bool kuchniaReadDownOnPrimary = false;

  /// Listings still to fail, one per backend.
  int listingFailures = 0;

  /// How many injected failures actually fired.
  int hits = 0;
}

/// Wraps one backend and injects the faults in [_plan].
class _FaultyBackend implements RemoteStore {
  _FaultyBackend(this._inner, this._plan, {required this.isPrimary});

  final RemoteStore _inner;
  final _Plan _plan;
  final bool isPrimary;

  @override
  Future<List<String>> listDirectory(String path) async {
    if (_plan.listingFailures > 0) {
      _plan.listingFailures--;
      _plan.hits++;
      throw RemoteSyncError('listDirectory $path unavailable');
    }
    return await _inner.listDirectory(path);
  }

  @override
  Future<String?> getFileText(String path) async {
    if (isPrimary &&
        _plan.kuchniaReadDownOnPrimary &&
        path.endsWith('desktop/kuchnia.json')) {
      _plan.hits++;
      throw RemoteSyncError('getFileText $path unavailable');
    }
    return await _inner.getFileText(path);
  }

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    await _inner.putFileText(path, text, message: message);
    if (isPrimary &&
        _plan.listingsDownAfterManualBank &&
        path.endsWith('food_bank_manual.json')) {
      _plan.listingFailures = 2;
    }
  }

  @override
  Future<void> deleteFile(String path, {String message = ''}) async {
    await _inner.deleteFile(path, message: message);
  }

  @override
  Future<bool> canAccessRemote() async => await _inner.canAccessRemote();

  @override
  void close() => _inner.close();
}

/// A mirror-backed store whose two backends both carry [_plan]'s faults.
MirrorStore _store(_Plan plan) {
  final primary = FakeGitHub(deviceDirs: const ['desktop']);
  final mirror = FakeGitHub(deviceDirs: const ['desktop']);
  return MirrorStore(
    primary: _FaultyBackend(primary.buildClient(), plan, isPrimary: true),
    mirror: _FaultyBackend(mirror.buildClient(), plan, isPrimary: false),
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    installFakeSecureStorage();
    tempDir = await Directory.systemTemp.createTemp('diet_guard_kuchnia_');
    LogStorageService.resetForTesting(store: FileDocumentStore(tempDir));
    FoodBankService.resetForTesting(store: FileDocumentStore(tempDir));
    await AppSettingsService.initForTesting(FileDocumentStore(tempDir));
    BudgetHistoryService.resetForTesting(store: FileDocumentStore(tempDir));
    // The kuchnia step only runs once the credential service is initialised.
    KuchniaCredentialService.resetForTesting(store: FileDocumentStore(tempDir));
    await LogStorageService.instance.logMeal('oatmeal', manualNutrition);
  });

  tearDown(() async {
    LogStorageService.resetForTesting();
    FoodBankService.resetForTesting();
    AppSettingsService.resetForTesting();
    BudgetHistoryService.resetForTesting();
    KuchniaCredentialService.resetForTesting();
    await tempDir.delete(recursive: true);
  });

  test(
    'a listDirectory outage at the kuchnia step does not fail the tick',
    () async {
      final plan = _Plan()..listingsDownAfterManualBank = true;
      var mealCount = -1;
      final landed = await attemptSync(() async {
        final merged = await runSync(_store(plan));
        mealCount = merged.values.expand((e) => e).length;
      });

      expect(plan.hits, 2, reason: 'both backends must fail the kuchnia step');
      expect(landed, isTrue);
      expect(mealCount, 1, reason: 'the tick still returns the merged log');
    },
  );

  test(
    'a getFileText outage on the kuchnia credential does not fail the tick',
    () async {
      final plan = _Plan()..kuchniaReadDownOnPrimary = true;
      var mealCount = -1;
      final landed = await attemptSync(() async {
        final merged = await runSync(_store(plan));
        mealCount = merged.values.expand((e) => e).length;
      });

      expect(plan.hits, greaterThan(0), reason: 'the primary read must fail');
      expect(landed, isTrue);
      expect(mealCount, 1, reason: 'the tick still returns the merged log');
    },
  );
}
