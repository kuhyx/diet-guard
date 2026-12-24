/// The weight chart's look ahead: the dashed Hall curve from the last
/// weigh-in to the target, the 95 % band around it, and the caption under
/// the chart (target, predicted date and its range, or a cue why there is
/// none). The numbers come from `body_trend.dart`; this only draws them.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/body_energy.dart' show formatG;
import 'package:diet_guard_app/services/body_trend.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

/// What the chart can say about reaching the target.
enum ProjectionState {
  /// Too few weigh-ins in range to fit a rate.
  none,

  /// A date within [horizonDays].
  onTrack,

  /// Reached, but later than [horizonDays]: drawn to the 2-year mark.
  beyondHorizon,

  /// Never at the current rate (gaining, flat, or levelling off above it).
  notOnTrack,

  /// The trend is already at or under the target.
  reached,
}

const int _samples = 48;
const int _daysPerYear = 365;

/// Painted instead of a date past [horizonDays].
const String beyondHorizonLabel = '> 2 y';

/// The projection, resolved to chart coordinates.
class ChartProjection {
  /// Resolves [projection] (null = no fit) for an x axis given by [x].
  factory ChartProjection.of(
    Projection? projection,
    double Function(String day) x,
  ) {
    final p = projection;
    if (p == null) return const ChartProjection._(ProjectionState.none);
    if (p.reached) return const ChartProjection._(ProjectionState.reached);
    final days = p.days;
    if (days == null) {
      return const ChartProjection._(ProjectionState.notOnTrack);
    }
    final beyond = days > horizonDays;
    final end = beyond ? horizonDays.toDouble() : days;
    final x0 = x(p.startDay);
    List<FlSpot> curve(double rate) => [
      for (var i = 0; i <= _samples; i++)
        FlSpot(
          x0 + end * i / _samples,
          weightAt(p.startKg, rate, end * i / _samples),
        ),
    ];
    return ChartProjection._(
      beyond ? ProjectionState.beyondHorizon : ProjectionState.onTrack,
      line: curve(p.rate),
      slow: curve(p.rateSlow),
      fast: curve(p.rateFast),
      endX: x0 + end,
      date: beyond ? beyondHorizonLabel : _date(p, days),
      range: _range(_date(p, p.daysFast), _date(p, p.daysSlow)),
    );
  }

  const ChartProjection._(
    this.state, {
    this.line = const [],
    this.slow = const [],
    this.fast = const [],
    this.endX,
    this.date,
    this.range,
  });

  /// What there is to show.
  final ProjectionState state;

  /// The dashed curve at the fitted rate.
  final List<FlSpot> line;

  /// The band's slow edge.
  final List<FlSpot> slow;

  /// The band's fast edge.
  final List<FlSpot> fast;

  /// Where the dashed curve ends (the date marker), or null.
  final double? endX;

  /// The predicted day as `dd.mm` (`dd.mm.yy` over a year ahead), or
  /// [beyondHorizonLabel].
  final String? date;

  /// The 95 % range of [date], fast edge first.
  final String? range;

  /// Whether a dashed curve is drawn.
  bool get drawn => line.isNotEmpty;
}

String _date(Projection p, double? days) {
  if (days == null || days > horizonDays) return beyondHorizonLabel;
  final day = DateTime.parse(p.dayAfter(days));
  String two(int v) => v.toString().padLeft(2, '0');
  final base = '${two(day.day)}.${two(day.month)}';
  return days > _daysPerYear ? '$base.${two(day.year % 100)}' : base;
}

String _range(String fast, String slow) => fast == slow ? fast : '$fast–$slow';

/// The band edges then the dashed curve, to append after the data lines.
List<LineChartBarData> projectionBars(ChartProjection cp, ColorScheme scheme) {
  if (!cp.drawn) return const [];
  LineChartBarData edge(List<FlSpot> spots) => LineChartBarData(
    spots: spots,
    color: Colors.transparent,
    barWidth: 0,
    dotData: const FlDotData(show: false),
  );
  return [
    edge(cp.slow),
    edge(cp.fast),
    LineChartBarData(
      spots: cp.line,
      color: scheme.primary,
      barWidth: 2,
      dashArray: const [6, 4],
      dotData: const FlDotData(show: false),
    ),
  ];
}

/// The target line, plus the date marker when the curve is drawn.
ExtraLinesData projectionLines(
  ChartProjection cp,
  double? target,
  ColorScheme scheme,
) {
  final endX = cp.endX;
  final style = TextStyle(
    color: scheme.onSurfaceVariant,
    fontSize: AppTextSize.caption,
  );
  return ExtraLinesData(
    horizontalLines: [
      if (target != null)
        HorizontalLine(
          y: target,
          color: scheme.onSurfaceVariant,
          strokeWidth: 1.5,
          dashArray: const [2, 3],
          label: HorizontalLineLabel(
            show: true,
            style: style,
            labelResolver: (_) => '${formatG(target)} kg',
          ),
        ),
    ],
    verticalLines: [
      if (endX != null)
        VerticalLine(
          x: endX,
          color: scheme.onSurfaceVariant,
          strokeWidth: 1,
          dashArray: const [2, 3],
          label: VerticalLineLabel(
            show: true,
            alignment: Alignment.topLeft,
            style: style.copyWith(fontWeight: FontWeight.w700),
            labelResolver: (_) => cp.date ?? '',
          ),
        ),
    ],
  );
}

/// Under the chart: flag + target, then the date and its range, or a cue.
class ProjectionCaption extends StatelessWidget {
  /// Creates the caption for [cp] towards [target] kg.
  const ProjectionCaption({required this.cp, required this.target, super.key});

  /// The resolved projection.
  final ChartProjection cp;

  /// The target weight.
  final double target;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      children: [
        Icon(
          Icons.flag,
          size: 18,
          color: scheme.secondary,
          semanticLabel: 'Target weight',
        ),
        Text('${formatG(target)} kg'),
        ...switch (cp.state) {
          ProjectionState.none => const <Widget>[],
          ProjectionState.reached => const [
            StatusCue(
              kind: CueKind.ok,
              icon: Icons.emoji_events,
              semanticLabel: 'target reached',
            ),
          ],
          ProjectionState.notOnTrack => const [
            StatusCue(
              kind: CueKind.warn,
              icon: Icons.trending_flat,
              semanticLabel: 'not on track to reach the target',
            ),
          ],
          ProjectionState.onTrack || ProjectionState.beyondHorizon => [
            Icon(
              Icons.event,
              size: 18,
              color: scheme.tertiary,
              semanticLabel: 'Predicted date',
            ),
            Text(cp.date!, style: const TextStyle(fontWeight: FontWeight.w700)),
            Icon(
              Icons.swap_horiz,
              size: 18,
              color: scheme.onSurfaceVariant,
              semanticLabel: '95 % range',
            ),
            Text(cp.range!),
          ],
        },
      ],
    );
  }
}
