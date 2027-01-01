/// Finds the calories of a food: typed, from the bank, a staple, or from Open
/// Food Facts.
library;

import 'dart:convert';

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:diet_guard_pc/src/staples.dart';
import 'package:http/http.dart' as http;
import 'package:python_compat/python_compat.dart';

/// Calories and macros that were typed in.
typedef ManualMacros = ({
  double kcal,
  double proteinG,
  double carbsG,
  double fatG,
  double? perGrams,
});

/// Numbers that were typed in, for a portion of [grams].
Nutrition manualNutrition(
  double kcal, {
  double? grams,
  double proteinG = 0,
  double carbsG = 0,
  double fatG = 0,
}) => Nutrition(
  kcal: pythonRound(kcal, 1),
  proteinG: pythonRound(proteinG, 1),
  carbsG: pythonRound(carbsG, 1),
  fatG: pythonRound(fatG, 1),
  grams: grams == null ? 0 : pythonRound(grams, 1),
  source: 'manual',
);

/// [food] for another weight, rounded as the Python twin rounds.
Nutrition scaled(Nutrition food, double grams) {
  if (food.grams <= 0 || grams <= 0) return scaleNutrition(food, grams);
  final factor = grams / food.grams;
  return Nutrition(
    kcal: pythonRound(food.kcal * factor, 1),
    proteinG: pythonRound(food.proteinG * factor, 1),
    carbsG: pythonRound(food.carbsG * factor, 1),
    fatG: pythonRound(food.fatG * factor, 1),
    grams: pythonRound(grams, 1),
    source: food.source,
  );
}

Nutrition _portion(Nutrition food, double? grams) =>
    grams == null ? food : scaled(food, grams);

/// Looks foods up.
class NutritionLookup {
  /// Creates it over the files of [home]; tests pass their own [client].
  new(this.home, {http.Client? client})
    : bank = FoodBank(home),
      _client = client ?? http.Client();

  /// Where the files are.
  final DietHome home;

  /// The foods that were eaten before.
  final FoodBank bank;

  final http.Client _client;

  static const _timeout = Duration(seconds: 8);
  static const _pageSize = 5;

  /// Ends the connections.
  void close() => _client.close();

  /// The numbers to log for [description]; null if nothing knows it.
  Future<Nutrition?> resolve(
    String description, {
    double? grams,
    ManualMacros? macros,
  }) async {
    if (macros != null) {
      final basis = macros.perGrams ?? grams;
      final typed = manualNutrition(
        macros.kcal,
        grams: basis,
        proteinG: macros.proteinG,
        carbsG: macros.carbsG,
        fatG: macros.fatG,
      );
      return _portion(typed, grams ?? basis);
    }
    final known = bank.lookup(description) ?? stapleFor(description)?.nutrition;
    if (known != null) return _portion(known, grams);
    return (await online(description, grams: grams, limit: 1)).firstOrNull;
  }

  /// What [description] can be, for a choice.
  Future<List<FoodHit>> candidates(String description, {double? grams}) async {
    final banked = bank.lookup(description);
    if (banked != null) return [(description, _portion(banked, grams))];
    final staple = stapleFor(description)?.nutrition;
    if (staple != null) return [(staple.source, _portion(staple, grams))];
    return [
      for (final food in await online(description, grams: grams))
        (food.source, food),
    ];
  }

  /// The foods to offer while [query] is being typed.
  List<FoodHit> suggest(String query, {int limit = 6}) {
    final results = bank.search(query, limit: limit, closest: false);
    final seen = {for (final (name, _) in results) casefold(name)};
    final all = [
      ...results,
      for (final hit in suggestStaples(query, limit: limit))
        if (!seen.contains(casefold(hit.$1))) hit,
    ];
    if (all.isNotEmpty) return all.take(limit).toList();
    final nearest = bank.search(query, limit: limit);
    return nearest.isNotEmpty
        ? nearest
        : suggestStaples(query, limit: limit, closest: true);
  }

  /// What Open Food Facts says; empty if it cannot be reached.
  Future<List<Nutrition>> online(
    String description, {
    double? grams,
    int limit = _pageSize,
  }) async {
    final List<Map<String, Object?>> products;
    try {
      products = await _search(description);
    } on Exception catch (error) {
      home.warn('Open Food Facts request failed: $error');
      return const [];
    }
    return [
      for (final product in products)
        if (product['nutriments'] case final Map<String, Object?> numbers
            when _number(numbers['energy-kcal_100g']) != null)
          _nutrition(product, numbers, grams, description),
    ].take(limit).toList();
  }

  Future<List<Map<String, Object?>>> _search(String term) async {
    final response = await _client
        .get(
          Uri.https('search.openfoodfacts.org', '/search', {
            'q': term,
            'fields': 'product_name,nutriments,serving_quantity',
            'page_size': '$_pageSize',
          }),
          headers: const {
            'User-Agent': 'diet_guard/1.0 (personal diet tracker)',
          },
        )
        .timeout(_timeout);
    if (response.statusCode >= 400) {
      throw http.ClientException('HTTP ${response.statusCode}');
    }
    return switch (jsonDecode(utf8.decode(response.bodyBytes))) {
      {'hits': final List<Object?> hits} =>
        hits.whereType<Map<String, Object?>>().toList(),
      _ => const [],
    };
  }

  static double? _number(Object? value) =>
      value is num || value is String ? pythonFloatOf(value) : null;

  static Nutrition _nutrition(
    Map<String, Object?> product,
    Map<String, Object?> numbers,
    double? grams,
    String description,
  ) {
    final serving = _number(product['serving_quantity']) ?? 0;
    final portion = grams != null && grams > 0
        ? grams
        : (serving > 0 ? serving : 100.0);
    final factor = portion / 100;
    double part(String field) =>
        pythonRound((_number(numbers[field]) ?? 0) * factor, 1);
    final name = product['product_name'];
    final label = name is String && pythonStrip(name).isNotEmpty
        ? name
        : description;
    return Nutrition(
      kcal: part('energy-kcal_100g'),
      proteinG: part('proteins_100g'),
      carbsG: part('carbohydrates_100g'),
      fatG: part('fat_100g'),
      grams: pythonRound(portion, 1),
      source: 'openfoodfacts: $label',
    );
  }
}
