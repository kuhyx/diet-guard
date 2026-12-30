/// What the check button logs when the calories are not known.
///
/// A blank kcal field is a rough note: it takes the slot now, and the PC's
/// Claude worker puts the numbers in later. A typed 0 stays a real 0. A
/// repeated "nothing" is asked about, because it usually means "I ate, but I
/// do not know what". The rules are in `services/rough.dart`.
library;

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/screens/log_meal_actions.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/rough.dart';
import 'package:diet_guard_app/site_app.dart';
import 'package:diet_guard_app/ui/source_icon.dart';
import 'package:diet_guard_app/ui/spoken.dart';
import 'package:diet_guard_app/widgets/macro_input_row.dart';
import 'package:material_ui/material_ui.dart';

/// Returns what to log for [desc], or null when the question was dismissed.
///
/// With kcal blank, a food in [suggestions] with exactly this name lends its
/// numbers. The public build has no worker, so there a blank stays 0 kcal.
Future<Nutrition?> nutritionForCheck(
  BuildContext context,
  String desc,
  MacroControllers macros,
  String source,
  List<FoodSuggestion> suggestions,
) async {
  final typed = nutritionFromControllers(macros, source);
  if (siteApp || typed.kcal > 0) return typed;
  if (isNothing(desc)) {
    if (!shouldAsk(await _recentEntries())) return typed;
    if (!context.mounted) return null;
    final answer = await _askAboutNothing(context);
    return answer == null ? null : nutritionFromControllers(macros, answer);
  }
  if (macros.kcal.text.trim().isNotEmpty) return typed;
  final name = desc.toLowerCase();
  for (final known in suggestions) {
    if (known.name.toLowerCase() == name) return known.nutrition;
  }
  return nutritionFromControllers(macros, kRoughSource);
}

/// Every live entry up to now, oldest first (meals logged ahead are not yet
/// eaten, so they say nothing about a run of "nothing").
Future<List<FoodEntry>> _recentEntries() async {
  final now = DateTime.now();
  final newestFirst = await LogStorageService.instance.allEntriesNewestFirst();
  return [
    for (final entry in newestFirst.reversed)
      if (!DateTime.parse(entry.time).isAfter(now)) entry,
  ];
}

/// Two icons, no words: "did not eat" or "ate, not sure what".
Future<String?> _askAboutNothing(BuildContext context) => showDialog<String>(
  context: context,
  builder: (context) => AlertDialog(
    content: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final (source, word, spoken) in [
          (kSkippedSource, 'Skipped', spokenText(spoken: 'Did not eat')),
          (kUnsureSource, 'Unsure', spokenText(spoken: 'Ate, not sure what')),
        ])
          IconButton(
            tooltip: word,
            icon: Icon(sourceIcon(source), semanticLabel: spoken),
            onPressed: () => Navigator.of(context).pop(source),
          ),
      ],
    ),
  ),
);
