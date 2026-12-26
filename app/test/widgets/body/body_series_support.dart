// Realistic Body data for the trend/projection/accuracy widget tests: a
// 169 cm, 30-year-old man (ideal-weight average 64.5 -> default target
// 65 kg) weighing in on most of the last 90 days while falling about
// 0.055 kg/day from ~73.8 to ~68.9 kg, with scale noise, and logging
// 2000-2300 kcal on most days. Seeded, so every run draws the same numbers.

import 'dart:convert';
import 'dart:math' as math;

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/local_time.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../services/body_test_support.dart';

/// Height of the test person, cm.
const double kuhyHeightCm = 169;

/// The test person at [kg].
Biometrics kuhyBio(double kg) => Biometrics(
  weightKg: kg,
  heightCm: kuhyHeightCm,
  ageYears: 30,
  isMale: true,
);

String _key(DateTime today, int back) =>
    localDateKey(DateTime(today.year, today.month, today.day - back));

/// 90 days of weigh-ins up to [today], oldest first (about 1 in 7 skipped).
List<(String, double)> kuhyWeights(DateTime today, {double perDay = 0.055}) {
  final rng = math.Random(7);
  return [
    for (var back = 89; back >= 0; back--)
      if (back == 0 || back == 89 || rng.nextInt(7) != 0)
        (
          _key(today, back),
          73.8 - perDay * (89 - back) + (rng.nextDouble() - 0.5) * 0.8,
        ),
  ];
}

/// Logged kcal per day for the 90 days before [today] (1 in 6 unlogged).
Map<String, double> kuhyKcal(DateTime today) {
  final rng = math.Random(11);
  return {
    for (var back = 90; back >= 1; back--)
      if (rng.nextInt(6) != 0)
        _key(today, back): 2000 + rng.nextInt(301).toDouble(),
  };
}

/// Stores the profile ([goal] optional, [targetKg] optional) and weights.
Future<void> seedKuhy(
  MemoryDocStore store,
  DateTime today, {
  Object? goal,
  double? targetKg,
  List<(String, double)>? weights,
}) async {
  const t = '2026-09-01T10:00:00+02:00';
  store.documents[BodyService.documentName] = jsonEncode({
    'profile': {
      'birth': {'v': localDateKey(DateTime(today.year - 30)), 't': t},
      'height_cm': {'v': kuhyHeightCm, 't': t},
      'sex': {'v': 'm', 't': t},
      if (goal != null) 'goal': {'v': goal, 't': t},
      if (targetKg != null) 'target_kg': {'v': targetKg, 't': t},
    },
    'weights': {
      for (final (day, kg) in weights ?? kuhyWeights(today))
        day: {'kg': kg, 'src': 'phone', 't': '${day}T07:00:00Z'},
    },
  });
  await BodyService.initForTesting(store);
  addTearDown(BodyService.resetForTesting);
}

/// Writes [kuhyKcal] into the food log, one entry per day.
Future<void> seedKuhyLog(DateTime today) =>
    LogStorageService.instance.writeLog({
      for (final MapEntry(key: day, value: kcal) in kuhyKcal(today).entries)
        day: [
          FoodEntry(
            time: '${day}T12:00:00',
            desc: 'meal',
            grams: 500,
            kcal: kcal,
            proteinG: 100,
            carbsG: 200,
            fatG: 70,
            source: 'manual',
            id: 'id-$day',
          ),
        ],
    });
