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
  });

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
          ),
    ];
    return live..sort((a, b) {
      final byDay = b.from.compareTo(a.from);
      return byDay != 0 ? byDay : b.id.compareTo(a.id);
    });
  }

  static String? _str(Object? value) => value is String ? value : null;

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
