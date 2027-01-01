/// Everything the body report shows, computed once from the stored files.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/services/activity_kcal.dart';
import 'package:diet_guard/services/body_accuracy.dart';
import 'package:diet_guard/services/body_calc.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/body_steps.dart';
import 'package:diet_guard/services/body_trend.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:python_compat/python_compat.dart';

/// The budget when none is set.
const int kDefaultTargetKcal = 2200;

/// How far back the trend line is fitted, in days.
const int kDefaultRangeDays = 90;

/// The daily budget, or the default while there is none.
int budgetOrDefault(DietHome home) {
  try {
    return BudgetStore(home).daily();
  } on BudgetError {
    return kDefaultTargetKcal;
  }
}

/// What was eaten on each day of the log.
Map<String, double> kcalByDay(DietHome home) => {
  for (final MapEntry(:key, :value) in FoodLog(home).load().entries)
    key: pythonSum(value.map(entryKcal)),
};

/// Where the weight is going.
class Outlook {
  /// Creates the outlook.
  const new({
    required this.targetKg,
    required this.targetIsDefault,
    required this.trend,
    required this.projection,
    required this.reached,
    required this.accuracy,
    required this.rangeDays,
    required this.fitPoints,
  });

  /// The target weight.
  final double? targetKg;

  /// Whether nobody typed the target.
  final bool targetIsDefault;

  /// The smoothed weight of every day.
  final List<(String, double)> trend;

  /// When the target comes; null without enough weigh-ins.
  final Projection? projection;

  /// Whether the trend has been at the target and has not left it.
  final bool reached;

  /// How well the formulas fit the log.
  final Accuracy? accuracy;

  /// How many days the line is fitted on; null is all of them.
  final int? rangeDays;

  /// How many weigh-ins the line is fitted on.
  final int fitPoints;

  /// The smoothed weight of today.
  double? get trendKg => trend.lastOrNull?.$2;

  /// Whether the target is too far away for a date.
  bool get beyondHorizon => switch (projection?.days) {
    final days? => days > horizonDays,
    null => false,
  };

  /// Where the weight settles at this rate.
  double? get equilibriumKg => switch (projection) {
    final line? => line.startKg - line.rate * tauDays,
    null => null,
  };
}

/// The numbers that need a full profile and a weight.
class BodyNumbers {
  /// Creates the numbers.
  const new({
    required this.bio,
    required this.bmi,
    required this.ideal,
    required this.healthy,
    required this.bmr,
    required this.target,
    required this.atKg,
    required this.calibratedKcal,
  });

  /// Weight, height, age and sex.
  final Biometrics bio;

  /// The body mass index.
  final BmiReport bmi;

  /// The ideal weights.
  final List<Formula> ideal;

  /// The healthy weights, from and to.
  final (double, double) healthy;

  /// The resting burn by each formula.
  final List<Formula> bmr;

  /// The kcal to eat.
  final Target target;

  /// The weight the target is computed at.
  final double atKg;

  /// The maintenance that the log itself shows.
  final double? calibratedKcal;
}

/// The exercise of the last days.
typedef ExerciseSummary = ({
  Map<String, double> means,
  double stepsKcal,
  int days,
});

/// Everything the report shows.
class BodyView {
  /// Creates the view.
  const new({
    required this.profile,
    required this.goal,
    required this.weights,
    required this.bodyFats,
    required this.steps,
    required this.sessions,
    required this.activityStamp,
    required this.exercise,
    required this.numbers,
    required this.outlook,
  });

  /// Computes the view for [today] from the files of [home].
  factory of(
    DietHome home, {
    required DateTime today,
    Goal? goal,
    double? atKg,
    int? days = kDefaultRangeDays,
  }) {
    final store = BodyStore(home);
    final chosen = goal ?? store.savedGoal();
    final weights = store.weights();
    final fats = store.bodyFats();
    final fat = fats.values.lastOrNull;
    final steps = store.dailySteps();
    final (:sessions, :stamp) = store.activity();
    final profile = store.profile();
    final weight = weights.values.lastOrNull;
    final bio = weight == null ? null : profile.biometrics(weight, today);
    final series = [
      for (final MapEntry(:key, :value) in weights.entries) (key, value),
    ];
    final outlook = series.isEmpty
        ? null
        : _outlook(
            series,
            today,
            days,
            store.savedTargetKg(),
            bio,
            bio == null
                ? null
                : accuracy(
                    weights: series,
                    kcalByDay: kcalByDay(home),
                    bio: bio,
                    bodyFatPct: fat,
                    sessions: sessions,
                    stepsByDay: steps,
                    today: today,
                  ),
          );
    final moved = stamp != null || steps.isNotEmpty;
    ExerciseSummary? exerciseAt(Biometrics at) =>
        moved ? _exercise(at, sessions, steps, today) : null;
    return BodyView(
      profile: profile,
      goal: chosen,
      weights: weights,
      bodyFats: fats,
      steps: steps,
      sessions: sessions,
      activityStamp: stamp,
      exercise: bio == null ? null : exerciseAt(bio),
      numbers: bio == null
          ? null
          : _numbers(bio, atKg, fat, chosen, outlook, exerciseAt),
      outlook: outlook,
    );
  }

  /// The profile.
  final Profile profile;

  /// The goal the target is for.
  final Goal goal;

  /// The weigh-ins by day.
  final Map<String, double> weights;

  /// The body-fat readings by day.
  final Map<String, double> bodyFats;

  /// The steps by day.
  final Map<String, int> steps;

  /// The workouts.
  final List<Session> sessions;

  /// When the workouts were published.
  final String? activityStamp;

  /// The exercise of the last days.
  final ExerciseSummary? exercise;

  /// The numbers; null while the profile or the weight is missing.
  final BodyNumbers? numbers;

  /// Where the weight is going; null without a weigh-in.
  final Outlook? outlook;

  /// The last weight.
  double? get weight => weights.values.lastOrNull;
}

Outlook _outlook(
  List<(String, double)> series,
  DateTime today,
  int? days,
  double? typedKg,
  Biometrics? bio,
  Accuracy? accuracy,
) {
  final target = typedKg ?? (bio == null ? null : defaultTargetKg(bio));
  final first = days == null ? '' : '${Day.of(today) - days}';
  final fitted = [
    for (final point in series)
      if (point.$1.compareTo(first) >= 0) point,
  ];
  return Outlook(
    targetKg: target,
    targetIsDefault: typedKg == null,
    trend: dailyTrend(series),
    projection: target == null ? null : project(series, fitted, target),
    reached: target != null && targetReached(series, target),
    accuracy: accuracy,
    rangeDays: days,
    fitPoints: fitted.length,
  );
}

BodyNumbers _numbers(
  Biometrics bio,
  double? atKg,
  double? fat,
  Goal goal,
  Outlook? outlook,
  ExerciseSummary? Function(Biometrics) exerciseAt,
) {
  final at = atKg == null
      ? bio
      : Biometrics(
          weightKg: atKg,
          heightCm: bio.heightCm,
          ageYears: bio.ageYears,
          isMale: bio.isMale,
        );
  final bmr = tableBmr(at, fat);
  final measured = calibratedTdee(outlook?.accuracy, at);
  return BodyNumbers(
    bio: bio,
    bmi: bmiReport(bio),
    ideal: idealWeights(bio),
    healthy: healthyRange(bio),
    bmr: bmrFormulas(bio, fat),
    target: goalTarget(
      goal,
      bmr.value ?? 0,
      bmr.name,
      exerciseAt(at)?.means,
      calibratedTdee: measured,
      reached: outlook?.reached ?? false,
    ),
    atKg: at.weightKg,
    calibratedKcal: measured,
  );
}

ExerciseSummary _exercise(
  Biometrics bio,
  List<Session> sessions,
  Map<String, int> steps,
  DateTime today,
) {
  final byDay = steps.map((day, n) => MapEntry(day, stepKcal(n, bio)));
  final days = windowDays(sessions, today, byDay);
  final first = '${Day.of(today) - days}';
  final last = localDateKey(today);
  final inWindow = pythonSum([
    for (final MapEntry(key: day, value: kcal) in byDay.entries)
      if (day.compareTo(first) >= 0 && day.compareTo(last) < 0) kcal,
  ]);
  return (
    means: dailyExercise(sessions, bio.weightKg, today, byDay),
    stepsKcal: days == 0 ? 0 : inWindow / days,
    days: days,
  );
}
