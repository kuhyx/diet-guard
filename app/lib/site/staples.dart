/// The desktop lock's built-in foods (`diet_guard/_portions.py`), for the
/// browser demo's suggestions.
library;

import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:fuzzy_search/fuzzy_search.dart';

/// name, grams of one piece, then kcal, protein, carbs and fat per 100 g.
const List<(String, double, double, double, double, double)> _staples = [
  ('apple', 182, 52, 0.3, 14.0, 0.2),
  ('banana', 118, 89, 1.1, 23.0, 0.3),
  ('orange', 131, 47, 0.9, 12.0, 0.1),
  ('egg', 50, 143, 13.0, 1.1, 9.5),
  ('boiled egg', 50, 155, 13.0, 1.1, 11.0),
  ('slice of bread', 28, 265, 9.0, 49.0, 3.2),
  ('potato', 173, 77, 2.0, 17.0, 0.1),
  ('tomato', 123, 18, 0.9, 3.9, 0.2),
  ('carrot', 61, 41, 0.9, 10.0, 0.2),
  ('pear', 178, 57, 0.4, 15.0, 0.1),
  ('peach', 150, 39, 0.9, 10.0, 0.3),
  ('kiwi', 69, 61, 1.1, 15.0, 0.5),
  ('mandarin', 74, 53, 0.8, 13.0, 0.3),
  ('clementine', 74, 47, 0.9, 12.0, 0.2),
  ('plum', 66, 46, 0.7, 11.0, 0.3),
  ('strawberry', 12, 32, 0.7, 7.7, 0.3),
  ('slice of pizza', 107, 266, 11.0, 33.0, 10.0),
  ('rice cake', 9, 387, 8.0, 82.0, 2.8),
];

/// Staples whose name matches [query], each as one piece; with no match the
/// closest one.
List<FoodSuggestion> searchStaples(String query) => [
  for (final (name, unit, kcal, protein, carbs, fat) in fuzzySearch(
    query,
    _staples,
    (staple) => [staple.$1],
  ))
    FoodSuggestion(
      name: name,
      nutrition: Nutrition(
        kcal: kcal * unit / 100,
        proteinG: protein * unit / 100,
        carbsG: carbs * unit / 100,
        fatG: fat * unit / 100,
        grams: unit,
        source: 'staple',
      ),
    ),
];
