/// Where each line and dot of the weight graph goes; the window only draws
/// them. The Python twins are `_gatelock_body_graph.py` and
/// `_gatelock_body_projection.py`; the places must be the same.
library;

import 'dart:math' as math;

import 'package:diet_guard/services/body_trend.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/gate/body_glyphs.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:python_compat/python_compat.dart';

/// The spans of time that the graph offers, in days.
const List<(String, int?)> kGraphRanges = [
  ('30', 30),
  ('90', 90),
  ('365', 365),
  (Sign.infinite, null),
];

const int _ticks = 4;
const int _samples = 48;
const double _minSpanKg = 2;
const double _bandReachKg = 5;
const double _padFraction = 0.1;

/// A place in the graph, from the top left.
typedef Spot = (double x, double y);

/// The days that a line goes on, and the weight then.
typedef _Curve = List<(double, double)>;

/// The values that are not older than [days] before [today].
Map<String, double> inRange(
  Map<String, double> values,
  DateTime today,
  int? days,
) {
  if (days == null) return values;
  final first = '${Day.of(today) - days}';
  return {
    for (final MapEntry(:key, :value) in values.entries)
      if (key.compareTo(first) >= 0) key: value,
  };
}

/// The size of the graph with its margins.
class GraphBox {
  /// A graph of [width] by [height].
  const new(this.width, this.height);

  /// The width with the margins.
  final double width;

  /// The height with the margins.
  final double height;

  /// The margin for the weights.
  static const double left = 56;

  /// The margin behind the last day.
  static const double right = 16;

  /// The margin over the highest weight.
  static const double top = 16;

  /// The margin for the days.
  static const double bottom = 28;

  /// The place of [part] (0 to 1) of the way to the right.
  double x(double part) => left + part * (width - left - right);

  /// The place of [part] (0 to 1) of the way up.
  double y(double part) => height - bottom - part * (height - top - bottom);
}

/// The lines for what comes: the target and the way there.
class _Overlay {
  factory of(Outlook outlook, String firstDay) {
    final trend = [
      for (final point in outlook.trend)
        if (point.$1.compareTo(firstDay) >= 0) point,
    ];
    final (line, target) = (outlook.projection, outlook.targetKg);
    if (line == null || target == null) {
      return _Overlay._(trend: trend, target: target, startDay: firstDay);
    }
    final days = line.days;
    final isFar = days != null && days > horizonDays;
    final end = line.reached ? null : (isFar ? horizonDays.toDouble() : days);
    _Curve curve(double rate) => end == null
        ? const []
        : [
            for (var i = 0; i <= _samples; i++)
              (
                end * i / _samples,
                weightAt(line.startKg, rate, end * i / _samples),
              ),
          ];
    return _Overlay._(
      trend: trend,
      target: target,
      startDay: line.startDay,
      central: curve(line.rate),
      slow: curve(line.rateSlow),
      fast: curve(line.rateFast),
      marker: isFar ? null : end,
      cue: line.reached
          ? kReachedSign
          : days == null
          ? kOffTrackSign
          : isFar
          ? kFarText
          : null,
    );
  }

  const new _({
    required this.trend,
    required this.target,
    required this.startDay,
    this.central = const [],
    this.slow = const [],
    this.fast = const [],
    this.marker,
    this.cue,
  });

  final List<(String, double)> trend;
  final double? target;
  final String startDay;
  final _Curve central;
  final _Curve slow;
  final _Curve fast;
  final double? marker;
  final String? cue;

  /// The weights that the graph must have room for.
  List<double> get values => [
    for (final (_, kg) in trend) kg,
    for (final curve in [central, slow, fast])
      for (final (_, kg) in curve) kg,
    if (target case final kg? when central.isNotEmpty || cue == kReachedSign)
      kg,
  ];

  /// How many days the graph goes on after [lastDay].
  double endAfter(String lastDay) {
    if (central.isEmpty) return 0;
    final lead = daysBetween(lastDay, startDay);
    return math.max((lead + central.last.$1).ceil(), 0).toDouble();
  }
}

/// The lowest and the highest weight of the graph.
(double, double) _spanOf(List<double> values, (double, double)? healthy) {
  var low = values.reduce(math.min);
  var high = values.reduce(math.max);
  if (healthy != null) {
    for (final edge in [healthy.$1, healthy.$2]) {
      if (low - _bandReachKg <= edge && edge <= high + _bandReachKg) {
        low = math.min(low, edge);
        high = math.max(high, edge);
      }
    }
  }
  final pad = math.max((high - low) * _padFraction, _minSpanKg / 2);
  return (low - pad, high + pad);
}

/// Everything that the graph draws.
class WeightGraph {
  factory _(
    Map<String, double> values,
    GraphBox box,
    (double, double)? healthy,
    _Overlay? overlay,
  ) {
    final days = values.keys.toList();
    final (low, high) = _spanOf([
      ...values.values,
      ...?overlay?.values,
    ], healthy);
    final length =
        daysBetween(days.first, days.last) +
        (overlay?.endAfter(days.last) ?? 0);
    double y(double kg) => box.y((kg - low) / (high - low));
    double x(String day, [double plus = 0]) => length <= 0
        ? box.x(0.5)
        : box.x((daysBetween(days.first, day) + plus) / length);
    List<Spot> spots(_Curve curve) => [
      for (final (after, kg) in curve) (x(overlay!.startDay, after), y(kg)),
    ];
    final target = overlay?.target;
    final marker = overlay?.marker;
    return WeightGraph.at(
      box: box,
      band: healthy == null || healthy.$1 >= high || healthy.$2 <= low
          ? null
          : (y(math.min(healthy.$2, high)), y(math.max(healthy.$1, low))),
      ticks: [
        for (var i = 0; i <= _ticks; i++)
          if (low + (high - low) * i / _ticks case final kg)
            (y(kg), pythonFixed(kg, 1)),
      ],
      points: [
        for (final MapEntry(key: day, value: kg) in values.entries)
          (x(day), y(kg)),
      ],
      firstDay: days.first,
      lastDay: addDays(days.first, length.ceil()),
      hasOutlook: overlay != null,
      fan: [
        ...spots(overlay?.fast ?? const []),
        ...spots(overlay?.slow ?? const []).reversed,
      ],
      targetY: target != null && low <= target && target <= high
          ? y(target)
          : null,
      trend: [
        for (final (day, kg) in overlay?.trend ?? const <(String, double)>[])
          (x(day), y(kg)),
      ],
      central: spots(overlay?.central ?? const []),
      marker: target == null || marker == null
          ? null
          : (
              at: (x(overlay!.startDay, marker), y(target)),
              label: _dayAndMonth(addDays(overlay.startDay, marker.ceil())),
            ),
      cue: overlay?.cue,
    );
  }

  /// A graph with everything in its place.
  const new at({
    required this.box,
    required this.band,
    required this.ticks,
    required this.points,
    required this.firstDay,
    required this.lastDay,
    required this.hasOutlook,
    required this.fan,
    required this.targetY,
    required this.trend,
    required this.central,
    required this.marker,
    required this.cue,
  });

  /// The graph of [values] by day, sorted; null when there are none.
  static WeightGraph? of(
    Map<String, double> values,
    GraphBox box, {
    (double, double)? healthy,
    Outlook? outlook,
  }) => values.isEmpty
      ? null
      : WeightGraph._(
          values,
          box,
          healthy,
          outlook == null ? null : _Overlay.of(outlook, values.keys.first),
        );

  static String _dayAndMonth(String iso) =>
      '${iso.substring(8)}.${iso.substring(5, 7)}';

  /// The size.
  final GraphBox box;

  /// The top and the bottom of the healthy weights.
  final (double, double)? band;

  /// The lines across, with their weights.
  final List<(double, String)> ticks;

  /// The values.
  final List<Spot> points;

  /// The day on the left.
  final String firstDay;

  /// The day on the right.
  final String lastDay;

  /// Whether the trend is the main line, not the one through [points].
  final bool hasOutlook;

  /// The area between the fastest and the slowest way to the target.
  final List<Spot> fan;

  /// The line of the target weight.
  final double? targetY;

  /// The trend.
  final List<Spot> trend;

  /// The way to the target.
  final List<Spot> central;

  /// Where the target is reached, and the day.
  final ({Spot at, String label})? marker;

  /// What to say in the corner.
  final String? cue;
}
