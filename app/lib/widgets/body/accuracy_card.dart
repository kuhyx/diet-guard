/// How well each maintenance formula matched the scale over the last 28
/// days: per activity choice the kg change it predicted from the logged
/// food, next to the trend's actual change, and the maintenance kcal the
/// intake and trend imply; the closest formula is marked. Read-only view of
/// `body_accuracy.dart`.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/body_accuracy.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/ui/macro_kind.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart';
import 'package:diet_guard_app/widgets/body/goal_icons.dart';
import 'package:material_ui/material_ui.dart';

/// `-1.23` -> `"-1.2 kg"`, `0.3` -> `"+0.3 kg"`.
String signedKg(double kg) {
  final text = oneDecimal(kg.abs());
  final sign = text == '0.0' ? '±' : (kg < 0 ? '-' : '+');
  return '$sign$text kg';
}

/// The accuracy table, or a cue while there is nothing to compare.
class AccuracyCard extends StatelessWidget {
  /// Creates the card.
  const AccuracyCard({required this.accuracy, super.key});

  /// The table, or null without food-logged days that have a trend.
  final Accuracy? accuracy;

  @override
  Widget build(BuildContext context) {
    final acc = accuracy;
    final scheme = Theme.of(context).colorScheme;
    Widget glyph(IconData icon, {required String spoken}) => Icon(
      icon,
      size: 18,
      color: scheme.onSurfaceVariant,
      semanticLabel: spoken,
    );
    final window = Row(
      children: [
        glyph(Icons.date_range, spoken: 'Last $accuracyWindowDays days'),
        const SizedBox(width: AppSpacing.xs),
        const Text('$accuracyWindowDays'),
        const SizedBox(width: AppSpacing.md),
        glyph(Icons.restaurant, spoken: 'food-logged days'),
        const SizedBox(width: AppSpacing.xs),
        Text('${acc?.days ?? 0}'),
        const SizedBox(width: AppSpacing.md),
        glyph(Icons.monitor_weight, spoken: 'of them weighed'),
        const SizedBox(width: AppSpacing.xs),
        Text('${acc?.weighedDays ?? 0}'),
      ],
    );
    if (acc == null) {
      return BodySection(
        semanticLabel: 'Formula accuracy',
        children: [
          window,
          const StatusCue(
            kind: CueKind.warn,
            icon: Icons.hourglass_empty,
            semanticLabel: 'no food-logged days with a weight trend yet',
          ),
        ],
      );
    }
    return BodySection(
      semanticLabel: 'Formula accuracy',
      children: [
        window,
        const SizedBox(height: AppSpacing.sm),
        BodyStatRow.icon(
          Icons.monitor_weight,
          spoken: 'Actual trend change',
          signedKg(acc.actualKg),
        ),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: glyph(Icons.balance, spoken: 'Implied maintenance'),
              ),
            ),
            MacroFigure(
              kind: MacroKind.kcal,
              value: whole(acc.impliedTdee),
              size: 16,
            ),
          ],
        ),
        if (!acc.calibratedOk)
          const StatusCue(
            kind: CueKind.info,
            icon: Icons.hourglass_empty,
            semanticLabel:
                'Calibrated needs $minCalibrationDays weighed, food-logged '
                'days',
          ),
        const Divider(),
        for (final check in acc.checks)
          _CheckRow(check: check, closest: check.choice == acc.closest),
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check, required this.closest});

  final FormulaCheck check;
  final bool closest;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = closest ? scheme.primary : scheme.onSurfaceVariant;
    final caption = activityCaption(check.choice);
    final weight = closest ? FontWeight.w700 : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs / 2),
      child: Row(
        children: [
          Icon(
            activityIcon(check.choice),
            size: 20,
            color: tint,
            semanticLabel: activityLabel(check.choice),
          ),
          if (caption != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Text(caption, style: TextStyle(color: tint)),
          ],
          const SizedBox(width: AppSpacing.xs),
          if (closest)
            Icon(
              Icons.my_location,
              size: 18,
              color: scheme.primary,
              semanticLabel: 'closest',
            ),
          const Spacer(),
          MacroFigure(kind: MacroKind.kcal, value: whole(check.tdee), size: 14),
          SizedBox(
            width: 84,
            child: Text(
              signedKg(check.predictedKg),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: weight,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
