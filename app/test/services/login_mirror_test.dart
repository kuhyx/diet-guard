import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show
        LoginMirror,
        LoginMirrorResult,
        kE2ePassphraseStorageKey,
        saveE2ePassphrase;
import 'package:diet_guard_app/services/firebase_backend.dart';
import 'package:diet_guard_app/services/login_mirror_startup.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_secure_storage.dart';

const _account = FirebaseAccount(email: 'k@example.com', password: 'pw');
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('diet_guard_mirror_');
    LoginMirror.directory = '${dir.path}/kuhy-sync';
  });

  tearDown(() {
    LoginMirror.directory = null;
    dir.deleteSync(recursive: true);
  });

  /// A wiped keystore: what an uninstall leaves behind.
  void uninstall() =>
      installFakeSecureStorage(initial: {'crdt_sync_e2e_passphrase': ''});

  group('login survives an uninstall', () {
    test('account, session and passphrase come back signed in', () async {
      installFakeSecureStorage();
      await saveAccount(_account);
      await credentialStore().save(
        FirebaseCredentials.fromJson({
          'id_token': 'i',
          'refresh_token': 'r',
          'expires_at': '2030-01-01T00:00:00Z',
        }),
      );
      await saveE2ePassphrase('correct horse');

      uninstall();
      expect(await storedAccount(), isNull, reason: 'keystore is empty');

      expect(await restoreSyncLogin(), LoginMirrorResult.restored);

      final account = await loadAccount();
      expect(account?.email, 'k@example.com');
      expect(await credentialStore().load(), isNotNull);
      expect(
        await const FlutterSecureStorage().read(key: kE2ePassphraseStorageKey),
        'correct horse',
      );
    });

    test('loadAccount alone restores the account', () async {
      installFakeSecureStorage();
      await saveAccount(_account);

      uninstall();

      expect((await loadAccount())?.email, 'k@example.com');
    });

    test('a disconnect is not undone by the next launch', () async {
      installFakeSecureStorage();
      await saveAccount(_account);
      await clearAccount();

      uninstall();

      expect(await loadAccount(), isNull);
    });

    test('forgetting the marker also removes it from the file', () async {
      installFakeSecureStorage();
      await saveAccount(_account);
      await forgetAccountMarker();

      uninstall();

      expect(await storedAccount(), isNull);
      await restoreSyncLogin();
      expect(await storedAccount(), isNull);
    });
  });

  group('restoreSyncLogin', () {
    Future<LoginMirrorResult> run({
      required List<LoginMirrorResult> results,
      bool asked = false,
      bool granted = true,
      bool android = true,
      List<String>? calls,
    }) {
      var i = 0;
      return restoreSyncLogin(
        mirror: () async {
          calls?.add('mirror');
          return results[i++];
        },
        alreadyAsked: () async => asked,
        markAsked: () async => calls?.add('mark'),
        requestAllFilesAccess: () async {
          calls?.add('request');
          return granted;
        },
        isAndroid: android,
      );
    }

    test('does not ask when the mirror works', () async {
      final calls = <String>[];
      final result = await run(
        results: [LoginMirrorResult.synced],
        calls: calls,
      );
      expect(result, LoginMirrorResult.synced);
      expect(calls, ['mirror']);
    });

    test('asks once when unavailable, then retries on a grant', () async {
      final calls = <String>[];
      final result = await run(
        results: [LoginMirrorResult.unavailable, LoginMirrorResult.restored],
        calls: calls,
      );
      expect(result, LoginMirrorResult.restored);
      expect(calls, ['mirror', 'mark', 'request', 'mirror']);
    });

    test('a refusal leaves it unavailable and does not retry', () async {
      final calls = <String>[];
      final result = await run(
        results: [LoginMirrorResult.unavailable],
        granted: false,
        calls: calls,
      );
      expect(result, LoginMirrorResult.unavailable);
      expect(calls, ['mirror', 'mark', 'request']);
    });

    test('never asks a second time', () async {
      final calls = <String>[];
      final result = await run(
        results: [LoginMirrorResult.unavailable],
        asked: true,
        calls: calls,
      );
      expect(result, LoginMirrorResult.unavailable);
      expect(calls, ['mirror']);
    });

    test('never asks off Android', () async {
      final calls = <String>[];
      await run(
        results: [LoginMirrorResult.unavailable],
        android: false,
        calls: calls,
      );
      expect(calls, ['mirror']);
    });

    test('is off in a browser, where dart:io Platform throws', () async {
      final calls = <String>[];
      final result = await restoreSyncLogin(
        mirror: () async {
          calls.add('mirror');
          return LoginMirrorResult.synced;
        },
        isWeb: true,
      );
      expect(result, LoginMirrorResult.disabled);
      expect(calls, isEmpty);
      expect(LoginMirror.directory, isNull);
    });

    test('a failure never stops the app starting', () async {
      final result = await restoreSyncLogin(
        mirror: () async => throw StateError('boom'),
      );
      expect(result, LoginMirrorResult.unavailable);
    });
  });

  group('namespace', () {
    test('empty keeps the shared directory', () {
      expect(mirrorDirectoryFor(''), LoginMirror.directory);
    });

    test('a slot namespace gets a directory of its own', () {
      expect(
        mirrorDirectoryFor('sandbox/slot4'),
        '/sdcard/kuhy-sync-sandbox-slot4',
      );
    });

    test('restoreSyncLogin points the mirror at the namespace dir', () async {
      await restoreSyncLogin(
        mirror: () async => LoginMirrorResult.synced,
        namespace: 'sandbox/slot4',
      );
      expect(LoginMirror.directory, '/sdcard/kuhy-sync-sandbox-slot4');
    });
  });
}
