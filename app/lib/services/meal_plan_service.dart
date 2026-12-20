/// Meal plans: whole-day eating plans, stored and synced like the curated bank.
///
/// A plan is written on the PC (`python -m diet_guard meal-plan add FILE`,
/// usually by Claude after a catering gap or a grocery order) and read here,
/// in the Meal plans screen. Shape per plan id (`YYYY-MM-DD`, the day it was
/// made): `title`, `from`, `to` (first and last day covered), `text`
/// (Markdown), `t` (edit stamp the last-writer-wins merge compares). A
/// deleted plan stays as `{"deleted": true, "t": ...}` so a peer that still
/// has it cannot bring it back. Mirrors `diet_guard/_meal_plans.py`.
library;

import 'dart:convert';

import 'package:diet_guard_app/services/document_store.dart';
import 'package:diet_guard_app/services/document_store_factory.dart';
import 'package:flutter/foundation.dart';

/// One planned meal: what to eat and its exact macros.
@immutable
class PlannedMeal {
  /// Creates a [PlannedMeal].
  const PlannedMeal({
    required this.name,
    required this.kcal,
    required this.proteinG,
    required this.fatG,
    required this.carbsG,
  });

  /// What to eat.
  final String name;

  /// Energy, kcal.
  final int kcal;

  /// Protein, grams.
  final int proteinG;

  /// Fat, grams.
  final int fatG;

  /// Carbohydrate, grams.
  final int carbsG;
}

/// One planned day: [meals] in slot order (meal *i* at slot *i*).
@immutable
class PlannedDay {
  /// Creates a [PlannedDay].
  const PlannedDay({required this.day, required this.meals});

  /// `YYYY-MM-DD`.
  final String day;

  /// The day's meals, in eating order.
  final List<PlannedMeal> meals;

  /// Sum of the meals' energy.
  int get kcal => meals.fold(0, (sum, meal) => sum + meal.kcal);

  /// Sum of the meals' protein.
  int get proteinG => meals.fold(0, (sum, meal) => sum + meal.proteinG);

  /// Sum of the meals' fat.
  int get fatG => meals.fold(0, (sum, meal) => sum + meal.fatG);

  /// Sum of the meals' carbohydrate.
  int get carbsG => meals.fold(0, (sum, meal) => sum + meal.carbsG);
}

int _int(Object? value) => value is num ? value.round() : 0;

List<PlannedDay> _days(Object? raw) => [
  if (raw is List)
    for (final day in raw)
      if (day is Map && day['day'] is String)
        PlannedDay(
          day: day['day'] as String,
          meals: [
            if (day['meals'] is List)
              for (final meal in day['meals'] as List)
                if (meal is Map)
                  PlannedMeal(
                    name: meal['name'] is String ? meal['name'] as String : '',
                    kcal: _int(meal['kcal']),
                    proteinG: _int(meal['protein_g']),
                    fatG: _int(meal['fat_g']),
                    carbsG: _int(meal['carbs_g']),
                  ),
          ],
        ),
];

/// One live plan, as the screen shows it.
@immutable
class MealPlan {
  /// Creates a [MealPlan].
  const MealPlan({
    required this.id,
    required this.title,
    required this.from,
    required this.to,
    required this.text,
    this.days = const [],
  });

  /// The structured days (plans written as JSON); empty for a text plan.
  final List<PlannedDay> days;

  /// Plan id, `YYYY-MM-DD` of the day it was made (plus a suffix).
  final String id;

  /// Heading shown in the list.
  final String title;

  /// First day covered, `YYYY-MM-DD`.
  final String from;

  /// Last day covered, `YYYY-MM-DD`.
  final String to;

  /// The plan itself, Markdown.
  final String text;
}

/// Owns `meal_plans.json` in the platform document store.
class MealPlanService {
  MealPlanService._(this._store);

  /// Document name this service owns (also the synced file name).
  static const documentName = 'meal_plans.json';

  static MealPlanService? _instance;

  /// Returns the initialized singleton; throws if [init] was not called.
  static MealPlanService get instance => _instance!;

  /// True once [init] (or a test initialiser) has run.
  static bool get isInitialized => _instance != null;

  final DocumentStore _store;
  Map<String, Map<String, dynamic>> _plans = {};

  /// Every stored plan, tombstones included, for the sync layer.
  Map<String, Map<String, dynamic>> get plans => Map.unmodifiable(_plans);

  /// Initialises the singleton against the platform document store.
  static Future<MealPlanService> init() async {
    if (_instance != null) return _instance!;
    // coverage:ignore-start
    final svc = MealPlanService._(await openDocumentStore());
    // coverage:ignore-end
    await svc._load();
    _instance = svc;
    return svc;
  }

  /// Initialises from [store], for tests.
  @visibleForTesting
  static Future<MealPlanService> initForTesting(DocumentStore store) async {
    final svc = MealPlanService._(store);
    await svc._load();
    _instance = svc;
    return svc;
  }

  /// Drops the singleton, or -- given a [store] -- seeds an empty one over
  /// it so a later [init] reuses it instead of reaching the platform store.
  @visibleForTesting
  static void resetForTesting({DocumentStore? store}) {
    _instance = store == null ? null : MealPlanService._(store);
  }

  Future<void> _load() async {
    final raw = await _store.read(documentName);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      _plans = {
        for (final entry in decoded.entries)
          if (entry.value is Map)
            '${entry.key}': Map<String, dynamic>.from(entry.value as Map),
      };
    } on FormatException {
      // A corrupt document reads as empty, like the other services.
    }
  }

  /// The live plans, newest first by first day (then id).
  List<MealPlan> visible() {
    final live = [
      for (final entry in _plans.entries)
        if (entry.value['deleted'] != true)
          MealPlan(
            id: entry.key,
            title: _str(entry.value['title']) ?? entry.key,
            from: _str(entry.value['from']) ?? '',
            to: _str(entry.value['to']) ?? '',
            text: _str(entry.value['text']) ?? '',
            days: _days(entry.value['days']),
          ),
    ];
    return live..sort((a, b) {
      final byDay = b.from.compareTo(a.from);
      return byDay != 0 ? byDay : b.id.compareTo(a.id);
    });
  }

  static String? _str(Object? value) => value is String ? value : null;

  /// Every planned day of every live plan; a day two plans share keeps the
  /// newer plan's (the first in [visible]).
  List<PlannedDay> plannedDays() {
    final byDay = <String, PlannedDay>{};
    for (final plan in visible()) {
      for (final day in plan.days) {
        byDay.putIfAbsent(day.day, () => day);
      }
    }
    return byDay.values.toList();
  }

  /// Stores the merged result of a sync tick, when it differs.
  Future<void> applyMerged(Map<String, Map<String, dynamic>> merged) async {
    if (mapEquals(_encode(merged), _encode(_plans))) return;
    _plans = merged;
    await _store.write(documentName, jsonEncode(merged));
  }

  static Map<String, String> _encode(Map<String, Map<String, dynamic>> m) => {
    for (final entry in m.entries) entry.key: jsonEncode(entry.value),
  };
}
