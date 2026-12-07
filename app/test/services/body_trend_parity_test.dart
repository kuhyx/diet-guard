/// The Dart half of the trend / prediction / accuracy parity gate.
///
/// `diet_guard/tests/test_body_trend.py` holds the Python half; both read
/// `tests/fixtures/body_trend.json` (built by
/// `scripts/build_body_trend_fixture.py`), so the PC and the phone draw the
/// same trend, predict the same date and print the same accuracy table.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard_app/services/activity_kcal.dart';
import 'package:diet_guard_app/services/body_accuracy.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_trend.dart';
import 'package:diet_guard_app/widgets/body/weight_chart.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _load() {
  var dir = Directory.current;
  while (!File('${dir.path}/pubspec.yaml').existsSync()) {
    dir = dir.parent;
  }
  return jsonDecode(
        File(
          '${dir.parent.path}/tests/fixtures/body_trend.json',
        ).readAsStringSync(),
      )
      as Map<String, dynamic>;
}

void _close(Object? actual, Object? expected, String what) {
  if (expected == null) {
    expect(actual, isNull, reason: what);
    return;
  }
  expect(actual, isNotNull, reason: what);
  expect(
    actual! as num,
    closeTo((expected as num).toDouble(), 1e-9),
    reason: what,
  );
}

List<(String, double)> _pairs(List<dynamic> raw) => [
  for (final p in raw)
    ((p as List<dynamic>)[0] as String, (p[1] as num).toDouble()),
];

Biometrics _bio(Map<String, dynamic> raw, [double? kg]) => Biometrics(
  weightKg: kg ?? (raw['weight_kg'] as num).toDouble(),
  heightCm: (raw['height_cm'] as num).toDouble(),
  ageYears: (raw['age_years'] as num).toDouble(),
  isMale: raw['is_male'] as bool,
);

void _sameAccuracy(Accuracy? acc, Map<String, dynamic>? raw, String what) {
  if (raw == null) {
    expect(acc, isNull, reason: what);
    return;
  }
  expect(acc, isNotNull, reason: what);
  expect(acc!.days, raw['days'], reason: what);
  expect(acc.weighedDays, raw['weighed_days'], reason: what);
  _close(acc.actualKg, raw['actual_kg'], '$what actual');
  _close(acc.impliedTdee, raw['implied_tdee'], '$what implied');
  _close(acc.meanKg, raw['mean_kg'], '$what mean');
  expect(acc.closest, raw['closest'], reason: what);
  expect(acc.calibratedOk, raw['calibrated_ok'], reason: what);
  final checks = raw['checks'] as List<dynamic>;
  expect(acc.checks.length, checks.length, reason: what);
  for (var i = 0; i < checks.length; i++) {
    final row = checks[i] as Map<String, dynamic>;
    expect(acc.checks[i].choice, row['choice'], reason: what);
    _close(acc.checks[i].tdee, row['tdee'], '$what ${row['choice']} tdee');
    _close(
      acc.checks[i].predictedKg,
      row['predicted_kg'],
      '$what ${row['choice']} kg',
    );
  }
}

void main() {
  final fixture = _load();
  final today = DateTime.parse(fixture['today'] as String);
  final bio = fixture['bio'] as Map<String, dynamic>;

  for (final raw in fixture['cases'] as List<dynamic>) {
    final c = raw as Map<String, dynamic>;
    final name = c['name'] as String;
    final series = _pairs(c['series'] as List<dynamic>);
    test('$name: trend, fits, projections, auto-maintain', () {
      final trend = dailyTrend(series);
      final expected = c['trend'] as List<dynamic>;
      expect(trend.length, expected.length);
      for (var i = 0; i < trend.length; i++) {
        final row = expected[i] as List<dynamic>;
        expect(trend[i].$1, row[0]);
        _close(trend[i].$2, row[1], 'trend ${row[0]}');
      }
      (c['fits'] as Map<String, dynamic>).forEach((key, value) {
        final days = key == 'None' ? null : int.parse(key);
        final fit = fitRate(seriesInRange(series, days, today));
        if (value == null) {
          expect(fit, isNull);
          return;
        }
        final row = value as Map<String, dynamic>;
        _close(fit!.slope, row['slope'], 'slope $key');
        _close(fit.se, row['se'], 'se $key');
        expect(fit.n, row['n']);
      });
      for (final raw in c['projections'] as List<dynamic>) {
        final row = raw as Map<String, dynamic>;
        final what = 'range ${row['range']} target ${row['target']}';
        final target = (row['target'] as num).toDouble();
        final proj = project(
          series,
          seriesInRange(series, row['range'] as int?, today),
          target,
        );
        final expected = row['projection'] as Map<String, dynamic>?;
        if (expected == null) {
          expect(proj, isNull, reason: what);
          continue;
        }
        expect(proj!.startDay, expected['start_day'], reason: what);
        for (final (field, value) in [
          ('start_kg', proj.startKg),
          ('rate', proj.rate),
          ('rate_slow', proj.rateSlow),
          ('rate_fast', proj.rateFast),
          ('days', proj.days),
          ('days_slow', proj.daysSlow),
          ('days_fast', proj.daysFast),
        ]) {
          _close(value, expected[field], '$what $field');
        }
        expect(proj.reached, expected['reached'], reason: what);
        final days = proj.days;
        expect(days == null ? null : proj.dayAfter(days), row['date']);
      }
      (c['reached'] as Map<String, dynamic>).forEach((target, value) {
        expect(targetReached(series, double.parse(target)), value);
      });
    });
  }

  test('Hall weight curve and the default target', () {
    for (final raw in fixture['weight_at'] as List<dynamic>) {
      final row = raw as List<dynamic>;
      _close(
        weightAt(
          (row[0] as num).toDouble(),
          (row[1] as num).toDouble(),
          (row[2] as num).toDouble(),
        ),
        row[3],
        'weightAt $row',
      );
    }
    for (final raw in fixture['default_target_kg'] as List<dynamic>) {
      final row = raw as List<dynamic>;
      _close(
        defaultTargetKg(_bio(row[0] as Map<String, dynamic>)),
        row[1],
        'target',
      );
    }
  });

  test('accuracy table and calibrated TDEE', () {
    final weights = _pairs(
      ((fixture['cases'] as List<dynamic>).first
              as Map<String, dynamic>)['series']
          as List<dynamic>,
    );
    final kcal = (fixture['kcal'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, (v as num).toDouble()),
    );
    final sessions = [
      for (final raw in fixture['sessions'] as List<dynamic>)
        Session.fromWire(raw as Map<String, dynamic>)!,
    ];
    final steps = (fixture['steps'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, v as int),
    );
    for (final raw in fixture['accuracies'] as List<dynamic>) {
      final row = raw as Map<String, dynamic>;
      final withActivity = row['with_activity'] as bool;
      final fat = (row['body_fat_pct'] as num?)?.toDouble();
      final what = 'fat=$fat activity=$withActivity';
      final acc = accuracy(
        weights: weights,
        kcalByDay: kcal,
        bio: _bio(bio),
        bodyFatPct: fat,
        sessions: withActivity ? sessions : const [],
        stepsByDay: withActivity ? steps : const {},
        today: today,
      );
      _sameAccuracy(acc, row['accuracy'] as Map<String, dynamic>?, what);
      (row['calibrated'] as Map<String, dynamic>).forEach((kg, value) {
        _close(
          calibratedTdee(acc, _bio(bio, double.parse(kg))),
          value,
          '$what calibrated $kg',
        );
      });
    }
    final sparse = {
      for (final e in kcal.entries)
        if (e.key.compareTo('2026-11-30') >= 0) e.key: e.value,
    };
    _sameAccuracy(
      accuracy(
        weights: weights,
        kcalByDay: sparse,
        bio: _bio(bio),
        bodyFatPct: null,
        sessions: const [],
        stepsByDay: const {},
        today: today,
      ),
      fixture['sparse_accuracy'] as Map<String, dynamic>?,
      'sparse',
    );
    expect(
      accuracy(
        weights: weights,
        kcalByDay: const {},
        bio: _bio(bio),
        bodyFatPct: null,
        sessions: const [],
        stepsByDay: const {},
        today: today,
      ),
      isNull,
    );
  });
}
