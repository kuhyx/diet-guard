// The target weight (Ideal weight card), the goal row's "@ n kg", and
// auto-maintain once the trend reaches the target.

import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/services/body_prefs.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../label_finders.dart';
import '../widgets/body/body_series_support.dart';
import 'body_screen_support.dart';

/// The goal row's "@ n kg" mark.
final Finder atMark = find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      (w.properties.label ?? '').startsWith('at ') &&
      w.properties.label!.endsWith(' kg'),
);

Future<void> _ok(WidgetTester tester) async {
  await tester.tap(byIconLabel('OK'));
  await tester.pumpAndSettle();
}

/// The kcal the row should show for [goal] at [kg].
int _expected(Goal goal, double kg, {bool reached = false}) {
  final bmr = tableBmr(kuhyBio(kg), null);
  return goalTarget(goal, bmr.value!, bmr.name, null, reached: reached).kcal!;
}

void main() {
  late MemoryDocStore store;
  final today = DateTime.now();

  setUp(() async {
    store = MemoryDocStore();
    await setUpBodyServices(store);
  });
  tearDown(tearDownBodyServices);

  testWidgets('the target weight: default, typed, refused, cleared', (
    tester,
  ) async {
    await seedKuhy(store, today);
    await pumpBody(tester);
    // The tile's headline is the target: ceil(ideal average 64.5) = 65.
    expect(
      find.descendant(of: tile('Ideal weight'), matching: find.text('65')),
      findsOneWidget,
    );
    await openTile(tester, 'Ideal weight');
    expect(inSheet(find.text('65 kg')), findsOneWidget);
    expect(byIconLabel('(default)'), findsOneWidget);
    expect(byIconLabel('Average of all'), findsOneWidget);

    await tester.tap(inSheet(find.text('65 kg')));
    await tester.pumpAndSettle();
    final field = fieldByLabel('Target weight (kg)');
    await tester.enterText(field, '5');
    await _ok(tester);
    expect(cueOfKind(CueKind.error), findsOneWidget);
    await tester.enterText(field, '66');
    await _ok(tester);
    expect(savedTargetKg(BodyService.instance), 66);
    expect(inSheet(find.text('66 kg')), findsOneWidget);
    expect(byIconLabel('(default)'), findsNothing);

    // Empty = back to the default.
    await tester.tap(inSheet(find.text('66 kg')));
    await tester.pumpAndSettle();
    expect(find.text('66'), findsWidgets);
    await tester.tap(byIconLabel('Clear to default'));
    await _ok(tester);
    expect(savedTargetKg(BodyService.instance), isNull);
    expect(inSheet(find.text('65 kg')), findsOneWidget);
    expect(byIconLabel('(default)'), findsOneWidget);
  });

  testWidgets('"@ n kg" recomputes the row and resets on reopening', (
    tester,
  ) async {
    await seedKuhy(store, today, targetKg: 60);
    final current = BodyService.instance.latestWeight!.$2;
    await pumpBody(tester);
    await openTile(tester, 'Daily calorie target');
    final now = '@ ${oneDecimal(current)} kg';
    expect(find.text(now), findsOneWidget);
    expect(inSheet(find.text('${_expected(defaultGoal, current)}')), findsOne);

    await tester.tap(atMark);
    await tester.pumpAndSettle();
    await tester.enterText(fieldByLabel('Compute at weight (kg)'), '90');
    await _ok(tester);
    expect(find.text('@ 90.0 kg'), findsOneWidget);
    expect(inSheet(find.text('${_expected(defaultGoal, 90)}')), findsOne);
    // The maintenance line follows n: Mifflin at 90 kg x 1.55.
    final tdee = mifflinStJeorBmr(kuhyBio(90)) * 1.55;
    expect(inSheet(find.text(whole(tdee))), findsOneWidget);
    // Never saved.
    expect(
      goalToJson(savedGoal(BodyService.instance)),
      goalToJson(defaultGoal),
    );

    await closeSheet(tester);
    await openTile(tester, 'Daily calorie target');
    expect(find.text(now), findsOneWidget);
  });

  testWidgets('auto amount: chip and floor, saved in the goal', (tester) async {
    await seedKuhy(store, today, targetKg: 60);
    final current = BodyService.instance.latestWeight!.$2;
    await pumpBody(tester);
    await openTile(tester, 'Daily calorie target');
    await tester.tap(bySemLabel('0.5').first);
    await tester.pumpAndSettle();
    final floor = fieldByLabel('kcal floor');
    expect(find.descendant(of: floor, matching: find.text('2000')), findsOne);
    await tester.enterText(floor, '900');
    await tester.tap(bySemLabel('auto'));
    await tester.pumpAndSettle();
    expect(cueLabelled('floor must be 1200-6000 kcal'), findsOneWidget);
    await tester.enterText(floor, '2200');
    await tester.pumpAndSettle();
    await tester.tap(bySemLabel('auto'));
    await tester.pumpAndSettle();
    final goal = savedGoal(BodyService.instance);
    expect(goal.auto, isTrue);
    expect(goal.floor, 2200);
    final bmr = tableBmr(kuhyBio(current), null);
    final target = goalTarget(goal, bmr.value!, bmr.name, null);
    expect(target.kcal, greaterThanOrEqualTo(2200));
    expect(
      ((target.amount / autoStep) - (target.amount / autoStep).round()).abs(),
      lessThan(1e-9),
    );
    expect(bySemLabel('auto ${formatG(target.amount)}'), findsOneWidget);
    expect(inSheet(find.text('${target.kcal}')), findsOneWidget);

    // A new floor confirmed with ✓ keeps auto on and moves the amount.
    await tester.tap(bySemLabel('auto ${formatG(target.amount)}'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldByLabel('kcal floor'), '2400');
    await tester.pumpAndSettle();
    await tester.tap(byIconLabel('OK').last);
    await tester.pumpAndSettle();
    final raised = savedGoal(BodyService.instance);
    expect(raised.auto, isTrue);
    expect(raised.floor, 2400);
    final higher = goalTarget(raised, bmr.value!, bmr.name, null);
    expect(higher.kcal, greaterThanOrEqualTo(2400));
    expect(higher.amount, lessThan(target.amount));

    // A typed amount still switches auto off.
    await tester.tap(bySemLabel('auto ${formatG(higher.amount)}'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldByLabel('Other amount'), '0.1');
    await tester.tap(byIconLabel('OK').last);
    await tester.pumpAndSettle();
    final manual = savedGoal(BodyService.instance);
    expect(manual.auto, isFalse);
    expect(manual.amount, 0.1);
    expect(manual.floor, 2400);
  });

  testWidgets('a reached target maintains; the picker keeps "lose"', (
    tester,
  ) async {
    // The trend ends near 69.4 kg: under 70.
    await seedKuhy(store, today, targetKg: 70);
    final current = BodyService.instance.latestWeight!.$2;
    await pumpBody(tester);
    final kcal = _expected(defaultGoal, current, reached: true);
    expect(
      kcal,
      _expected(defaultGoal.copyWith(direction: 'maintain'), current),
    );
    expect(
      find.descendant(
        of: tile('Daily calorie target'),
        matching: find.text('$kcal'),
      ),
      findsOneWidget,
    );
    await openTile(tester, 'Daily calorie target');
    expect(cueLabelled('target reached -- maintaining'), findsOneWidget);
    expect(bySemLabel('maintain'), findsOneWidget);
    expect(inSheet(find.text('0.5')), findsNothing);
    await tester.tap(bySemLabel('maintain'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == 'lose' &&
            (w.properties.selected ?? false),
      ),
      findsOneWidget,
    );
    expect(savedGoal(BodyService.instance).direction, 'lose');
  });
}
