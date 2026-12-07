import 'package:diet_guard_app/services/body_trend.dart';
import 'package:diet_guard_app/widgets/body/weight_chart.dart';
import 'package:diet_guard_app/widgets/body/weight_chart_projection.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../label_finders.dart';
import 'body_series_support.dart';

final _today = DateTime(2026, 12, 7);

Future<void> _pump(WidgetTester tester, double? target) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: WeightChart(
          series: kuhyWeights(_today),
          targetWeight: target,
          today: _today,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

String _predicted(WidgetTester tester) {
  final caption = find.byType(ProjectionCaption);
  final texts = tester
      .widgetList<Text>(
        find.descendant(of: caption, matching: find.byType(Text)),
      )
      .map((t) => t.data!)
      .toList();
  // [target kg, date, range].
  return texts[1];
}

void main() {
  testWidgets('on track: trend, dashed curve, band, date; range-dependent', (
    tester,
  ) async {
    await _pump(tester, 65);
    final data = _data(tester);
    // Raw, trend, band slow + fast edges, dashed curve.
    expect(data.lineBarsData, hasLength(5));
    expect(data.lineBarsData.last.dashArray, isNotNull);
    expect(data.betweenBarsData, hasLength(1));
    expect(data.extraLinesData.horizontalLines.single.y, 65);
    expect(data.extraLinesData.verticalLines, hasLength(1));
    expect(byIconLabel('Predicted date'), findsOneWidget);
    final at90 = _predicted(tester);
    expect(at90, matches(RegExp(r'^\d\d\.\d\d$')));
    // The fit is the selected range only: 30 days gives another date.
    await tester.tap(bySemLabel('30d'));
    await tester.pumpAndSettle();
    final at30 = _predicted(tester);
    expect(at30, isNot(at90));
    // The expected dates, straight from the service.
    final full = kuhyWeights(_today);
    String expected(int days) {
      final p = project(full, seriesInRange(full, days, _today), 65)!;
      final d = DateTime.parse(p.dayAfter(p.days!));
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(d.day)}.${two(d.month)}';
    }

    expect(at90, expected(90));
    expect(at30, expected(30));
  });

  testWidgets('not on track: no curve, a cue', (tester) async {
    await _pump(tester, 45);
    expect(_data(tester).lineBarsData, hasLength(2));
    expect(_data(tester).betweenBarsData, isEmpty);
    expect(cueLabelled('not on track to reach the target'), findsOneWidget);
    expect(byIconLabel('Predicted date'), findsNothing);
  });

  testWidgets('over two years: drawn to the 2-year mark, "> 2 y"', (
    tester,
  ) async {
    final p = project(kuhyWeights(_today), kuhyWeights(_today), 52)!;
    expect(p.days, greaterThan(horizonDays));
    await _pump(tester, 52);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(5));
    final end = data.lineBarsData.last.spots.last.x;
    final start = data.lineBarsData.last.spots.first.x;
    expect(end - start, closeTo(horizonDays, 1e-9));
    expect(find.text(beyondHorizonLabel), findsWidgets);
  });

  testWidgets('reached: a cue instead of a projection', (tester) async {
    await _pump(tester, 70);
    expect(_data(tester).lineBarsData, hasLength(2));
    expect(cueLabelled('target reached'), findsOneWidget);
  });

  testWidgets('no target: the plain history chart', (tester) async {
    await _pump(tester, null);
    expect(_data(tester).lineBarsData, hasLength(1));
    expect(find.byType(ProjectionCaption), findsNothing);
  });
}
