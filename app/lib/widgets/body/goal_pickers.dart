/// The pickers behind each tappable mark of the goal row.
///
/// Each returns the edited [Goal], or null when dismissed. Options are icons
/// (plus a number or proper name where one exists); the spoken name of every
/// option is its semantic label.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard_app/ui/spoken.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart' show whole;
import 'package:diet_guard_app/widgets/body/goal_icons.dart';
import 'package:material_ui/material_ui.dart';

export 'package:diet_guard_app/widgets/body/goal_amount_dialog.dart';

/// One choice in a picker sheet.
typedef PickerOption = ({
  String value,
  String spoken,
  IconData icon,
  String? caption,
});

Future<String?> _sheet(
  BuildContext context,
  List<PickerOption> options,
  String selected, {
  Map<String, String> unavailable = const {},
}) => showModalBottomSheet<String>(
  context: context,
  builder: (context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final option in options)
            _OptionButton(
              option: option,
              selected: option.value == selected,
              unavailable: unavailable[option.value],
              onTap: () => Navigator.of(context).pop(option.value),
            ),
        ],
      ),
    ),
  ),
);

class _OptionButton extends StatelessWidget {
  const _OptionButton({
    required this.option,
    required this.selected,
    required this.onTap,
    this.unavailable,
  });

  final PickerOption option;
  final bool selected;
  final VoidCallback onTap;

  /// Why the option cannot be picked (spoken); null = it can.
  final String? unavailable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final why = unavailable;
    final tint = why != null
        ? scheme.outline
        : selected
        ? scheme.onPrimary
        : scheme.onSurfaceVariant;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: why == null,
        selected: selected,
        label: why == null ? option.spoken : '${option.spoken}: $why',
        child: ChoiceChip(
          selected: selected,
          showCheckmark: false,
          onSelected: why == null ? (_) => onTap() : null,
          label: SizedBox(
            width: 56,
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(option.icon, color: tint, size: 28),
                  if (why != null)
                    Icon(Icons.hourglass_empty, size: 18, color: tint),
                  if (option.caption != null)
                    Text(
                      option.caption!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (selected) Icon(Icons.check, size: 14, color: tint),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lose / maintain / gain.
Future<Goal?> pickDirection(BuildContext context, Goal goal) async {
  final value = await _sheet(context, [
    for (final d in directions)
      (value: d, spoken: d, icon: directionIcon(d), caption: null),
  ], goal.direction);
  return value == null ? null : goal.copyWith(direction: value);
}

/// Kilograms, pounds, grams or stones (the unit symbols are the captions).
Future<Goal?> pickWeightUnit(BuildContext context, Goal goal) async {
  final value = await _sheet(context, [
    for (final u in weightUnits.keys)
      (value: u, spoken: u, icon: Icons.scale, caption: u),
  ], goal.weightUnit);
  return value == null ? null : goal.copyWith(weightUnit: value);
}

/// Per day, week, month or year.
Future<Goal?> pickTimeUnit(BuildContext context, Goal goal) async {
  final value = await _sheet(context, [
    for (final u in timeUnits.keys)
      (value: u, spoken: u, icon: timeUnitIcon(u), caption: null),
  ], goal.timeUnit);
  return value == null ? null : goal.copyWith(timeUnit: value);
}

/// Spoken on the Calibrated option while it cannot be picked.
final String notEnoughData = spokenText(spoken: 'not enough data');

/// The five levels, the three measured formulas, then Calibrated captioned
/// with its kcal ([calibratedKcal]; null = not enough data, unselectable).
Future<Goal?> pickActivity(
  BuildContext context,
  Goal goal, {
  double? calibratedKcal,
}) async {
  final value = await _sheet(
    context,
    [
      for (final key in activityChoices)
        (
          value: key,
          spoken: activityLabel(key),
          icon: activityIcon(key),
          caption: key == calibrated
              ? (calibratedKcal == null ? null : whole(calibratedKcal))
              : activityCaption(key),
        ),
    ],
    goal.activity,
    unavailable: {if (calibratedKcal == null) calibrated: notEnoughData},
  );
  return value == null ? null : goal.copyWith(activity: value);
}
