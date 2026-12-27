import 'dart:async';

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/claude_relay_fake.dart';
import 'package:diet_guard_app/services/log_entry_lookup.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/phone_fallback_relay.dart';
import 'package:diet_guard_app/services/phone_meal_hints.dart';
import 'package:diet_guard_app/services/phone_meal_note.dart';
import 'package:diet_guard_app/services/rough.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/log_meal_test_support.dart' show isolateLogScreenState;

const String rid = '01J000000000000000000000AA';
const _meal = {
  'desc': 'owsianka',
  'grams': 300,
  'kcal': 400,
  'protein_g': 12,
  'carbs_g': 60,
  'fat_g': 9,
};
const _neverSent = ClaudeRelayFailed('could not send', pcOut: true);

FoodEntry _pcEntry() => FoodEntry(
  id: claudeEntryId(rid),
  time: '2026-12-27T08:00:00',
  desc: 'z komputera',
  grams: 300,
  kcal: 444,
  proteinG: 1,
  carbsG: 1,
  fatG: 1,
  source: 'claude',
  slotMinute: 480,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Future<void> Function() undo;
  late FakeClaudeRelayClient pc;
  late FakePhoneClaude phone;
  late PhoneFallbackRelay relay;
  late List<ClaudeRelayEvent> seen;
  late StreamSubscription<ClaudeRelayEvent> screen;

  setUp(() async {
    undo = await isolateLogScreenState();
    SharedPreferences.setMockInitialValues({});
    pc = FakeClaudeRelayClient();
    phone = FakePhoneClaude(answer: const PhoneAnswer(data: _meal));
    PhoneClaude.instance = phone;
    seen = [];
    relay = PhoneFallbackRelay(
      pc,
      waits: const [Duration.zero, Duration(milliseconds: 20)],
    );
  });
  tearDown(() async {
    await screen.cancel();
    await undo();
  });

  void send({String text = 'owsianka', Uint8List? photo}) {
    screen = relay
        .send(
          ClaudeRelayRequest(
            requestId: rid,
            slotMinute: 480,
            text: text,
            photoJpeg: photo,
          ),
        )
        .listen(seen.add);
  }

  Future<void> quiet() =>
      Future<void>.delayed(const Duration(milliseconds: 150));
  Future<List<FoodEntry>> logged() =>
      LogStorageService.instance.allEntriesNewestFirst();
  Future<Iterable<String>> notes() async =>
      (await SharedPreferences.getInstance()).getKeys();

  void queue() {
    pc
      ..emit(const ClaudeRelaySent())
      ..emit(const ClaudeRelayQueued());
  }

  test('the PC answers: the phone is never asked', () async {
    send();
    pc
      ..emit(const ClaudeRelaySent())
      ..emit(ClaudeRelayLogged(_pcEntry()));
    await quiet();
    expect(seen.last, isA<ClaudeRelayLogged>());
    expect(phone.asks, isEmpty);
    expect(pc.cancelled, isEmpty);
  });

  test('nobody claims it: withdrawn first, then the phone, whose estimate '
      'is offered and not logged', () async {
    phone.onAsk = (ask) {
      expect(pc.cancelled, [rid]);
      return phone.answer;
    };
    send();
    queue();
    await quiet();
    final last = seen.last as ClaudeRelayEstimated;
    expect(last.by, AnsweredBy.phoneClaude);
    expect(last.requestId, rid);
    expect(last.nutrition.kcal, 400);
    expect(phone.asks.single.id, rid);
    // The typed text stays until he logs or replaces the meal.
    expect((await phoneMealDraft())!.text, 'owsianka');
    expect(await logged(), isEmpty);
  });

  test('a refused withdrawal leaves the meal with the PC', () async {
    pc.cancelResult = false;
    send();
    queue();
    // Two tries on a busy box can outlast one quiet().
    for (var i = 0; i < 100 && pc.cancelled.length < 2; i++) {
      await quiet();
    }
    expect(pc.cancelled, [rid, rid]);
    expect(phone.asks, isEmpty);
    expect(await notes(), isEmpty);
    pc.emit(ClaudeRelayLogged(_pcEntry()));
    await quiet();
    expect(seen.last, isA<ClaudeRelayLogged>());
  });

  test('never sent: the small model answers and is marked less sure', () async {
    phone.answer = const PhoneAnswer(data: _meal, engine: 'local');
    send();
    pc.emit(_neverSent);
    await quiet();
    final last = seen.last as ClaudeRelayEstimated;
    expect(last.by, AnsweredBy.phoneModel);
    expect(last.nutrition.source, kPhoneModelSource);
    expect(await logged(), isEmpty);
    expect(pc.cancelled, isEmpty);
  });

  test(
    'a second send that never got out does not free the first one',
    () async {
      send();
      pc
        ..emit(const ClaudeRelaySent())
        ..emit(const ClaudeRelayFailed('connection lost'));
      await quiet();
      expect(phone.asks, isEmpty);
      pc.cancelResult = false;
      send();
      pc.emit(_neverSent);
      await quiet();
      expect(phone.asks, isEmpty);
      expect((seen.last as ClaudeRelayFailed).hint, phoneHint(kPcMayHaveIt));
    },
  );

  test("the PC's Claude gave up: the phone answers", () async {
    send();
    pc
      ..emit(const ClaudeRelaySent())
      ..emit(const ClaudeRelayFailed('estimate_timeout', pcOut: true));
    await quiet();
    expect(seen.last, isA<ClaudeRelayEstimated>());
    expect(pc.cancelled, isEmpty);
    expect(await logged(), isEmpty);
  });

  test("the PC's Claude found no food: that is an answer", () async {
    send();
    pc
      ..emit(const ClaudeRelaySent())
      ..emit(const ClaudeRelayFailed('estimate_invalid'));
    await quiet();
    expect(seen.last, isA<ClaudeRelayFailed>());
    expect(phone.asks, isEmpty);
  });

  test(
    'bad numbers of the small model are not logged: back to the PC, once',
    () async {
      phone.answer = const PhoneAnswer(
        data: {
          'desc': 'owsianka',
          'grams': 300,
          'kcal': 90000,
          'protein_g': 12,
          'carbs_g': 60,
          'fat_g': 9,
        },
        engine: 'local',
      );
      send();
      queue();
      await quiet();
      expect(await logged(), isEmpty);
      expect(pc.sent.map((r) => r.requestId), [rid, rid]);
      queue();
      await quiet();
      expect((seen.last as ClaudeRelayQueued).hint, phoneHint(kBadAnswer));
      expect(phone.asks, hasLength(1));
      expect(await notes(), isEmpty);
    },
  );

  test('everything fails: the screen says what to do', () async {
    phone.onAsk = (_) => throw const PhoneClaudeException('limit');
    send();
    pc.emit(_neverSent);
    await quiet();
    expect((seen.last as ClaudeRelayFailed).hint, phoneHint('limit'));
    expect(await logged(), isEmpty);
    expect((await phoneMealDraft())!.requestId, rid);
  });

  test('without claude-phone nothing changes', () async {
    phone.error = const PhoneClaudeException(PhoneClaudeException.notInstalled);
    send();
    queue();
    await quiet();
    expect((seen.last as ClaudeRelayQueued).hint, isNull);
    expect(seen, hasLength(2));
    expect(pc.cancelled, isEmpty);
  });

  test('a photo does not go to the small model', () async {
    phone.statusValue = const PhoneStatus(online: false, local: 'ready');
    send(photo: Uint8List(3));
    queue();
    await quiet();
    expect((seen.last as ClaudeRelayQueued).hint, phoneHint('no_vision'));
    expect(pc.cancelled, isEmpty);
  });

  test('a queued photo stays with the PC, though Claude is ready', () async {
    send(photo: Uint8List(3));
    queue();
    await quiet();
    expect(pc.cancelled, isEmpty);
    expect(phone.asks, isEmpty);
  });

  test('a photo and no login: both ways out are named', () async {
    phone.statusValue = const PhoneStatus(
      claude: 'not_logged_in',
      local: 'ready',
    );
    send(photo: Uint8List(3));
    queue();
    await quiet();
    final hint = (seen.last as ClaudeRelayQueued).hint!;
    expect(hint, contains('log in'));
    expect(hint, contains('remove the photo'));
  });

  test('every failure of claude-phone has words', () {
    screen = const Stream<ClaudeRelayEvent>.empty().listen(null);
    for (final code in ['busy_update', 'not_allowed', 'bad_request']) {
      expect(phoneHint(code), isNotNull, reason: code);
    }
  });

  test(
    'he logs it himself while the phone works: nothing more comes',
    () async {
      final answer = Completer<PhoneAnswer>();
      phone.onAsk = (_) => answer.future;
      send();
      queue();
      await quiet();
      expect(await notes(), hasLength(1));
      expect(await relay.cancel(rid), isTrue);
      expect(phone.cancelled, [rid]);
      answer.complete(phone.answer);
      await quiet();
      expect(await logged(), isEmpty);
      expect(await notes(), isEmpty);
    },
  );

  test('he logs it himself while the PC has it: a later failure there does '
      'not wake the phone', () async {
    pc.cancelResult = false;
    send();
    pc.emit(const ClaudeRelaySent());
    expect(await relay.cancel(rid), isFalse);
    pc.emit(const ClaudeRelayFailed('estimate_failed', pcOut: true));
    await quiet();
    expect(phone.asks, isEmpty);
    expect(await logged(), isEmpty);
  });

  test('the screen closes while the phone works: nothing is logged, the text '
      'stays', () async {
    final answer = Completer<PhoneAnswer>();
    phone.onAsk = (_) => answer.future;
    send();
    queue();
    await quiet();
    await screen.cancel();
    answer.complete(phone.answer);
    await quiet();
    expect(await logged(), isEmpty);
    expect((await phoneMealDraft())!.text, 'owsianka');
  });

  test('the app dies while the phone works: the next start takes the run back '
      'and logs nothing', () async {
    phone.onAsk = (_) => Completer<PhoneAnswer>().future;
    send();
    queue();
    await quiet();
    expect(phone.cancelled, isEmpty);
    await recoverPhoneMealNotes();
    await quiet();
    // In this test the old run is still alive, hears the cancel and repeats it.
    expect(phone.cancelled.toSet(), {rid});
    expect(await logged(), isEmpty);
    final draft = (await phoneMealDraft())!;
    expect((draft.requestId, draft.text, draft.slot), (rid, 'owsianka', 480));
    // Once the PC's entry is there, the note is done with.
    await LogStorageService.instance.addIfAbsent(_pcEntry());
    expect(await phoneMealDraft(), isNull);
    expect(await notes(), isEmpty);
  });

  test('a note of an earlier day is dropped', () async {
    SharedPreferences.setMockInitialValues({
      'phone_meal:$rid': '{"text":"x","slot":480,"time":"2020-01-01T08:00:00"}',
    });
    expect(await phoneMealDraft(), isNull);
    expect(await notes(), isEmpty);
    screen = const Stream<ClaudeRelayEvent>.empty().listen(null);
  });

  test('only Android has a phone behind the PC', () {
    screen = const Stream<ClaudeRelayEvent>.empty().listen(null);
    expect(withPhoneFallback(pc), isA<PhoneFallbackRelay>());
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(withPhoneFallback(pc), same(pc));
  });
}
