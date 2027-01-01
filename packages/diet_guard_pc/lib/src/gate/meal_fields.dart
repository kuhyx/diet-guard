/// What is typed into the log tab of the lock window, and the meal that it
/// makes. The Python twins are `_gatelock_core.py` and
/// `_gatelock_nutrition.py`; the texts are the same.
library;

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/gate/day_texts.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/staples.dart';
import 'package:python_compat/python_compat.dart';

/// The fields of the form.
enum MealField {
  /// What was eaten.
  desc,

  /// How much was eaten, in grams or pieces.
  amount,

  /// The weight that the numbers are for.
  per,

  /// Calories.
  kcal,

  /// Grams of protein.
  protein,

  /// Grams of carbohydrates.
  carbs,

  /// Grams of fat.
  fat,
}

/// How many suggestions the list shows.
const int kSuggestionRows = 5;

const double _perDefault = 100;
const List<MealField> _numbers = [
  MealField.kcal,
  MealField.protein,
  MealField.carbs,
  MealField.fat,
];

/// Whether [text] may stand in a number field.
bool isNumberOrBlank(String text) => text.isEmpty || _number(text) != null;

double? _number(String text) {
  final value = text.isEmpty ? null : pythonFloatOf(text);
  return value != null && value.isFinite ? value : null;
}

/// The line that says what would be logged.
String previewText(Nutrition meal) {
  final colon = meal.source.indexOf(':');
  final named = colon < 0 ? '' : meal.source.substring(colon + 1).trim();
  final portion = meal.grams == 0 ? '' : ' · ${short(meal.grams)}g';
  final source = '${sourceSign(meal.source)} $named'.trimRight();
  return '→ ${short(meal.kcal)} kcal · ${Sign.protein} ${short(meal.proteinG)}'
      '  ${Sign.carbs} ${short(meal.carbsG)}'
      '  ${Sign.fat} ${short(meal.fatG)}$portion · $source';
}

/// The fields, shared by all monitors.
class MealFields {
  final Map<MealField, String> _texts = {
    for (final field in MealField.values) field: '',
    MealField.per: short(_perDefault),
  };

  /// Whether the amount counts pieces.
  bool isPieces = false;

  /// What the list shows.
  List<FoodHit> suggestions = const [];

  /// Whether the list shows what a lookup found, not what the bank knows.
  bool _isCandidates = false;

  String _source = 'manual';
  Nutrition? _reference;

  /// What stands in [field].
  String text(MealField field) => _texts[field]!;

  /// What was eaten.
  String get desc => pythonStrip(text(.desc));

  /// What stands before the weight that the numbers are for.
  String get basisPrefix => isPieces ? '${Sign.times}1 ≈' : '/';

  /// The rows of the list.
  List<String> get suggestionRows => [
    for (final (name, food) in suggestions)
      '$name  (${short(food.kcal)} kcal${_portion(food)})',
  ];

  String _portion(Nutrition food) =>
      _isCandidates ? ' · ${short(food.grams)}g' : '';

  /// The user typed [value] into [field].
  void typed(MealField field, String value, NutritionLookup lookup) {
    _texts[field] = value;
    if (field == .desc) {
      _isCandidates = false;
      suggestions = lookup.suggest(desc, limit: kSuggestionRows);
      final grams = isPieces ? stapleFor(desc)?.unitGrams : null;
      if (grams != null) _texts[.per] = short(grams);
    } else if (_numbers.contains(field)) {
      _source = 'manual';
      _reference = null;
    }
  }

  /// The user chose grams or pieces.
  void setPieces({required bool pieces}) {
    isPieces = pieces;
    _texts[.amount] = '';
    if (_reference case final food?) {
      apply(food);
      return;
    }
    _clearNumbers();
    _source = 'manual';
  }

  /// The user picked the row [index] of the list.
  void pick(int index) {
    final (name, food) = suggestions[index];
    apply(food, name: _isCandidates ? null : name);
  }

  /// Shows what a lookup found, with the best one in the fields.
  void showCandidates(List<FoodHit> found) {
    _isCandidates = true;
    suggestions = found;
    apply(found.first.$2);
  }

  /// Empties all fields.
  void clear() {
    _texts[.desc] = '';
    _texts[.amount] = '';
    isPieces = false;
    _clearNumbers();
    suggestions = const [];
    _source = 'manual';
    _reference = null;
  }

  double get _pieceGrams => stapleFor(desc)?.unitGrams ?? _perDefault;

  void _clearNumbers() {
    for (final field in _numbers) {
      _texts[field] = '';
    }
    _texts[.per] = short(isPieces ? _pieceGrams : _perDefault);
  }

  double get _basis {
    final typed = _number(pythonStrip(text(.per)));
    if (typed != null && typed > 0) return typed;
    return isPieces ? _pieceGrams : _perDefault;
  }

  /// How many grams were eaten, if that is typed.
  double? get eaten {
    final amount = _number(pythonStrip(text(.amount)));
    return amount == null || !isPieces ? amount : amount * _basis;
  }

  /// The four numbers, or null when one of them is not a number.
  List<double?>? get values {
    final raw = [for (final field in _numbers) pythonStrip(text(field))];
    final values = [for (final text in raw) _number(text)];
    for (var i = 0; i < raw.length; i++) {
      if (raw[i].isNotEmpty && values[i] == null) return null;
    }
    return values;
  }

  /// The meal as it would be logged now.
  Nutrition? get current {
    final values = this.values;
    final kcal = values?[0];
    if (values == null || kcal == null) return null;
    final food = Nutrition(
      kcal: kcal,
      proteinG: values[1] ?? 0,
      carbsG: values[2] ?? 0,
      fatG: values[3] ?? 0,
      grams: _basis,
      source: _source,
    );
    final grams = eaten;
    return grams == null ? food : scaled(food, grams);
  }

  /// Puts [food] into the fields, and [name] as what was eaten.
  void apply(Nutrition food, {String? name}) {
    _source = food.source;
    _reference = food;
    if (name != null) _texts[.desc] = name;
    final shown = isPieces ? scaled(food, _pieceGrams) : food;
    final basis = isPieces
        ? _pieceGrams
        : (food.grams == 0 ? _perDefault : food.grams);
    _texts[.per] = short(basis);
    _texts[.kcal] = short(shown.kcal);
    _texts[.protein] = short(shown.proteinG);
    _texts[.carbs] = short(shown.carbsG);
    _texts[.fat] = short(shown.fatG);
    if (!isPieces && pythonStrip(text(.amount)).isEmpty && food.grams != 0) {
      _texts[.amount] = short(food.grams);
    }
  }
}
