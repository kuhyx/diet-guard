/// The Body screen's goal, weight, ideal-weight and accuracy tiles (split
/// out of `body_screen.dart` for the 250-line cap). They share one derived
/// state, [BodyDerived]: the effective target weight, whether the trend has
/// reached it (auto-maintain), and the accuracy table behind Calibrated.
library;

import 'package:diet_guard_app/screens/body_screen_data.dart';
import 'package:diet_guard_app/services/body_accuracy.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/services/body_prefs.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/services/body_trend.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/ui/macro_kind.dart';
import 'package:diet_guard_app/widgets/body/accuracy_card.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart';
import 'package:diet_guard_app/widgets/body/body_tile_grid.dart';
import 'package:diet_guard_app/widgets/body/goal_card.dart';
import 'package:diet_guard_app/widgets/body/ideal_weight_card.dart';
import 'package:diet_guard_app/widgets/body/weight_card.dart';
import 'package:material_ui/material_ui.dart';

/// Everything the goal-related tiles derive from the stored data.
class BodyDerived {
  /// Derives the state for [body] on [today], [logged] kcal per day.
  factory BodyDerived.of(
    BodyService body,
    Map<String, double> logged,
    DateTime today,
  ) {
    final bio = currentBiometrics(body, today);
    final target = effectiveTargetKg(body, bio);
    return BodyDerived._(
      body: body,
      bio: bio,
      bodyFat: body.latestBodyFat?.$2,
      exercise: bodyExercise(body, bio, today).$1,
      today: today,
      targetKg: target,
      reached: target != null && targetReached(body.weightSeries, target),
      accuracy: bodyAccuracy(body, bio, logged, today),
    );
  }

  BodyDerived._({
    required this.body,
    required this.bio,
    required this.bodyFat,
    required this.exercise,
    required this.today,
    required this.targetKg,
    required this.reached,
    required this.accuracy,
  });

  /// The service read.
  final BodyService body;

  /// The person, or null while the profile or weight is missing.
  final Biometrics? bio;

  /// The newest body fat %, or null.
  final double? bodyFat;

  /// Mean daily exercise per formula, or null.
  final Map<String, double>? exercise;

  /// The day everything is computed for.
  final DateTime today;

  /// The typed target weight, else the default; null without a person.
  final double? targetKg;

  /// The trend has reached [targetKg] (auto-maintain).
  final bool reached;

  /// The 28-day accuracy table, or null.
  final Accuracy? accuracy;

  /// The tile's headline: today's kcal target, or null.
  int? get goalKcal {
    final person = bio;
    if (person == null) return null;
    final bmr = tableBmr(person, bodyFat);
    return goalTarget(
      savedGoal(body),
      bmr.value!,
      bmr.name,
      exercise,
      calibratedTdee: calibratedTdee(accuracy, person),
      reached: reached,
    ).kcal;
  }

  /// Exercise recomputed for the goal row's "@ n kg".
  Map<String, double>? exerciseAt(double kg) {
    final person = bio;
    return bodyExercise(
      body,
      person == null ? null : bioAt(person, kg),
      today,
    ).$1;
  }
}

/// The goal tile: the goal row, or what is missing for it.
BodyTileSpec goalTile(BodyDerived d) {
  final goal = d.goalKcal;
  final bio = d.bio;
  return BodyTileSpec(
    semanticLabel: 'Daily calorie target',
    icon: Icons.flag,
    value: goal == null ? null : '$goal',
    valueIcon: goal == null ? null : MacroKind.kcal.icon,
    builder: (_) => bio == null
        ? BodySection(
            semanticLabel: 'Daily calorie target',
            children: [
              Row(
                children: [
                  for (final icon in bodyMissingIcons(d.body))
                    StatusCue(
                      kind: CueKind.warn,
                      icon: icon,
                      semanticLabel: bodyMissingNote(d.body),
                    ),
                ],
              ),
            ],
          )
        : GoalCard(
            bio: bio,
            exercise: d.exercise,
            exerciseAt: d.exerciseAt,
            bodyFatPct: d.bodyFat,
            accuracy: d.accuracy,
            reached: d.reached,
          ),
  );
}

/// The weight tile: entry, history chart, trend and projection.
BodyTileSpec weightTile(BodyDerived d, VoidCallback onChanged) {
  final weight = d.body.latestWeight?.$2;
  return BodyTileSpec(
    semanticLabel: 'Weight',
    icon: Icons.monitor_weight,
    value: weight == null ? null : formatKg(weight),
    builder: (_) => WeightCard(onChanged: onChanged, targetWeight: d.targetKg),
  );
}

/// The ideal-weight tile; its headline is the target weight.
BodyTileSpec idealTile(BodyDerived d, Biometrics bio, VoidCallback onChanged) {
  final target = d.targetKg;
  return BodyTileSpec(
    semanticLabel: 'Ideal weight',
    icon: Icons.balance,
    value: target == null ? null : formatG(target),
    valueIcon: target == null ? null : Icons.flag,
    builder: (_) => IdealWeightCard(bio: bio, onChanged: onChanged),
  );
}

/// The formula-accuracy tile.
BodyTileSpec accuracyTile(BodyDerived d) => BodyTileSpec(
  semanticLabel: 'Formula accuracy',
  icon: Icons.fact_check,
  value: d.accuracy == null ? null : whole(d.accuracy!.impliedTdee),
  valueIcon: d.accuracy == null ? null : Icons.balance,
  builder: (_) => AccuracyCard(accuracy: d.accuracy),
);
