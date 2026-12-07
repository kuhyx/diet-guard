// The formula-accuracy card and the Calibrated activity choice it feeds.

import 'package:diet_guard_app/screens/body_screen.dart';
import 'package:diet_guard_app/services/body_accuracy.dart';
import 'package:diet_guard_app/services/body_calc.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/services/body_prefs.dart';
import 'package:diet_guard_app/services/body_service.dart';
import 'package:diet_guard_app/widgets/body/accuracy_card.dart';
import 'package:diet_guard_app/widgets/body/body_section.dart';
import 'package:diet_guard_app/widgets/body/goal_pickers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../label_finders.dart';
import '../widgets/body/body_series_support.dart';
import 'body_screen_support.dart';

Future<void> _openActivity(WidgetTester tester, String current) async {
  await tester.tap(bySemLabel(current).first);
  await tester.pumpAndSettle();
}

void main() {
  late MemoryDocStore store;
  final today = DateTime.now();

  setUp(() async {
    store = MemoryDocStore();
    await setUpBodyServices(store);
  });
  tearDown(tearDownBodyServices);

  testWidgets('without food logged: no table, Calibrated not offered', (
    tester,
  ) async {
    await seedKuhy(store, today, targetKg: 60);
    await pumpBody(tester);
    await openTile(tester, 'Formula accuracy');
    expect(
      cueLabelled('no food-logged days with a weight trend yet'),
      findsOneWidget,
    );
    await closeSheet(tester);
    await openTile(tester, 'Daily calorie target');
    final before = savedGoal(BodyService.instance).activity;
    await _openActivity(tester, 'Moderate');
    final calibratedOption = bySemLabel('Calibrated: $notEnoughData');
    expect(calibratedOption, findsOneWidget);
    await tester.tap(calibratedOption, warnIfMissed: false);
    await tester.pumpAndSettle();
    // Unselectable: the sheet stays, the goal is unchanged.
    expect(calibratedOption, findsOneWidget);
    expect(savedGoal(BodyService.instance).activity, before);
  });

  testWidgets(
    'with food logged: the table, and Calibrated changes the target',
    (tester) async {
      await seedKuhy(store, today, targetKg: 60);
      await seedKuhyLog(today);
      await pumpBody(tester);
      final body = BodyService.instance;
      final bio = currentBiometrics(body, today)!;
      final acc = accuracy(
        weights: body.weightSeries,
        kcalByDay: kuhyKcal(today),
        bio: bio,
        bodyFatPct: null,
        sessions: const [],
        stepsByDay: const {},
        today: today,
      )!;
      expect(acc.calibratedOk, isTrue);

      await openTile(tester, 'Formula accuracy');
      expect(inSheet(find.text('$accuracyWindowDays')), findsOneWidget);
      expect(inSheet(find.text('${acc.days}')), findsWidgets);
      expect(inSheet(find.text(signedKg(acc.actualKg))), findsWidgets);
      expect(inSheet(find.text(whole(acc.impliedTdee))), findsOneWidget);
      expect(byIconLabel('closest'), findsOneWidget);
      for (final check in acc.checks) {
        expect(byIconLabel(activityLabel(check.choice)), findsWidgets);
      }
      expect(acc.checks, hasLength(8));
      await closeSheet(tester);

      await openTile(tester, 'Daily calorie target');
      final moderate = goalTarget(
        defaultGoal,
        tableBmr(bio, null).value!,
        'x',
        null,
      ).kcal!;
      expect(inSheet(find.text('$moderate')), findsOneWidget);
      final calibratedKcal = calibratedTdee(acc, bio)!;
      await _openActivity(tester, 'Moderate');
      expect(inSheet(find.text(whole(calibratedKcal))), findsOneWidget);
      await tester.tap(bySemLabel('Calibrated').last);
      await tester.pumpAndSettle();
      expect(savedGoal(BodyService.instance).activity, calibrated);
      final cal = goalTarget(
        defaultGoal.copyWith(activity: calibrated),
        0,
        'x',
        null,
        calibratedTdee: calibratedKcal,
      ).kcal!;
      expect(inSheet(find.text('$cal')), findsOneWidget);
      expect(cal, isNot(moderate));

      // Back to the previous choice restores the previous target.
      await _openActivity(tester, 'Calibrated');
      await tester.tap(bySemLabel('Moderate').last);
      await tester.pumpAndSettle();
      expect(inSheet(find.text('$moderate')), findsOneWidget);
    },
  );

  test('signedKg', () {
    expect(signedKg(-1.24), '-1.2 kg');
    expect(signedKg(0.31), '+0.3 kg');
    expect(signedKg(0.01), '±0.0 kg');
  });
}
