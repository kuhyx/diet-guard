/// The Ideal weight card: every formula, their average and range, and the
/// target weight -- typed, or the average rounded up while none is. Tapping
/// the card opens a kg picker; an empty field clears back to the default.
/// The chart, auto-maintain and the accuracy table use the same target.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_energy.dart' show formatG;
import 'package:diet_guard_app/services/body_prefs.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart';
import 'package:diet_guard_app/widgets/body/kg_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The target in use: the typed one, else [defaultTargetKg].
double? effectiveTargetKg(BodyService body, Biometrics? bio) =>
    savedTargetKg(body) ?? (bio == null ? null : defaultTargetKg(bio));

/// Every ideal-weight formula (a dash where one is undefined) and the target.
class IdealWeightCard extends StatefulWidget {
  /// Creates the card for [bio].
  const IdealWeightCard({required this.bio, this.onChanged, super.key});

  /// The person.
  final Biometrics bio;

  /// Called after the target was saved or cleared; null = read-only card.
  final VoidCallback? onChanged;

  @override
  State<IdealWeightCard> createState() => _IdealWeightCardState();
}

// Stateful: the card lives in a bottom sheet the screen does not rebuild.
class _IdealWeightCardState extends State<IdealWeightCard> {
  Future<void> _edit() async {
    final body = BodyService.instance;
    final picked = await pickKg(
      context,
      initial: savedTargetKg(body),
      semanticLabel: 'Target weight (kg)',
      icon: Icons.flag,
    );
    if (picked == null) return;
    await setTargetKg(body, picked.kg);
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bio = widget.bio;
    final formulas = idealWeights(bio);
    final summary = idealSummary(formulas);
    final editable = widget.onChanged != null && BodyService.isInitialized;
    final saved = editable ? savedTargetKg(BodyService.instance) : null;
    final target = saved ?? defaultTargetKg(bio);
    final scheme = Theme.of(context).colorScheme;
    return BodySection(
      semanticLabel: 'Ideal weight',
      onTap: editable ? () => unawaited(_edit()) : null,
      children: [
        for (final formula in formulas)
          BodyStatRow.named(formula.name, formatKg(formula.value)),
        if (summary != null) ...[
          const Divider(),
          BodyStatRow.icon(
            Icons.functions,
            spoken: 'Average of all',
            formatKg(summary.$1),
          ),
          BodyStatRow.icon(
            Icons.swap_horiz,
            spoken: 'Ideal range',
            '${oneDecimal(summary.$2)}-${oneDecimal(summary.$3)} kg',
          ),
        ],
        if (editable && target != null) ...[
          const Divider(),
          Row(
            children: [
              Icon(
                Icons.flag,
                color: scheme.secondary,
                semanticLabel: 'Target',
              ),
              const Spacer(),
              if (saved == null)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Icon(
                    Icons.auto_awesome,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                    semanticLabel: '(default)',
                  ),
                ),
              Text(
                '${formatG(target)} kg',
                style: TextStyle(
                  color: scheme.secondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Icon(Icons.edit, size: 16, color: scheme.onSurfaceVariant),
            ],
          ),
        ],
      ],
    );
  }
}
