/// The log screen's food field, suggestions and macro fields.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/ui/icon_field.dart';
import 'package:diet_guard_app/widgets/autocomplete_suggestion_list.dart';
import 'package:diet_guard_app/widgets/macro_input_row.dart';
import 'package:material_ui/material_ui.dart';

/// What the meal is and what is in it, dimmed while Claude works on it.
class MealEntryFields extends StatelessWidget {
  /// Creates the fields.
  const MealEntryFields({
    required this.busy,
    required this.dim,
    required this.due,
    required this.desc,
    required this.macros,
    required this.suggestions,
    required this.onSelected,
    required this.onDescEdited,
    super.key,
  });

  /// Whether taps are ignored.
  final bool busy;

  /// Whether the fields are greyed out.
  final bool dim;

  /// Due mode shows fewer suggestions, at a fixed height.
  final bool due;

  /// The food field's text.
  final TextEditingController desc;

  /// The kcal and macro fields' text.
  final MacroControllers macros;

  /// Food-bank matches for [desc].
  final List<FoodSuggestion> suggestions;

  /// Fills the fields from a tapped suggestion.
  final ValueChanged<FoodSuggestion> onSelected;

  /// Called on each keystroke in the food field.
  final VoidCallback onDescEdited;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: dim ? 0.5 : 1,
    child: IgnorePointer(
      ignoring: busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconField(
            controller: desc,
            icon: Icons.fastfood,
            semanticLabel: 'What did you eat?',
            onChanged: (_) => onDescEdited(),
          ),
          AutocompleteSuggestionList(
            suggestions: suggestions,
            onSelected: onSelected,
            compact: true,
            compactLimit: due ? 2 : 3,
            reserveHeight: due,
          ),
          const SizedBox(height: AppSpacing.sm),
          MacroInputRow(controllers: macros, compact: true),
        ],
      ),
    ),
  );
}
