/// A minute-of-day picker: a 15-minute menu plus an exact-time button.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/models/meal_schedule.dart';
import 'package:diet_guard_app/models/slot.dart';
import 'package:diet_guard_app/widgets/pickers/pickers.dart';
import 'package:material_ui/material_ui.dart';

/// Picks a minute of day, offering the 15-minute grid within
/// [minMinute]..[maxMinute], with a clock button beside it that opens a time
/// picker for any minute in that range.
///
/// A separate button rather than a "Custom…" menu item: the menu opens
/// at the current value, so an item at either end of ~95 entries was
/// always a long scroll away.
///
/// The grid is what most people want and keeps the list short; the button
/// exists because an endpoint may legitimately sit off the grid (07:23 to
/// match a train), and because the PC can set such a value and sync it here.
/// That second case is why the current [value] is always offered as an item
/// even when it is off-grid or outside the range: the field shows nothing for
/// a value that matches no item.
class MealTimeDropdown extends StatelessWidget {
  /// Creates a [MealTimeDropdown].
  const MealTimeDropdown({
    required this.icon,
    required this.semanticLabel,
    required this.tooltip,
    required this.value,
    required this.minMinute,
    required this.maxMinute,
    required this.onChanged,
    this.gridMaxMinute,
    super.key,
  });

  /// The painted caption glyph, e.g. a sun for the first meal.
  final IconData icon;

  /// The spoken caption, e.g. "First meal"; never painted.
  final String semanticLabel;

  /// The caption on hover, in one word.
  final String tooltip;

  /// The current minute of day.
  final int value;

  /// Earliest minute offered (inclusive).
  final int minMinute;

  /// Latest minute offered (inclusive), via the clock button if not the grid.
  final int maxMinute;

  /// Latest grid mark listed, when it must stop short of [maxMinute] (the
  /// first meal's grid ends at 23:30 so a grid-aligned last meal still fits,
  /// while the clock button may go to 23:44). Defaults to [maxMinute].
  final int? gridMaxMinute;

  /// Called with the chosen minute, always within [minMinute]..[maxMinute]
  /// (the time picker cannot pick outside it). Not called when dismissed.
  final ValueChanged<int> onChanged;

  /// The minutes listed, ascending: the grid marks in range plus [value].
  List<int> get options {
    final first =
        (minMinute + kSlotGridMinutes - 1) ~/
        kSlotGridMinutes *
        kSlotGridMinutes;
    return {
      for (
        var m = first;
        m <= (gridMaxMinute ?? maxMinute);
        m += kSlotGridMinutes
      )
        m,
      value,
    }.toList()..sort();
  }

  Future<void> _pickExact(BuildContext context) async {
    final picked = await pickTime(
      context: context,
      initialTime: TimeOfDay(hour: value ~/ 60, minute: value % 60),
      minMinute: minMinute,
      maxMinute: maxMinute,
    );
    if (picked == null) return;
    onChanged(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: AppSpacing.xs,
    children: [
      Flexible(
        child: Semantics(
          label: semanticLabel,
          container: true,
          child: AppMenuField<int>(
            initialValue: value,
            tooltip: tooltip,
            icon: ExcludeSemantics(child: Icon(icon)),
            items: [
              for (final minute in options)
                DropdownMenuItem(value: minute, child: Text(slotLabel(minute))),
            ],
            onChanged: (minute) => minute == null ? null : onChanged(minute),
          ),
        ),
      ),
      IconButton(
        tooltip: 'Time',
        icon: const Icon(
          Icons.schedule,
          semanticLabel: 'Type or pick an exact time',
        ),
        onPressed: () => unawaited(_pickExact(context)),
      ),
    ],
  );
}
