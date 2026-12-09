/// Restores the sync login from `/sdcard/kuhy-sync/login.json` at startup.
///
/// The Keystore dies with an uninstall, taking the Firebase session and the
/// E2E passphrase with it. crdt_sync_flutter mirrors both to a file on shared
/// storage; reading it back needs "All files access" on Android 11+, which no
/// fresh install has. So the first launch that finds the mirror unavailable
/// sends the user to that Settings page, once, and retries when they return.
library;

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirror, LoginMirrorResult, syncLoginMirror;
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences flag: the all-files-access prompt was already shown.
///
/// Set before the prompt opens, so a user who declines is not nagged on every
/// launch. The grant stays reachable from Settings → All files access.
const kLoginMirrorAskedKey = 'login_mirror.all_files_asked';

/// The build's sync namespace (`--dart-define=SYNC_NAMESPACE=...`). Empty in
/// the release build; a phone test slot sets it so its mirror never shares the
/// prod file.
const kSyncNamespace = String.fromEnvironment('SYNC_NAMESPACE');

/// The mirror directory for [namespace]: the shared `kuhy-sync` folder when
/// empty, else a folder of its own so a test build never touches the real
/// login.
String? mirrorDirectoryFor(String namespace) {
  if (namespace.isEmpty) return LoginMirror.directory;
  final safe = namespace.replaceAll(RegExp('[^A-Za-z0-9_-]'), '-');
  return '/sdcard/kuhy-sync-$safe';
}

/// Points the mirror at [namespace]'s folder. A no-op for the release build.
///
/// Call it first in every isolate that reads the login (the app's `main` and
/// the WorkManager dispatcher): `LoginMirror.directory` is per isolate.
void applyMirrorNamespace([String namespace = kSyncNamespace]) {
  if (namespace.isNotEmpty) {
    LoginMirror.directory = mirrorDirectoryFor(namespace);
  }
}

/// Brings the Keystore and the mirror file together, asking for all-files
/// access once when the file cannot be reached.
///
/// Returns the final [LoginMirrorResult]. Never throws: a login that cannot
/// be restored must not stop the app from starting.
Future<LoginMirrorResult> restoreSyncLogin({
  Future<LoginMirrorResult> Function() mirror = syncLoginMirror,
  Future<bool> Function()? alreadyAsked,
  Future<void> Function()? markAsked,
  Future<bool> Function()? requestAllFilesAccess,
  bool? isAndroid,
  bool? isWeb,
  String namespace = kSyncNamespace,
}) async {
  // The package's default directory reads dart:io's Platform, which throws in
  // a browser. Setting it first means the initializer never runs there.
  if (isWeb ?? kIsWeb) {
    LoginMirror.directory = null;
    return LoginMirrorResult.disabled;
  }
  try {
    applyMirrorNamespace(namespace);
    final first = await mirror();
    if (first != LoginMirrorResult.unavailable) return first;
    final android =
        isAndroid ?? defaultTargetPlatform == TargetPlatform.android;
    if (!android) return first;
    if (await (alreadyAsked ?? _alreadyAsked)()) return first;
    await (markAsked ?? _markAsked)();
    final granted = await (requestAllFilesAccess ?? _requestAllFilesAccess)();
    return granted ? await mirror() : first;
  } on Object {
    return LoginMirrorResult.unavailable;
  }
}

// coverage:ignore-start
Future<bool> _alreadyAsked() async =>
    (await SharedPreferences.getInstance()).getBool(kLoginMirrorAskedKey) ??
    false;

Future<void> _markAsked() async {
  await (await SharedPreferences.getInstance()).setBool(
    kLoginMirrorAskedKey,
    true,
  );
}

Future<bool> _requestAllFilesAccess() async =>
    (await Permission.manageExternalStorage.request()).isGranted;
// coverage:ignore-end
