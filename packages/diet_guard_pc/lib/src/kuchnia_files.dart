/// The files of the catering: the login, the last import and the last delivery.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard/models/kuchnia_dish.dart';
import 'package:diet_guard/services/kuchnia_client.dart';
import 'package:diet_guard/services/kuchnia_errors.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:python_compat/python_compat.dart';

/// Reads and writes the files of the catering.
class KuchniaFiles {
  /// Creates it over the files of [home].
  const new(this.home);

  /// Where the files are.
  final DietHome home;

  /// The login that the phone sent: name, password and when it changed.
  ({String username, String password, String edited})? syncedCredential() {
    final raw = readJsonObject(home.kuchniaSyncedCredential);
    return switch (raw) {
      {'username': final String name, 'password': final String password}
          when name.isNotEmpty && password.isNotEmpty =>
        (
          username: name,
          password: password,
          edited: raw['t'] is String ? raw['t']! as String : '',
        ),
      _ => null,
    };
  }

  /// The login to use; a [KuchniaError] says how to add one.
  ({String username, String password}) credentials() {
    final path = home.kuchniaCredentials.path;
    if (!home.kuchniaCredentials.existsSync()) {
      final synced = syncedCredential();
      if (synced != null) {
        return (username: synced.username, password: synced.password);
      }
      throw KuchniaError(
        'no catering credentials at $path -- create it with:\n'
        '  install -m 600 /dev/null $path\n'
        r"  printf '%s\n%s\n' 'you@example.com' 'your-password'"
        ' > $path',
      );
    }
    final lines = [
      for (final line in LineSplitter.split(
        home.kuchniaCredentials.readAsStringSync(),
      ))
        if (pythonStrip(line) case final text when text.isNotEmpty) text,
    ];
    if (lines.length < 2) {
      throw KuchniaError(
        '$path needs two lines (e-mail, then password); found ${lines.length}',
      );
    }
    return (username: lines[0], password: lines[1]);
  }

  /// The login cookie of before; null if there is none.
  String? sessionCookie() =>
      switch (readJsonObject(home.kuchniaSession)?[kuchniaSessionCookie]) {
        final String cookie when cookie.isNotEmpty => cookie,
        _ => null,
      };

  /// Keeps [cookie] in a file that only kuhy can read, or forgets it.
  void keepSessionCookie(String? cookie) {
    final file = home.kuchniaSession;
    if (cookie == null) {
      if (file.existsSync()) file.deleteSync();
      return;
    }
    writeSecret(file, pythonJsonEncode({kuchniaSessionCookie: cookie}));
  }

  /// The day of the last import, as `YYYY-MM-DD`; empty if there was none.
  String lastImportDay() {
    try {
      return pythonStrip(home.kuchniaLastImport.readAsStringSync());
    } on FileSystemException {
      return '';
    }
  }

  /// Keeps the day of an import.
  void recordImportDay(String day) {
    try {
      home.kuchniaLastImport.parent.createSync(recursive: true);
      home.kuchniaLastImport.writeAsStringSync(day);
    } on FileSystemException {
      home.warn('Could not record the catering import day');
    }
  }

  /// The dishes of [day] as they came last; empty for another day.
  List<KuchniaDish> delivery(String day) =>
      switch (readJsonObject(home.kuchniaDelivery)) {
        {'day': final String kept, 'dishes': final List<Object?> dishes}
            when kept == day =>
          [
            for (final dish in dishes.whereType<Map<String, Object?>>())
              ?_dishOf(dish),
          ],
        _ => const [],
      };

  static KuchniaDish? _dishOf(Map<String, Object?> json) => switch (json) {
    {
      'name': final String name,
      'kcal': final num kcal,
      'protein_g': final num protein,
      'carbs_g': final num carbs,
      'fat_g': final num fat,
      'grams': final num grams,
      'priority': final int priority,
      'slot_label': final String label,
    } =>
      KuchniaDish(
        name: name,
        kcal: kcal.toDouble(),
        proteinG: protein.toDouble(),
        carbsG: carbs.toDouble(),
        fatG: fat.toDouble(),
        grams: grams.toDouble(),
        priority: priority,
        slotLabel: label,
        dishId: json['dish_key'] is String ? json['dish_key']! as String : '',
      ),
    _ => null,
  };

  /// Keeps the [dishes] of [day].
  void saveDelivery(String day, List<KuchniaDish> dishes) {
    try {
      writeJsonFile(home.kuchniaDelivery, {
        'day': day,
        'dishes': [
          for (final dish in dishes)
            {...dish.toJson()..remove('dish_id'), 'dish_key': dish.autologKey},
        ],
      });
    } on FileSystemException {
      home.warn('could not save the kitchen delivery cache');
    }
  }
}
