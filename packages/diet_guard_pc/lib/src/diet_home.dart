/// Where the files are and what the clock says, for every part of the PC side.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';

/// The folders of diet_guard under one home folder, with the clock and the key.
class DietHome {
  /// Creates it; tests pass a folder of their own and a clock that stands.
  new(
    this.home, {
    this.clock = DateTime.now,
    this.warn = warnOnStderr,
    File? keyFile,
  }) : integrity = LogIntegrity(keyFile: keyFile, warn: warn);

  /// The home folder of who runs this.
  factory ofUser() {
    final home = Platform.environment['HOME'] ?? '';
    if (home.isEmpty) throw StateError('HOME is not set');
    return DietHome(home);
  }

  /// The home folder.
  final String home;

  /// The time now.
  final DateTime Function() clock;

  /// Where a warning goes.
  final GateLog warn;

  /// What signs the entries of the food log.
  final LogIntegrity integrity;

  /// The folder of all state.
  String get data => '$home/.local/share/diet_guard';

  /// The folder of keys and sessions.
  String get config => '$home/.config/diet_guard';

  /// What was eaten, by day.
  File get foodLog => File('$data/food_log.json');

  /// The daily budget of now.
  File get budget => File('$data/.budget');

  /// The budget of each day before.
  File get budgetHistory => File('$data/.budget_history');

  /// When the meals are, and when that changed.
  File get mealSchedule => File('$data/.meal_schedule');

  /// The foods that were logged, each with its last numbers.
  File get foodBank => File('$data/food_bank.json');

  /// The foods that kuhy or the catering import added by hand.
  File get manualBank => File('$data/food_bank_manual.json');

  /// The meal plans.
  File get mealPlans => File('$data/meal_plans.json');

  /// The mail address and the password of the catering panel, one on a line.
  File get kuchniaCredentials => File('$config/kuchnia_credentials');

  /// The same, as the phone sent it.
  File get kuchniaSyncedCredential =>
      File('$config/kuchnia_synced_credential.json');

  /// The login that the catering panel gave.
  File get kuchniaSession => File('$config/kuchnia_session.json');

  /// The day of the last import.
  File get kuchniaLastImport => File('$config/kuchnia_last_import');

  /// The dishes of the last delivery.
  File get kuchniaDelivery => File('$data/kuchnia_delivery.json');

  /// There while a change has not reached the other devices.
  File get publishPending => File('$data/.publish_pending');

  /// Locked by the one gate that is on the screen.
  File get gateLock => File('$data/.gate.lock');

  /// Weight, steps, workouts and the body profile.
  File get body => File('$data/body.json');

  /// What the last sync sent and saw.
  File get syncState => File('$data/sync_state.json');

  /// The key and the copy marker of the encrypted store.
  Directory get sealedState => Directory('$data/e2e');

  /// The name of this device in the sync.
  File get deviceId => File('$data/.device_id');

  /// The GitHub token of the sync.
  File get syncToken => File('$config/sync_token');

  /// The Firebase login of this program.
  File get firebaseLogin => File('$config/firebase_auth.json');

  /// The Firebase project that all programs of the user share.
  File get firebaseConfig => File('$home/.config/crdt-sync/firebase.json');

  /// The sync password that all programs of the user share.
  File get syncPassword => File('$home/.config/crdt-sync/password');

  /// The time now, in local time.
  DateTime now() => clock().toLocal();
}
