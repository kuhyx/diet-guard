// Walks the Body screen with realistic data (body_series_support.dart): the
// weight chart's projection at 90 and 30 days, not on track, over two
// years, target reached; the goal row at "@ n kg"; the auto amount and
// floor; the activity picker's Calibrated option; the accuracy card.
//
// With BODY_SHOTS_DIR set it also loads Roboto + Material Icons from the
// Flutter SDK and writes one PNG per state there (never into the repo):
//   BODY_SHOTS_DIR=/tmp/shots flutter test test/widgets/body/body_shots_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:diet_guard_app/screens/body_screen.dart';
import 'package:diet_guard_app/services/body_prefs.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/widgets/body/weight_chart_projection.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../label_finders.dart';
import '../../screens/body_screen_support.dart';
import 'body_series_support.dart';

final String? _dir = Platform.environment['BODY_SHOTS_DIR'];
final GlobalKey _root = GlobalKey();

Future<void> _loadFonts() async {
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  final fonts = '$sdk/bin/cache/artifacts/material_fonts';
  Future<ByteData> bytes(String name) async =>
      ByteData.sublistView(await File('$fonts/$name').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(bytes('Roboto-Regular.ttf'))
        ..addFont(bytes('Roboto-Bold.ttf'))
        ..addFont(bytes('Roboto-Medium.ttf')))
      .load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(bytes('MaterialIcons-Regular.otf'))).load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  final dir = _dir;
  if (dir == null) return;
  await tester.runAsync(() async {
    final boundary =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(dir).create(recursive: true);
    await File('$dir/body-$name.png').writeAsBytes(png!.buffer.asUint8List());
  });
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(480, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // A fresh tree: no sheet or card state survives from a previous pump.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: MaterialApp(theme: buildDarkTheme(), home: const BodyScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

String _caption(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(ProjectionCaption),
        matching: find.byType(Text),
      ),
    )
    .map((t) => t.data)
    .join(' ');

Future<void> _weightWith(WidgetTester tester, double? target) async {
  await setTargetKg(BodyService.instance, target);
  await _pump(tester);
  await openTile(tester, 'Weight');
}

void main() {
  late MemoryDocStore store;
  final today = DateTime.now();

  setUpAll(() async {
    if (_dir != null) await _loadFonts();
  });
  setUp(() async {
    store = MemoryDocStore();
    await setUpBodyServices(store);
    await seedKuhy(store, today);
    await seedKuhyLog(today);
  });
  tearDown(tearDownBodyServices);

  testWidgets('chart: 90 vs 30 days, off track, > 2 y, reached', (
    tester,
  ) async {
    await _weightWith(tester, null); // the default, 65 kg
    final at90 = _caption(tester);
    await _shot(tester, 'chart-90');
    await tester.tap(bySemLabel('30d'));
    await tester.pumpAndSettle();
    final at30 = _caption(tester);
    await _shot(tester, 'chart-30');
    expect(at30, isNot(at90));
    // Printed for the report: target, date, range.
    // ignore: avoid_print
    print('90d: $at90 | 30d: $at30');

    await _weightWith(tester, 45);
    expect(cueLabelled('not on track to reach the target'), findsOneWidget);
    await _shot(tester, 'chart-not-on-track');
    await _weightWith(tester, 52);
    expect(find.text(beyondHorizonLabel), findsWidgets);
    await _shot(tester, 'chart-beyond-2y');
    await _weightWith(tester, 70);
    expect(cueLabelled('target reached'), findsOneWidget);
    await _shot(tester, 'chart-reached');
  });

  testWidgets('goal row: reached, @ n kg, auto + floor, Calibrated', (
    tester,
  ) async {
    await setTargetKg(BodyService.instance, 70);
    await _pump(tester);
    await openTile(tester, 'Daily calorie target');
    expect(cueLabelled('target reached -- maintaining'), findsOneWidget);
    await _shot(tester, 'goal-maintained');
    await closeSheet(tester);

    await setTargetKg(BodyService.instance, null);
    await _pump(tester);
    await openTile(tester, 'Daily calorie target');
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.label ?? '').startsWith('at '),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(fieldByLabel('Compute at weight (kg)'), '75');
    await tester.tap(byIconLabel('OK'));
    await tester.pumpAndSettle();
    expect(find.text('@ 75.0 kg'), findsOneWidget);
    await _shot(tester, 'goal-at-kg');

    await tester.tap(bySemLabel('0.5').first);
    await tester.pumpAndSettle();
    await tester.tap(bySemLabel('auto'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.label ?? '').startsWith('auto '),
      ),
    );
    await tester.pumpAndSettle();
    expect(bySemLabel('kcal floor'), findsOneWidget);
    await _shot(tester, 'amount-auto-floor');
    await tester.tap(byIconLabel('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(bySemLabel('Moderate').first);
    await tester.pumpAndSettle();
    expect(bySemLabel('Calibrated'), findsOneWidget);
    await _shot(tester, 'activity-calibrated');
  });

  testWidgets('accuracy card and target weight', (tester) async {
    await _pump(tester);
    await openTile(tester, 'Formula accuracy');
    expect(byIconLabel('closest'), findsOneWidget);
    await _shot(tester, 'accuracy');
    await closeSheet(tester);
    await openTile(tester, 'Ideal weight');
    expect(byIconLabel('(default)'), findsOneWidget);
    await _shot(tester, 'ideal-target');
  });
}
