/// The foods that were eaten or added before, with their numbers.
library;

import 'dart:io';

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/services/fuzzy.dart';
import 'package:diet_guard/services/rough.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:python_compat/python_compat.dart';

/// One food of a bank, as the file has it.
typedef BankRecord = Map<String, Object?>;

/// A name and what one portion of it has.
typedef FoodHit = (String name, Nutrition nutrition);

/// The score from which a food counts as found.
const double kFoodMatch = 0.6;

/// How many foods a search gives.
const int kFoodSuggestions = 8;

/// The key of a food in a bank.
String foodKey(String description) => casefold(pythonStrip(description));

/// `text.casefold()` for the letters that kuhy's foods have.
String casefold(String text) => text.toLowerCase().replaceAll('ß', 'ss');

/// The best of [hits], by score and then by how often they were eaten.
List<FoodHit> bestHits(
  List<({double score, double count, FoodHit food})> hits, {
  required int limit,
  required bool closest,
}) {
  final order = [for (var i = 0; i < hits.length; i++) i]
    ..sort((a, b) {
      final byScore = hits[b].score.compareTo(hits[a].score);
      if (byScore != 0) return byScore;
      final byCount = hits[b].count.compareTo(hits[a].count);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  final sorted = [for (final i in order) hits[i]];
  final fitting = sorted.where((hit) => hit.score >= kFoodMatch).toList();
  final chosen = fitting.isEmpty && closest ? sorted.take(1) : fitting;
  return [for (final hit in chosen.take(limit)) hit.food];
}

/// Reads and writes `food_bank.json` and `food_bank_manual.json`.
class FoodBank {
  /// Creates it over the files of [home].
  const new(this.home);

  /// Where the files are.
  final DietHome home;

  /// The foods that were logged. A broken file is moved aside, so that the
  /// next write cannot lose it.
  Map<String, BankRecord> read() {
    final file = home.foodBank;
    if (!file.existsSync()) return {};
    try {
      final raw = pythonJsonDecodeBytes(file.readAsBytesSync());
      return {
        if (raw is Map<String, Object?>)
          for (final MapEntry(:key, :value) in raw.entries)
            if (value is BankRecord) key: value,
      };
    } on Exception {
      final seconds = home.clock().millisecondsSinceEpoch ~/ 1000;
      final aside = '${file.path}.corrupt-$seconds';
      try {
        file.renameSync(aside);
        home.warn('Food bank ${file.path} was unreadable; moved to $aside');
      } on FileSystemException {
        home.warn('Food bank ${file.path} is unreadable and cannot be moved');
      }
      return {};
    }
  }

  /// Replaces the logged foods.
  void write(Map<String, BankRecord> bank) =>
      writeJsonFile(home.foodBank, bank, indent: 2, sortKeys: true);

  /// The foods that were added by hand.
  Map<String, BankRecord> readManual() =>
      readJsonRecords(home.manualBank, home.warn, 'Manual food bank');

  /// Replaces the foods that were added by hand.
  void writeManual(Map<String, BankRecord> bank) =>
      writeJsonFile(home.manualBank, bank);

  /// When a food of the manual bank changed last.
  static String editTime(BankRecord record) =>
      record['t'] is String ? record['t']! as String : kEpochIso;

  /// Adds a food by hand, or replaces it.
  void addManual(String name, BankRecord record) => writeManual(
    readManual()
      ..[foodKey(name)] = {...record, 't': isoLocalSeconds(home.now())},
  );

  /// Keeps the numbers of a food that was just logged.
  void remember(String description, Nutrition nutrition) {
    if (!isBankable(description, nutrition.source)) return;
    final bank = read();
    _add(bank, description, nutrition);
    write(bank);
  }

  static void _add(
    Map<String, BankRecord> bank,
    String description,
    Nutrition nutrition, {
    List<String>? components,
  }) {
    final key = foodKey(description);
    if (key.isEmpty) return;
    bank[key] = {
      'desc': pythonStrip(description),
      'kcal': nutrition.kcal,
      'protein_g': nutrition.proteinG,
      'carbs_g': nutrition.carbsG,
      'fat_g': nutrition.fatG,
      'grams': nutrition.grams,
      'count': asFloat(bank[key]?['count']) + 1,
      'components': ?components,
    };
  }

  /// Builds the bank anew from every row of [log] that is not deleted.
  Map<String, BankRecord> rebuild(DayLog log) {
    final rows = [
      for (final day in log.values)
        for (final row in day)
          if (!pythonTruthOf(row['deleted'])) row,
    ];
    final order = [for (var i = 0; i < rows.length; i++) i]
      ..sort((a, b) {
        for (final key in const ['time', 'id']) {
          final by = _text(rows[a], key).compareTo(_text(rows[b], key));
          if (by != 0) return by;
        }
        return a.compareTo(b);
      });
    final bank = <String, BankRecord>{};
    for (final row in order.map((i) => rows[i])) {
      final name = _text(row, 'desc');
      if (!isBankable(name, _text(row, 'source'))) continue;
      List<String>? parts;
      if (row['components'] case final List<Object?> components) {
        parts = [];
        for (final part in components.whereType<BankRecord>()) {
          final partName = _text(part, 'name');
          parts.add(partName);
          _add(bank, partName, nutritionOf(part));
        }
      }
      _add(bank, name, nutritionOf(row), components: parts);
    }
    write(bank);
    return bank;
  }

  static String _text(BankRecord record, String key) =>
      record.containsKey(key) ? pythonStrOf(record[key]) : '';

  /// The numbers of [record].
  static Nutrition nutritionOf(BankRecord record) => Nutrition(
    kcal: asFloat(record['kcal']),
    proteinG: asFloat(record['protein_g']),
    carbsG: asFloat(record['carbs_g']),
    fatG: asFloat(record['fat_g']),
    grams: asFloat(record['grams']),
    source: 'food bank',
  );

  Map<String, BankRecord> _all() => {...readManual(), ...read()};

  /// The food with exactly this name; null if there is none.
  Nutrition? lookup(String description) =>
      switch (_all()[foodKey(description)]) {
        null => null,
        final record => nutritionOf(record),
      };

  /// The foods that fit [query], the best first; all of them, the most eaten
  /// first, if [query] is empty. With [closest] the nearest one comes even if
  /// it does not fit.
  List<FoodHit> search(
    String query, {
    int limit = kFoodSuggestions,
    bool closest = true,
  }) {
    final key = foodKey(query);
    return bestHits(
      [
        for (final MapEntry(key: name, value: record) in _all().entries)
          (
            score: key.isEmpty ? 1 : matchScore(key, name),
            count: asFloat(record['count']),
            food: (_displayName(record, name), nutritionOf(record)),
          ),
      ],
      limit: limit,
      closest: closest,
    );
  }

  static String _displayName(BankRecord record, String key) =>
      switch (record['desc']) {
        final String name when pythonStrip(name).isNotEmpty => name,
        _ => key,
      };
}
