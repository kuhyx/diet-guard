/// Opens the store that all devices share: Firebase with GitHub behind it,
/// sealed with the user's sync password.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:diet_guard_pc/src/diet_home.dart';

/// Where the devices kept their files before the store was sealed.
const String kOldDevices = 'diet-guard-sync/devices';

/// The same for the alarm program, whose weigh-ins this program reads.
const String kOldAlarmDevices = 'wake-alarm-sync/devices';

/// Opens the unsealed store; each request may take up to `timeout`.
typedef OpenRemote = Future<RemoteStore> Function(Duration timeout);

/// How long one request of a full sync may take.
const Duration kSyncTimeout = Duration(seconds: 10);

/// The same while somebody waits in front of the lock.
const Duration kWaitingTimeout = Duration(seconds: 2);

/// The sync is not set up here, or its store stays locked.
class SyncError implements Exception {
  /// Creates the error.
  const new(this.message);

  /// What is missing.
  final String message;

  @override
  String toString() => message;
}

/// A store with the sealed files of one program open.
class SealedStore {
  const new _(this.raw, this.layout, this.all, this.primary);

  /// The store as it is without the seal.
  final RemoteStore raw;

  /// Where the sealed files are.
  final E2eLayout layout;

  /// Reads both backends and writes both.
  final EncryptingStore all;

  /// Reads Firebase only: for what GitHub must never bring back.
  final EncryptingStore primary;

  /// The text at [path]; null without one, or when it cannot be opened.
  Future<String?> read(
    String path,
    GateWarn warn, {
    bool primaryOnly = false,
  }) async {
    try {
      return await (primaryOnly ? primary : all).getFileText(path);
    } on E2eDecryptError catch (error) {
      warn('e2e: skipping $path: ${error.message}');
      return null;
    }
  }
}

/// Takes one warning.
typedef GateWarn = void Function(String line);

/// The backend that decides, without its copy.
RemoteStore primaryOf(RemoteStore raw) =>
    raw is MirrorStore ? raw.primary : raw;

/// Opens the sealed files of the program that used [oldPrefix].
///
/// Throws a [SyncError] when the password is missing or wrong. The key stays
/// on disk for this program's own files only, as in Python.
Future<SealedStore> openSealed(
  DietHome home,
  RemoteStore raw, {
  String oldPrefix = kOldDevices,
  Argon2Params params = Argon2Params.recommended,
}) async {
  final isOwn = oldPrefix == kOldDevices;
  final state = await openEncryptedStore(
    store: raw,
    oldPrefix: oldPrefix,
    readPassphrase: () async => _textOf(home.syncPassword),
    params: params,
    keyCache: isOwn ? fileE2eKeyCache(home.sealedState, oldPrefix) : null,
    copyMemo: isOwn ? fileE2eCopyMemo(home.sealedState, oldPrefix) : null,
  );
  if (state is! E2eReady) {
    final reason = switch (state) {
      E2eLocked(reason: E2eLockReason.needsPassphrase) =>
        'no crdt-sync passphrase on this device',
      E2eLocked(reason: E2eLockReason.wrongKey) => 'wrong sync passphrase',
      _ => 'the e2e header is unusable',
    };
    throw SyncError('sync locked (end-to-end encryption): $reason');
  }
  final layout = E2eLayout.of(oldPrefix);
  EncryptingStore sealed(RemoteStore inner) => EncryptingStore(
    inner,
    state.store.key,
    pathPrefix: layout.prefix,
    revsPath: layout.revsPath,
    e2ePath: layout.e2ePath,
  );
  return ._(raw, layout, sealed(raw), sealed(primaryOf(raw)));
}

String _textOf(File file) {
  try {
    return file.readAsStringSync().trim();
  } on FileSystemException {
    return '';
  }
}

/// Opens the real store of the user of [home].
Future<RemoteStore> openRemote(DietHome home, Duration timeout) async {
  final file = home.syncToken;
  final hasFirebase = home.firebaseConfig.existsSync();
  final token = _textOf(file);
  if (token.isEmpty && !hasFirebase) {
    throw SyncError(
      file.existsSync()
          ? '${file.path} is empty'
          : 'no sync token at ${file.path} -- create a fine-grained GitHub PAT '
                "scoped to the syncs repo's contents and save it there "
                '(mode 600), then re-run sync',
    );
  }
  Future<RemoteStore> firebase() async => await firebaseClientForApp(
    'diet_guard',
    config: await loadFirebaseConfig(file: home.firebaseConfig),
    store: FileCredentialStore(home.firebaseLogin),
    passwordFile: home.syncPassword,
    timeout: timeout,
  );
  if (token.isEmpty) {
    try {
      return await firebase();
    } on ConfigException catch (error) {
      throw SyncError(
        'Firebase config at ${home.firebaseConfig.path} is unusable: '
        '${error.message}',
      );
    }
  }
  final github = GitHubClient(
    owner: 'kuhyx',
    repo: 'syncs',
    token: token,
    httpClient: syncHttpClient(timeout: timeout),
  );
  if (!hasFirebase) return github;
  void onlyGitHub(Object error) =>
      home.warn('Firebase unavailable, syncing via GitHub only: $error');
  try {
    return MirrorStore(primary: await firebase(), mirror: github);
  } on ConfigException catch (error) {
    onlyGitHub(error);
  } on RemoteSyncError catch (error) {
    onlyGitHub(error);
  }
  return github;
}
