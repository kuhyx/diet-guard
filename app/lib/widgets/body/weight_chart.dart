/// The weight-history line chart with 30d / 90d / 1y / all range chips.
///
/// X is days since the first plotted point, so gaps between weigh-ins are
/// drawn to scale rather than evenly spaced. With a [WeightChart.targetWeight]
/// it adds the smoothed trend (over the whole history), the target line and
/// the projection to it (`weight_chart_projection.dart`), whose rate is
/// fitted on the selected range only.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/body_trend.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/widgets/body/weight_chart_projection.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

/// Selectable chart ranges, `(spoken name, days)`; null days = everything.
const List<(String, int?)> weightChartRanges = [
  ('30d', 30),
  ('90d', 90),
  ('1y', 365),
  ('All', null),
];

/// Filters [series] (oldest first) to the last [days] before [today].
List<(String, double)> seriesInRange(
  List<(String, double)> series,
  int? days,
  DateTime today,
) {
  if (days == null) return series;
  final cutoff = DateTime(today.year, today.month, today.day - days);
  return [
    for (final point in series)
      if (!DateTime.parse(point.$1).isBefore(cutoff)) point,
  ];
}

/// A line chart of weights with its range selector.
class WeightChart extends StatefulWidget {
  /// Creates the chart for [series] (`(YYYY-MM-DD, kg)`, oldest first).
  const WeightChart({
    required this.series,
    this.targetWeight,
    this.today,
    super.key,
  });

  /// Weights to plot.
  final List<(String, double)> series;

  /// The target weight, kg; null = plain history (no trend, no projection).
  final double? targetWeight;

  /// Overrides "today" for tests.
  final DateTime? today;

  @override
  State<WeightChart> createState() => _WeightChartState();
}

class _WeightChartState extends State<WeightChart> {
  int? _days = 90;

  @override
  Widget build(BuildContext context) {
    final points = seriesInRange(
      widget.series,
      _days,
      widget.today ?? DateTime.now(),
    );
    final target = widget.targetWeight;
    final origin = points.isEmpty ? null : DateTime.parse(points.first.$1);
    final cp = ChartProjection.of(
      target == null || origin == null
          ? null
          : project(widget.series, points, target),
      (day) => _x(origin!, day),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final (spoken, days) in weightChartRanges)
              SpokenLabel(
                semanticLabel: spoken,
                child: ChoiceChip(
                  // Days as a bare numeral; "everything" as the infinity glyph.
                  label: ExcludeSemantics(
                    child: days == null
                        ? const Icon(Icons.all_inclusive, size: 18)
                        : Text('$days'),
                  ),
                  selected: _days == days,
                  onSelected: (_) => setState(() => _days = days),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 200,
          child: points.length < 2
              ? Center(
                  child: Icon(
                    Icons.show_chart,
                    size: 64,
                    color: Theme.of(context).colorScheme.outline,
                    semanticLabel: 'Need two readings for a graph.',
                  ),
                )
              : _chart(context, points, cp),
        ),
        if (target != null && points.length >= 2)
          ProjectionCaption(cp: cp, target: target),
      ],
    );
  }

  Widget _chart(
    BuildContext context,
    List<(String, double)> points,
    ChartProjection cp,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final origin = DateTime.parse(points.first.$1);
    double x(String day) => _x(origin, day);
    final spots = [for (final (day, kg) in points) FlSpot(x(day), kg)];
    final target = widget.targetWeight;
    final trend = target == null
        ? const <FlSpot>[]
        : [
            for (final (day, kg) in dailyTrend(widget.series))
              if (day.compareTo(points.first.$1) >= 0) FlSpot(x(day), kg),
          ];
    final kgs = [
      for (final (_, kg) in points) kg,
      ?target,
      for (final spot in cp.line) spot.y,
    ];
    final low = kgs.reduce((a, b) => a < b ? a : b);
    final high = kgs.reduce((a, b) => a > b ? a : b);
    final step = _yStep(high - low + 1);
    final last = cp.endX ?? x(points.last.$1);
    final span = last.clamp(1, double.infinity).toDouble();
    final bars = [
      LineChartBarData(
        spots: spots,
        color: trend.isEmpty
            ? scheme.primary
            : scheme.onSurfaceVariant.withValues(alpha: 0.7),
        barWidth: trend.isEmpty ? 3 : 1,
        dotData: FlDotData(show: spots.length <= 60),
      ),
      if (trend.isNotEmpty)
        LineChartBarData(
          spots: trend,
          color: scheme.primary,
          barWidth: 3,
          dotData: const FlDotData(show: false),
        ),
    ];
    final band = bars.length;
    return LineChart(
      LineChartData(
        minY: ((low - 0.5) / step).floorToDouble() * step,
        maxY: ((high + 0.5) / step).ceilToDouble() * step,
        minX: 0,
        maxX: span,
        clipData: const FlClipData.all(),
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            // One item per touched bar; none for the projection's.
            getTooltipItems: (touched) => [
              for (final spot in touched) _tooltip(spot, band, scheme),
            ],
          ),
        ),
        extraLinesData: projectionLines(cp, target, scheme),
        betweenBarsData: [
          if (cp.drawn)
            BetweenBarsData(
              fromIndex: band,
              toIndex: band + 1,
              color: scheme.primary.withValues(alpha: 0.18),
            ),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: step,
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: span / 3,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  _dayLabel(origin, value),
                  style: const TextStyle(fontSize: AppTextSize.caption),
                ),
              ),
            ),
          ),
        ),
        lineBarsData: [...bars, ...projectionBars(cp, scheme)],
      ),
    );
  }
}

LineTooltipItem? _tooltip(LineBarSpot spot, int dataBars, ColorScheme scheme) =>
    spot.barIndex >= dataBars
    ? null
    : LineTooltipItem(
        spot.y.toStringAsFixed(1),
        TextStyle(color: scheme.onInverseSurface),
      );

/// A round kg step giving at most five gridlines over [range] kg; the axis
/// ends on multiples of it, so its end labels never crowd a gridline's.
double _yStep(double range) {
  for (final step in const [1.0, 2.0, 5.0, 10.0, 20.0]) {
    if (range / step <= 5) return step;
  }
  return 50;
}

double _x(DateTime origin, String day) =>
    DateTime.parse(day).difference(origin).inHours / 24.0;

String _dayLabel(DateTime origin, double offset) {
  final day = DateTime(origin.year, origin.month, origin.day + offset.round());
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(day.day)}.${two(day.month)}';
}
