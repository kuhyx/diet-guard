import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/screens/log_meal_progress.dart';
import 'package:diet_guard_app/site_app.dart';
import 'package:diet_guard_app/widgets/macro_input_row.dart';
import 'package:material_ui/material_ui.dart';

/// Writes [suggestion]'s name and macros into the log form's controllers.
///
/// Split out of `log_meal_screen.dart` for the repo's 250-line cap.
void fillControllersFromSuggestion(
  FoodSuggestion suggestion,
  TextEditingController desc,
  MacroControllers macros,
) {
  desc.text = suggestion.name;
  macros.fillFrom(suggestion.nutrition);
}

/// Builds the [Nutrition] for a submit from the form's macro controllers.
///
/// Split out of `log_meal_screen.dart` for the repo's 250-line cap. Pure over
/// its inputs, so the per-portion scaling is testable without a widget.
Nutrition nutritionFromControllers(MacroControllers macros, String source) =>
    nutritionForPortion(
      kcal: parseMacroField(macros.kcal),
      proteinG: parseMacroField(macros.protein),
      carbsG: parseMacroField(macros.carbs),
      fatG: parseMacroField(macros.fat),
      perGrams: parseMacroField(macros.perGrams),
      ateGrams: parseMacroField(macros.grams),
      source: source,
    );

/// The destination buttons in [LogMealScreen]'s app bar, after [leading]
/// (the date picker).
///
/// Split out of `log_meal_screen.dart` for the repo's 250-line cap. Returned
/// as a list to be spread into `AppBar.actions`, so the bar's structure and
/// the order of the buttons are unchanged.
List<Widget> logMealAppBarActions({
  required VoidCallback onFoodBank,
  required VoidCallback onHistory,
  required VoidCallback onCalendar,
  required VoidCallback onSettings,
  required VoidCallback onBody,
  VoidCallback? onMealPlans,
  List<Widget> leading = const [],
}) => [
  ...leading,
  IconButton(
    tooltip: 'Body',
    icon: const Icon(Icons.monitor_weight, semanticLabel: 'Body'),
    onPressed: onBody,
  ),
  if (onMealPlans != null)
    IconButton(
      tooltip: 'Plans',
      icon: const Icon(Icons.event_note, semanticLabel: 'Plans'),
      onPressed: onMealPlans,
    ),
  IconButton(
    tooltip: 'Foods',
    icon: const Icon(Icons.restaurant_menu, semanticLabel: 'Food bank'),
    onPressed: onFoodBank,
  ),
  IconButton(
    tooltip: 'History',
    icon: const Icon(Icons.history, semanticLabel: 'History'),
    onPressed: onHistory,
  ),
  IconButton(
    tooltip: 'Calendar',
    icon: const Icon(Icons.calendar_month, semanticLabel: 'Calendar'),
    onPressed: onCalendar,
  ),
  IconButton(
    tooltip: siteApp ? 'Settings' : 'Sync',
    icon: const Icon(
      Icons.settings,
      semanticLabel: siteApp ? 'Settings' : 'Sync settings',
    ),
    onPressed: onSettings,
  ),
];
