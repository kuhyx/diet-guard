/// Foods that need no lookup: one piece of each has a known weight.
library;

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/services/fuzzy.dart';
import 'package:diet_guard_pc/src/food_bank.dart';

/// One common food, with its numbers for 100 g.
class Staple {
  /// Creates it.
  const new(
    this.name,
    this.unitGrams,
    this.kcal,
    this.proteinG,
    this.carbsG,
    this.fatG,
  );

  /// What it is called.
  final String name;

  /// The weight of one piece.
  final double unitGrams;

  /// Calories in 100 g.
  final double kcal;

  /// Protein in 100 g.
  final double proteinG;

  /// Carbohydrate in 100 g.
  final double carbsG;

  /// Fat in 100 g.
  final double fatG;

  /// The numbers for 100 g.
  Nutrition get nutrition => Nutrition(
    kcal: kcal,
    proteinG: proteinG,
    carbsG: carbsG,
    fatG: fatG,
    grams: 100,
    source: 'staple: $name',
  );
}

const List<Staple> _staples = [
  Staple('apple', 182, 52, 0.3, 14, 0.2),
  Staple('banana', 118, 89, 1.1, 23, 0.3),
  Staple('orange', 131, 47, 0.9, 12, 0.1),
  Staple('egg', 50, 143, 13, 1.1, 9.5),
  Staple('boiled egg', 50, 155, 13, 1.1, 11),
  Staple('slice of bread', 28, 265, 9, 49, 3.2),
  Staple('potato', 173, 77, 2, 17, 0.1),
  Staple('tomato', 123, 18, 0.9, 3.9, 0.2),
  Staple('carrot', 61, 41, 0.9, 10, 0.2),
  Staple('pear', 178, 57, 0.4, 15, 0.1),
  Staple('peach', 150, 39, 0.9, 10, 0.3),
  Staple('kiwi', 69, 61, 1.1, 15, 0.5),
  Staple('mandarin', 74, 53, 0.8, 13, 0.3),
  Staple('clementine', 74, 47, 0.9, 12, 0.2),
  Staple('plum', 66, 46, 0.7, 11, 0.3),
  Staple('strawberry', 12, 32, 0.7, 7.7, 0.3),
  Staple('slice of pizza', 107, 266, 11, 33, 10),
  Staple('rice cake', 9, 387, 8, 82, 2.8),
];

/// The staple that [description] means; null if none is near enough.
Staple? stapleFor(String description) {
  final key = foodKey(description);
  if (key.isEmpty) return null;
  Staple? best;
  var bestScore = kFoodMatch;
  for (final staple in _staples) {
    final score = matchScore(key, staple.name);
    if (score > bestScore) {
      best = staple;
      bestScore = score;
    }
  }
  return best;
}

/// The staples that fit [query], the best first. With [closest] the nearest
/// one comes even if it does not fit.
List<FoodHit> suggestStaples(
  String query, {
  int limit = 6,
  bool closest = false,
}) {
  final key = foodKey(query);
  if (key.isEmpty) return const [];
  return bestHits(
    [
      for (final staple in _staples)
        (
          score: matchScore(key, staple.name),
          count: 0,
          food: (staple.name, staple.nutrition),
        ),
    ],
    limit: limit,
    closest: closest,
  );
}
