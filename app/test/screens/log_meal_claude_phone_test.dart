/// What the screen says about the phone's estimate, and that one meal sent
/// again keeps its id.
library;

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/screens/log_meal_screen.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/claude_relay_fake.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/phone_meal_hints.dart';
import 'package:diet_guard_app/services/phone_meal_note.dart';
import 'package:diet_guard_app/services/rough.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart';

import '../label_finders.dart';
import '../tracked_store.dart';
import 'log_meal_test_support.dart';

void main() {
  late Future<void> Function() restore;
  late FakeClaudeRelayClient relay;

  setUp(() async {
    restore = await isolateLogScreenState();
    relay = FakeClaudeRelayClient();
  });
  tearDown(() => restore());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: LogMealScreen(relay: relay)));
    await settleOpen(tester);
  }

  Future<void> send(WidgetTester tester, String text, String face) async {
    await tester.enterText(find.byType(TextField).at(0), text);
    await settle(tester);
    await tester.tap(controlByLabel(face));
    await tester.pump();
  }

  testWidgets('a hint is shown, and the same meal keeps its id', (
    tester,
  ) async {
    pinLogMealClock(13);
    await tester.runAsync(() async {
      await open(tester);
      await send(tester, 'kurczak', 'Ask Claude');
      relay.emit(const ClaudeRelayQueued(hint: 'log in on the phone'));
      await settle(tester);
      expect(find.text('log in on the phone'), findsOneWidget);

      // Queued with a hint: the button works, and the id stays.
      await tester.tap(controlByLabel('Waiting for the PC'));
      await tester.pump();
      expect(relay.sent, hasLength(2));
      expect(relay.sent[1].requestId, relay.sent[0].requestId);
      expect(find.text('log in on the phone'), findsNothing);
      expect(relay.cancelled, isEmpty);

      relay.emit(const ClaudeRelayFailed('no', hint: 'no luck'));
      await settle(tester);
      expect(find.text('no luck'), findsOneWidget);

      // Another meal is another request; the old one is taken back.
      await send(tester, 'owsianka', 'Claude failed');
      await storesQuiet();
      expect(relay.sent[2].requestId, isNot(relay.sent[0].requestId));
      expect(relay.cancelled, [relay.sent[0].requestId]);
    });
  });

  testWidgets('queued without a hint cannot be sent again', (tester) async {
    pinLogMealClock(13);
    await tester.runAsync(() async {
      await open(tester);
      await send(tester, 'kurczak', 'Ask Claude');
      relay.emit(const ClaudeRelayQueued());
      await settle(tester);
      await tester.tap(controlByLabel('Waiting for the PC'));
      await tester.pump();
      expect(relay.sent, hasLength(1));
    });
  });

  testWidgets('a local log after a failure takes the request back, and the '
      'next send is a new one', (tester) async {
    pinLogMealClock(13);
    await tester.runAsync(() async {
      await open(tester);
      await send(tester, 'kurczak', 'Ask Claude');
      relay.emit(const ClaudeRelayFailed('no'));
      await settle(tester);
      await tester.tap(controlByLabel('Log meal'));
      await settleUntil(
        tester,
        () async => byIconLabel('Ask Claude').evaluate().isNotEmpty,
      );
      expect(relay.cancelled, [relay.sent.single.requestId]);
      await send(tester, 'kurczak', 'Ask Claude');
      expect(relay.sent[1].requestId, isNot(relay.sent[0].requestId));
    });
  });

  Future<List<FoodEntry>> stored() =>
      LogStorageService.instance.allEntriesNewestFirst();

  Future<void> estimate(WidgetTester tester) async {
    await send(tester, 'kurczak', 'Ask Claude');
    relay.emit(
      ClaudeRelayEstimated(
        requestId: relay.sent.single.requestId,
        desc: 'kurczak z ryzem',
        nutrition: const Nutrition(
          kcal: 540.4,
          proteinG: 42,
          carbsG: 61,
          fatG: 9,
          grams: 300,
          source: kPhoneModelSource,
        ),
        by: AnsweredBy.phoneModel,
      ),
    );
    await settle(tester);
  }

  Future<void> tapLog(WidgetTester tester) async {
    await tester.tap(controlByLabel('Log meal'));
    await settleUntil(tester, () async => (await stored()).isNotEmpty);
    await settle(tester);
  }

  testWidgets('an estimate of the phone fills the form and is logged only by '
      'the tap', (tester) async {
    pinLogMealClock(13);
    await tester.runAsync(() async {
      await open(tester);
      await estimate(tester);
      expect(find.text(estimateHint(AnsweredBy.phoneModel)), findsOneWidget);
      expect(find.text('kurczak z ryzem'), findsOneWidget);
      expect(await stored(), isEmpty);

      await tapLog(tester);
      final entry = (await stored()).single;
      expect(entry.id, claudeEntryId(relay.sent.single.requestId));
      expect(entry.source, kPhoneModelSource);
      expect(entry.kcal, 540.4);
      expect(find.textContaining('check it'), findsOneWidget);
      expect(find.text(estimateHint(AnsweredBy.phoneModel)), findsNothing);
    });
  });

  testWidgets('numbers the user changed are his own', (tester) async {
    pinLogMealClock(13);
    await tester.runAsync(() async {
      await open(tester);
      await estimate(tester);
      await tester.enterText(find.widgetWithText(TextField, '540'), '600');
      await settle(tester);
      await tapLog(tester);
      final entry = (await stored()).single;
      expect(entry.source, 'manual');
      expect(entry.kcal, 600);
    });
  });

  testWidgets('a meal nobody logged comes back into the form, and his tap '
      'logs it once', (tester) async {
    pinLogMealClock(13);
    const rid = '01J000000000000000000000AA';
    await tester.runAsync(() async {
      await savePhoneMealNote(
        const ClaudeRelayRequest(
          requestId: rid,
          slotMinute: 480,
          text: 'owsianka',
        ),
      );
      await open(tester);
      await settleUntil(
        tester,
        () async => find.text(kDraftHint).evaluate().isNotEmpty,
      );
      expect(find.text('owsianka'), findsOneWidget);
      expect(await stored(), isEmpty);
      await tester.enterText(find.byType(TextField).at(1), '400');
      await settle(tester);
      await tapLog(tester);
      final entry = (await stored()).single;
      expect(entry.id, claudeEntryId(rid));
      expect(entry.slotMinute, 480);
      expect(await phoneMealDraft(), isNull);
    });
  });
}
