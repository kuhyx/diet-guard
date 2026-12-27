/// Estimating a meal on the phone the way the PC does: the same prompt, the
/// same message, the same checks.
///
/// `diet_guard/_claude_estimate.py`, `_claude_bank.py` and `_claude_schema.py`
/// are the originals. The prompt asset is generated from them
/// (`scripts/build_phone_meal_prompt.py`) and the rest is held to
/// `tests/fixtures/phone_meal_cases.json`, so the two cannot drift.
library;

import 'dart:convert';

import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/models/meal_component.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/rough.dart';
import 'package:flutter/services.dart';
import 'package:phone_claude/phone_claude.dart';

const _perQuery = 4;
const _staples = 6;
const _maxRows = 20;
const _localRows = 8;
const _maxName = 120;
const _max = 5000;

// Dart's `\b` knows ASCII letters only, so the word edges are spelled out.
final _parts = RegExp(
  r'\s*(?:,|;|\+|(?<![\p{L}\p{N}_])(?:i|oraz|and|z)(?![\p{L}\p{N}_]))\s*',
  caseSensitive: false,
  unicode: true,
);

/// [value] with six significant digits, as Python's `:g` writes it.
String _g(double value) => double.parse(
  value.toStringAsPrecision(6),
).toString().replaceFirst(RegExp(r'\.0$'), '');

/// The food-bank rows for [text], best first.
Future<List<String>> mealBankRows(String text) async {
  final whole = text.trim();
  final queries = <String>{
    if (whole.isNotEmpty) whole,
    for (final part in text.split(_parts))
      if (part.trim().isNotEmpty) part,
  };
  final rows = <String, String>{};
  void add(List<FoodSuggestion> found) {
    for (final FoodSuggestion(:name, nutrition: n) in found) {
      rows.putIfAbsent(
        name.toLowerCase(),
        () =>
            '$name | ${_g(n.grams)} g | ${_g(n.kcal)} kcal | '
            'P${_g(n.proteinG)} C${_g(n.carbsG)} F${_g(n.fatG)}',
      );
    }
  }

  final bank = FoodBankService.instance;
  for (final query in queries) {
    add(await bank.search(query, limit: _perQuery, closest: false));
  }
  add(await bank.search('', limit: _staples));
  return rows.values.take(_maxRows).toList();
}

/// The user message: the meal as typed, then the bank [rows].
String mealMessage(String text, List<String> rows) => [
  if (text.trim().isEmpty) 'No text.' else 'Meal as typed: ${text.trim()}',
  if (rows.isNotEmpty)
    'Food bank (name | grams | kcal | macros per logged portion):',
  ...rows,
].join('\n');

/// The question to the phone for [request], under the request's own id.
Future<PhoneAsk> phoneMealAsk(
  ClaudeRelayRequest request, {
  AssetBundle? assets,
}) async {
  final prompt =
      jsonDecode(
            await (assets ?? rootBundle).loadString(
              'assets/phone_meal_prompt.json',
            ),
          )
          as Map<String, dynamic>;
  final rows = await mealBankRows(request.text);
  final photo = request.photoJpeg;
  return PhoneAsk(
    id: request.requestId,
    system: prompt['system'] as String,
    prompt: mealMessage(request.text, rows),
    schema: prompt['schema'] as Map<String, dynamic>,
    local: PhoneLocal(
      system: prompt['local_system'] as String,
      prompt: mealMessage(request.text, rows.take(_localRows).toList()),
    ),
    files: [if (photo != null) PhoneFile.bytes('meal.jpg', photo)],
  );
}

double? _number(Map<Object?, Object?> data, String key) {
  final value = data[key];
  if (value is! num) return null;
  return value.isFinite && value >= 0 && value <= _max
      ? value.toDouble()
      : null;
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty && value.runes.length <= _maxName
    ? value.trim()
    : null;

({String name, Nutrition nutrition})? _portion(
  Map<Object?, Object?> data,
  String nameKey,
  String source,
) {
  final name = _text(data[nameKey]);
  final grams = _number(data, 'grams');
  final kcal = _number(data, 'kcal');
  final protein = _number(data, 'protein_g');
  final carbs = _number(data, 'carbs_g');
  final fat = _number(data, 'fat_g');
  if (name == null ||
      grams == null ||
      kcal == null ||
      protein == null ||
      carbs == null ||
      fat == null) {
    return null;
  }
  return (
    name: name,
    nutrition: Nutrition(
      kcal: kcal,
      proteinG: protein,
      carbsG: carbs,
      fatG: fat,
      grams: grams,
      source: source,
    ),
  );
}

/// A checked estimate: what the log takes.
typedef MealEstimate = ({
  String desc,
  Nutrition nutrition,
  List<MealComponent>? components,
});

/// The estimate in a model's answer [data], or null when it breaks any rule
/// the PC holds Claude to. The small model is held to the same ones.
MealEstimate? parseMealEstimate(Object? data, {required AnsweredBy by}) {
  if (data is! Map) return null;
  final source = by == AnsweredBy.phoneModel
      ? kPhoneModelSource
      : kPhoneClaudeSource;
  final total = _portion(data, 'desc', source);
  if (total == null || total.nutrition.grams <= 0) return null;
  final raw = data['components'];
  if (raw != null && raw is! List) return null;
  final parts = <MealComponent>[];
  for (final item in (raw as List?) ?? const []) {
    final part = item is Map ? _portion(item, 'name', source) : null;
    if (part == null) return null;
    final n = part.nutrition;
    parts.add(
      MealComponent(
        name: part.name,
        grams: n.grams,
        kcal: n.kcal,
        proteinG: n.proteinG,
        carbsG: n.carbsG,
        fatG: n.fatG,
      ),
    );
  }
  return (
    desc: total.name,
    nutrition: total.nutrition,
    components: parts.isEmpty ? null : parts,
  );
}
