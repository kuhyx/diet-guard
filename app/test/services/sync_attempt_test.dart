import 'package:crdt_sync/crdt_sync.dart' show FirebaseSyncError;
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show AppErrors, AppErrorsConfig, ErrorQueue;
import 'package:diet_guard_app/services/sync_attempt.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _config = AppErrorsConfig(
  app: 'diet-guard',
  repo: 'kuhyx/diet-guard',
  package: 'diet_guard_app',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ErrorQueue queue;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    queue = await ErrorQueue.open(await SharedPreferences.getInstance());
    AppErrors.instance = AppErrors.forTest(_config, queue);
  });

  tearDown(() => AppErrors.instance = null);

  test('a sync that lands records success and reports nothing', () async {
    expect(await attemptSync(() async {}), isTrue);
    final status = await SyncHealth.read();
    expect(status.lastSuccess, isNotNull);
    expect(status.failureKind, isNull);
    expect(queue.entries, isEmpty);
  });

  test('a failed sync records the failure and files its cause', () async {
    final ok = await attemptSync(() async => throw StateError('locked'));
    expect(ok, isFalse);
    final status = await SyncHealth.read();
    expect(status.failureKind, SyncFailureKind.failed);
    final entry = queue.entries.single;
    expect(entry.kind, 'sync.failed');
    expect(entry.error, contains('locked'));
  });

  test('without installed reporting a failure is still recorded', () async {
    AppErrors.instance = null;
    expect(await attemptSync(() async => throw StateError('x')), isFalse);
    expect((await SyncHealth.read()).failureKind, SyncFailureKind.failed);
  });

  test('a later success clears the failure (the banner goes away)', () async {
    await attemptSync(() async => throw StateError('offline'));
    await attemptSync(() async {});
    final status = await SyncHealth.read();
    expect(status.failureKind, isNull);
    expect(status.message, isNull);
  });

  group('a dropped connection', () {
    final drop = FirebaseSyncError(
      'network error writing diet-guard-sync/devices-e2e/x/budget.json: '
      'Software caused connection abort',
    );

    test('is retried once; a landed retry records success quietly', () async {
      var calls = 0;
      final ok = await attemptSync(() async {
        if (++calls == 1) throw drop;
      }, retryDelay: Duration.zero);
      expect(ok, isTrue);
      expect(calls, 2);
      final status = await SyncHealth.read();
      expect(status.lastSuccess, isNotNull);
      expect(status.failureKind, isNull);
      expect(queue.entries, isEmpty);
    });

    test('that persists is recorded but not filed as a bug', () async {
      var calls = 0;
      final ok = await attemptSync(() async {
        calls++;
        throw drop;
      }, retryDelay: Duration.zero);
      expect(ok, isFalse);
      expect(calls, 2, reason: 'one retry, no more');
      expect((await SyncHealth.read()).failureKind, SyncFailureKind.failed);
      expect(queue.entries, isEmpty);
    });

    test(
      'prints the retry and the offline failure (logcat in release)',
      () async {
        final printed = <String>[];
        final saved = debugPrint;
        debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
        addTearDown(() => debugPrint = saved);
        await attemptSync(() async => throw drop, retryDelay: Duration.zero);
        expect(printed, hasLength(2));
        expect(printed[0], startsWith('diet_guard sync dropped, retrying: '));
        expect(printed[0], contains('Software caused connection abort'));
        expect(printed[1], startsWith('diet_guard sync failed (offline): '));
      },
    );

    test('then a real error on the retry is still filed', () async {
      var calls = 0;
      final ok = await attemptSync(() async {
        if (++calls == 1) throw drop;
        throw StateError('locked');
      }, retryDelay: Duration.zero);
      expect(ok, isFalse);
      expect(queue.entries.single.error, contains('locked'));
    });
  });

  test('a non-network sync error is attempted once and filed', () async {
    var calls = 0;
    final ok = await attemptSync(() async {
      calls++;
      throw FirebaseSyncError('HTTP 401 writing budget.json');
    }, retryDelay: Duration.zero);
    expect(ok, isFalse);
    expect(calls, 1);
    expect(queue.entries.single.kind, 'sync.failed');
  });
}
