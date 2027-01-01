/// The foods of the food bank that help Claude with a typed meal.
library;

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:python_compat/python_compat.dart';

// The words between two foods, in Polish and in English.
final RegExp _between = RegExp(
  r'\s*(?:,|;|\+|(?<![\p{L}\p{N}_])(?:i|oraz|and|z)(?![\p{L}\p{N}_]))\s*',
  caseSensitive: false,
  unicode: true,
);

const int _perPart = 4;
const int _usual = 6;
const int _most = 20;

String _row(String name, Nutrition food) {
  String amount(double value) => pythonGeneral(value);
  return '$name | ${amount(food.grams)} g | ${amount(food.kcal)} kcal | '
      'P${amount(food.proteinG)} C${amount(food.carbsG)} '
      'F${amount(food.fatG)}';
}

/// One line for each food of [bank] that is like a part of [text], then the
/// foods that are logged most.
List<String> bankRows(FoodBank bank, String? text) {
  final typed = pythonStrip(text ?? '');
  final parts = {
    if (typed.isNotEmpty) typed,
    for (final part in (text ?? '').split(_between))
      if (pythonStrip(part).isNotEmpty) part,
  };
  final rows = <String, String>{};
  void add(List<FoodHit> hits) {
    for (final (name, food) in hits) {
      rows.putIfAbsent(casefold(name), () => _row(name, food));
    }
  }

  for (final part in parts) {
    add(bank.search(part, limit: _perPart, closest: false));
  }
  add(bank.search('', limit: _usual));
  return rows.values.take(_most).toList();
}
