/// What the three tabs show, and that each fits on every monitor.
library;

import 'dart:async';

import 'package:design_system/testing.dart';
import 'package:diet_guard_gate/src/bits.dart';
import 'package:diet_guard_gate/src/gate_screen.dart';
import 'package:diet_guard_gate/src/gate_state.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  late GateBench bench;
  late GateState state;
  late GateWindow window;
  late int closed;

  Future<void> open(
    WidgetTester tester, {
    List<Monitor>? on,
    bool isDemo = false,
    bool isFull = true,
  }) async {
    final monitors = on ?? [monitorOf(1366, 768)];
    final last = monitors.last.area;
    tester.view
      ..physicalSize = Size(
        (last.left + last.width).toDouble(),
        last.height.toDouble(),
      )
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bench = GateBench();
    if (isFull) bench.seedFull();
    closed = 0;
    final home = bench.home;
    final due = await bench.gate.dueSlots();
    expect(due.length, greaterThan(1));
    state = GateState(
      LogForm(
        bench.gate,
        pending: due,
        lookup: QuietLookup(home),
        kuchnia: QuietKuchnia(home),
        pull: () async => null,
        askClaude: (_) async => throw StateError('not asked'),
        close: () => closed++,
        isDemo: isDemo,
      ),
      CalendarModel(Today(home)),
      BodyModel(home, publish: () async => null),
    );
    window = GateWindow(
      screen: FakeScreen()..on = monitors,
      arbiter: Arbiter(
        'diet_guard',
        130,
        grab: 'global',
        disableVt: false,
        runtimeDir: bench.runtime,
      ),
      vt: quietVt([]),
      // No beat: the test ends with no timer left.
      repeat: (pause, body) => _Still(),
    );
    await window.open(wait: false);
    await tester.pumpWidget(
      GateApp(
        window: window,
        surface: (context, at) =>
            GateScreen(state: state, window: window, at: at),
      ),
    );
    await tester.pump();
  }

  /// How far the tab can be scrolled; 0 when all of it is seen.
  double hidden(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(GateScroll),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position
      .maxScrollExtent;

  Finder field<T extends Enum>(T key) => find.byKey(ValueKey<T>(key));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  }

  for (final (width, height) in [(1366, 768), (1920, 1080), (3840, 2160)]) {
    for (final isFull in [true, false]) {
      for (final (index, sign) in Sign.tabs.indexed) {
        testWidgets('$sign fits $width x $height, full: $isFull', (
          tester,
        ) async {
          await open(tester, on: [monitorOf(width, height)], isFull: isFull);
          state.tab = index;
          if (index == 0) {
            state.form
              ..typed(.desc, 'chicken')
              ..typed(.kcal, '12345')
              ..typed(.amount, '450')
              ..claude().ignore();
          }
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(hidden(tester), 0);
          await close(tester);
        });
      }
    }
  }

  for (final isFull in [false, true]) {
    testWidgets('every tab holds WCAG AAA, full: $isFull', (tester) async {
      await open(tester, isFull: isFull, isDemo: true);
      for (var tab = 0; tab < Sign.tabs.length; tab++) {
        state.tab = tab;
        await tester.pumpAndSettle();
        await expectWcagAaa(tester);
      }
    });
  }

  testWidgets('typing a meal and Enter logs it, once per slot', (tester) async {
    await open(tester, isFull: false);
    final owed = [...state.form.pending];
    for (final _ in owed) {
      expect(closed, 0);
      await tester.enterText(field(MealField.desc), 'soup');
      await tester.enterText(field(MealField.kcal), '300');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(seconds: 2));
    }
    expect(closed, 1);
    expect(await bench.gate.dueSlots(), isEmpty);
    await close(tester);
  });

  testWidgets('no letters in the numbers', (tester) async {
    await open(tester, isFull: false);
    await tester.enterText(field(MealField.kcal), 'abc');
    await tester.pump();
    expect(state.form.fields.text(.kcal), isEmpty);
    await close(tester);
  });

  testWidgets('both monitors show what is typed on one', (tester) async {
    await open(
      tester,
      isFull: false,
      on: [monitorOf(1366, 768), monitorOf(1920, 1080, left: 1366)],
    );
    expect(field(MealField.desc), findsNWidgets(2));
    await tester.enterText(field(MealField.desc).last, 'soup');
    await tester.pump();
    expect(find.text('soup'), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('only the demo has a way out', (tester) async {
    await open(tester, isDemo: true, isFull: false);
    await tester.tap(find.widgetWithText(GateButton, Sign.close));
    await tester.pump();
    expect(window.closing, isTrue);
    await close(tester);
    await open(tester, isFull: false);
    expect(find.text(Sign.close), findsNothing);
    await close(tester);
  });

  testWidgets('a failure shows, and the lock stays', (tester) async {
    await open(tester, isFull: false);
    expect(find.text(Sign.warn), findsNothing);
    window.fail();
    await tester.pump();
    expect(find.text(Sign.warn), findsOneWidget);
    expect(window.closing, isFalse);
    await close(tester);
  });

  testWidgets('a new budget is saved on the history tab', (tester) async {
    await open(tester);
    state.tab = 1;
    await tester.pump();
    final edit = find.widgetWithText(GateButton, Sign.food).first;
    await tester.tap(edit);
    await tester.pump();
    await tester.enterText(field(CalendarField.budget), '1900');
    await tester.tap(find.widgetWithText(GateButton, Sign.ok).first);
    await tester.pump();
    expect(bench.home.budget.readAsStringSync(), contains('1900'));
    await close(tester);
  });

  testWidgets('a weight is saved on the body tab', (tester) async {
    await open(tester);
    state.tab = 2;
    await tester.pump();
    await tester.enterText(field(BodyField.weight), '77,7');
    state.body.saveWeight();
    await tester.pump();
    expect(bench.home.body.readAsStringSync(), contains('77.7'));
    await close(tester);
  });
}

class _Still implements Timer {
  @override
  bool get isActive => false;

  @override
  int get tick => 0;

  @override
  void cancel() {}
}
