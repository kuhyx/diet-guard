/// The Body screen's top line as marks instead of a sentence: direction
/// arrow, amount, unit, per-period calendar, activity glyph, "@ n kg", then
/// a bolt and the daily kcal answer. Every goal mark is tappable and opens a
/// picker; the choice is saved (and synced) immediately. "@ n kg" is not: it
/// asks "what if I weighed n kg" (BMR -> TDEE -> target, and the maintenance
/// line, at n) and resets to the current weight when the screen reopens.
/// Informational only.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/body_accuracy.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/services/body_prefs.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/ui/macro_kind.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart';
import 'package:diet_guard_app/widgets/body/goal_icons.dart';
import 'package:diet_guard_app/widgets/body/goal_mark.dart';
import 'package:diet_guard_app/widgets/body/goal_pickers.dart';
import 'package:diet_guard_app/widgets/body/kg_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The goal row and its answer.
class GoalCard extends StatefulWidget {
  /// Creates the card.
  const GoalCard({
    required this.bio,
    this.exercise,
    this.exerciseAt,
    this.bodyFatPct,
    this.accuracy,
    this.reached = false,
    super.key,
  });

  /// The person (at the current weight).
  final Biometrics bio;

  /// Mean daily net exercise per formula (steps included), or null.
  final Map<String, double>? exercise;

  /// [exercise] recomputed at another weight; null = reuse [exercise].
  final Map<String, double>? Function(double kg)? exerciseAt;

  /// The newest body fat %, which switches the base BMR, or null.
  final double? bodyFatPct;

  /// The intake-vs-trend table behind Calibrated, or null.
  final Accuracy? accuracy;

  /// The trend reached the target weight: a lose goal is shown as maintain.
  final bool reached;

  @override
  State<GoalCard> createState() => _GoalCardState();
}

class _GoalCardState extends State<GoalCard> {
  late Goal _goal = savedGoal(BodyService.instance);

  /// The "@ n kg" weight; null = the current weight. Never saved.
  double? _atKg;

  Future<void> _pick(Future<Goal?> Function(BuildContext, Goal) picker) async {
    final picked = await picker(context, _goal);
    if (picked == null || !mounted) return;
    setState(() => _goal = picked);
    await setGoal(BodyService.instance, picked);
  }

  Future<void> _pickAt(double kg) async {
    final picked = await pickKg(
      context,
      initial: kg,
      semanticLabel: 'Compute at weight (kg)',
    );
    if (picked == null || !mounted) return;
    setState(() => _atKg = picked.kg);
  }

  Widget _mark(
    String spoken,
    Future<Goal?> Function(BuildContext, Goal) picker, {
    IconData? icon,
    String? caption,
    Widget? child,
  }) {
    void onTap() => unawaited(_pick(picker));
    return icon == null
        ? GoalMark(spoken: spoken, onTap: onTap, child: child!)
        : GoalMark.icon(
            spoken: spoken,
            onTap: onTap,
            icon: icon,
            caption: caption,
          );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = widget.bio;
    final kg = _atKg ?? base.weightKg;
    final bio = Biometrics(
      weightKg: kg,
      heightCm: base.heightCm,
      ageYears: base.ageYears,
      isMale: base.isMale,
    );
    final bmr = tableBmr(bio, widget.bodyFatPct);
    final calibratedKcal = calibratedTdee(widget.accuracy, bio);
    final exercise = widget.exerciseAt?.call(kg) ?? widget.exercise;
    final target = goalTarget(
      _goal,
      bmr.value!,
      bmr.name,
      exercise,
      calibratedTdee: calibratedKcal,
      reached: widget.reached,
    );
    final kcal = target.kcal;
    final tdee = target.tdee;
    final shown = target.maintained ? 'maintain' : _goal.direction;
    final amount = formatG(kcal == null ? _goal.amount : target.amount);
    return BodySection(
      semanticLabel: 'Daily calorie target',
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _mark(shown, pickDirection, icon: directionIcon(shown)),
            if (shown != 'maintain') ...[
              _mark(
                _goal.auto ? 'auto $amount' : amount,
                (c, g) => pickAmount(c, g, tdee: tdee),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.sm,
                  children: [
                    if (_goal.auto) const Icon(Icons.auto_mode, size: 18),
                    Text(amount),
                  ],
                ),
              ),
              _mark(
                _goal.weightUnit,
                pickWeightUnit,
                child: Text(_goal.weightUnit),
              ),
              _mark(
                _goal.timeUnit,
                pickTimeUnit,
                icon: timeUnitIcon(_goal.timeUnit),
              ),
            ],
            _mark(
              activityLabel(_goal.activity),
              (c, g) => pickActivity(c, g, calibratedKcal: calibratedKcal),
              icon: activityIcon(_goal.activity),
              caption: activityCaption(_goal.activity),
            ),
            GoalMark(
              spoken: 'at ${oneDecimal(kg)} kg',
              onTap: () => unawaited(_pickAt(kg)),
              child: Text('@ ${oneDecimal(kg)} kg'),
            ),
            if (kcal != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(MacroKind.kcal.icon, color: theme.colorScheme.primary),
                  Text(
                    '$kcal',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (target.maintained)
          const StatusCue(
            kind: CueKind.ok,
            icon: Icons.emoji_events,
            semanticLabel: 'target reached -- maintaining',
          ),
        if (kcal == null && _goal.activity == calibrated)
          const StatusCue(
            kind: CueKind.warn,
            icon: Icons.hourglass_empty,
            semanticLabel: notEnoughData,
          )
        else if (kcal == null)
          const StatusCue(
            kind: CueKind.warn,
            icon: Icons.directions_run,
            semanticLabel: 'no workouts published yet (the PC publishes them).',
          ),
        if (target.belowFloor)
          const StatusCue(
            kind: CueKind.error,
            icon: Icons.vertical_align_bottom,
            semanticLabel: 'That is below the $minTargetKcal kcal floor.',
          ),
        if (tdee != null)
          Row(
            children: [
              Icon(
                Icons.balance,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
                semanticLabel: 'Maintenance',
              ),
              const SizedBox(width: AppSpacing.xs),
              MacroFigure(kind: MacroKind.kcal, value: whole(tdee), size: 16),
              const SizedBox(width: AppSpacing.sm),
              Text(target.bmrName),
            ],
          ),
      ],
    );
  }
}
