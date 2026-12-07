/// Weight trend, the projection to the target weight, and auto-maintain.
///
/// * **Trend**: the Hacker's Diet moving average: every calendar day from
///   the first weigh-in to the last, gaps linearly interpolated,
///   `trend += 10 % x (weight - trend)`.
/// * **Rate**: a least-squares line through the weigh-ins of the selected
///   chart range, with the slope's standard error (95 % band = 1.96 SE).
/// * **Projection**: Hall's energy-balance rule (Hall et al. 2011, *Lancet*
///   378:826; the NIH Body Weight Planner): each kg lost lowers expenditure by
///   about 24 kcal/day, so weight approaches an equilibrium exponentially:
///   `W(t) = W0 - r0 x tau x (1 - e^(-t / tau))`, `tau = 7700 / 24` days.
/// * **Auto-maintain**: a walk over the whole trend -- maintain once it
///   reaches the target, back to lose when more than 1 kg above.
///
/// Port of `diet_guard/_body_trend.py`, gated by the shared
/// `tests/fixtures/body_trend.json`.
library;

import 'dart:math' as math;

import 'package:diet_guard_app/services/body_energy.dart';

const double _trendAlpha = 0.1;

/// Hall 2011: ~100 kJ/day less expenditure per kg lost.
const double adaptKcalPerKg = 24;

/// The time constant of the approach to equilibrium, days.
const double tauDays = kcalPerKg / adaptKcalPerKg;

/// The projection is drawn at most this far ahead.
const int horizonDays = 730;

const double _z95 = 1.96;

/// How far above the target the trend must climb to leave maintain.
const double reachedHysteresisKg = 1;

const int _minFitPoints = 3;
const int _msPerDay = 86400000;

int _ordinal(String day) =>
    DateTime.parse('${day}T00:00:00Z').millisecondsSinceEpoch ~/ _msPerDay;

String _day(int ordinal) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    ordinal * _msPerDay,
    isUtc: true,
  );
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

/// The day [days] after [day] (`YYYY-MM-DD`).
String addDays(String day, int days) => _day(_ordinal(day) + days);

/// Whole days from [from] to [to] (`YYYY-MM-DD`).
int daysBetween(String from, String to) => _ordinal(to) - _ordinal(from);

/// One `(day, trend kg)` per calendar day, first weigh-in to last.
List<(String, double)> dailyTrend(List<(String, double)> series) {
  if (series.isEmpty) return const [];
  var trend = series.first.$2;
  final out = <(String, double)>[(series.first.$1, trend)];
  for (var i = 0; i + 1 < series.length; i++) {
    final (dayA, kgA) = series[i];
    final (dayB, kgB) = series[i + 1];
    final start = _ordinal(dayA);
    final gap = _ordinal(dayB) - start;
    for (var step = 1; step <= gap; step++) {
      final weight = kgA + (kgB - kgA) * step / gap;
      trend += _trendAlpha * (weight - trend);
      out.add((_day(start + step), trend));
    }
  }
  return out;
}

/// A least-squares line through weigh-ins: kg/day and its standard error.
class Fit {
  /// Creates a fit.
  const Fit(this.slope, this.se, this.n);

  /// kg per day (negative = losing).
  final double slope;

  /// Standard error of [slope].
  final double se;

  /// Points fitted.
  final int n;
}

/// The OLS slope (kg/day) of [series]; null under three points.
Fit? fitRate(List<(String, double)> series) {
  final n = series.length;
  if (n < _minFitPoints) return null;
  final first = _ordinal(series.first.$1);
  final xs = [for (final (day, _) in series) (_ordinal(day) - first) * 1.0];
  final ys = [for (final (_, kg) in series) kg];
  final meanX = xs.fold<double>(0, (a, b) => a + b) / n;
  final meanY = ys.fold<double>(0, (a, b) => a + b) / n;
  var sxx = 0.0;
  var sxy = 0.0;
  for (var i = 0; i < n; i++) {
    sxx += (xs[i] - meanX) * (xs[i] - meanX);
    sxy += (xs[i] - meanX) * (ys[i] - meanY);
  }
  if (sxx <= 0) return null;
  final slope = sxy / sxx;
  var sse = 0.0;
  for (var i = 0; i < n; i++) {
    final residual = ys[i] - (meanY + slope * (xs[i] - meanX));
    sse += residual * residual;
  }
  return Fit(slope, math.sqrt(sse / (n - 2) / sxx), n);
}

/// Hall's projected weight [days] after [startKg] losing [rate] kg/day.
double weightAt(double startKg, double rate, double days) =>
    startKg - rate * tauDays * (1.0 - math.exp(-days / tauDays));

/// Days until [target] at [rate] kg/day lost; null when never.
double? daysToTarget(double startKg, double rate, double target) {
  if (startKg <= target) return 0;
  if (rate <= 0) return null;
  final fraction = (startKg - target) / (rate * tauDays);
  if (fraction >= 1) return null;
  return -tauDays * math.log(1.0 - fraction);
}

/// Where the trend is heading, from the last weigh-in.
class Projection {
  /// Creates a projection.
  const Projection({
    required this.startDay,
    required this.startKg,
    required this.rate,
    required this.rateSlow,
    required this.rateFast,
    required this.days,
    required this.daysSlow,
    required this.daysFast,
    required this.reached,
  });

  /// The last weigh-in (day 0).
  final String startDay;

  /// The trend that day.
  final double startKg;

  /// kg/day lost now (negative = gaining).
  final double rate;

  /// The 95 % band's slow edge.
  final double rateSlow;

  /// The 95 % band's fast edge.
  final double rateFast;

  /// Days to the target at [rate]; null = not on track.
  final double? days;

  /// Days at [rateSlow]; null = never.
  final double? daysSlow;

  /// Days at [rateFast]; null = never.
  final double? daysFast;

  /// The trend is already at or under the target.
  final bool reached;

  /// The calendar day [days] (rounded up) after [startDay].
  String dayAfter(double days) => addDays(startDay, days.ceil());
}

/// Projects the trend of [full] to [target], rate fitted on [inRange].
Projection? project(
  List<(String, double)> full,
  List<(String, double)> inRange,
  double target,
) {
  final trend = dailyTrend(full);
  final fit = fitRate(inRange);
  if (trend.isEmpty || fit == null) return null;
  final (startDay, startKg) = trend.last;
  final rate = -fit.slope;
  final slow = rate - _z95 * fit.se;
  final fast = rate + _z95 * fit.se;
  return Projection(
    startDay: startDay,
    startKg: startKg,
    rate: rate,
    rateSlow: slow,
    rateFast: fast,
    days: daysToTarget(startKg, rate, target),
    daysSlow: daysToTarget(startKg, slow, target),
    daysFast: daysToTarget(startKg, fast, target),
    reached: startKg <= target,
  );
}

/// Whether auto-maintain is on: the trend hit [target] and stayed within
/// [reachedHysteresisKg] of it since.
bool targetReached(List<(String, double)> full, double target) {
  var reached = false;
  for (final (_, kg) in dailyTrend(full)) {
    if (!reached && kg <= target) {
      reached = true;
    } else if (reached && kg > target + reachedHysteresisKg) {
      reached = false;
    }
  }
  return reached;
}
