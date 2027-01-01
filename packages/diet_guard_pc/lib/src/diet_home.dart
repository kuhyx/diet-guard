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

  /// The time now, in local time.
  DateTime now() => clock().toLocal();
}
