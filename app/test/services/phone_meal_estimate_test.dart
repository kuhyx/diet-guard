import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diet_guard_app/models/food_bank_record.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/phone_meal_estimate.dart';
import 'package:diet_guard_app/services/rough.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_claude/phone_claude.dart';

import '../screens/log_meal_test_support.dart' show isolateLogScreenState;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cases =
      jsonDecode(
            File('../tests/fixtures/phone_meal_cases.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  late Future<void> Function() undo;

  setUp(() async {
    undo = await isolateLogScreenState();
    await FoodBankService.instance.applyMergedManualBank({
      for (final MapEntry(:key, :value)
          in (cases['bank'] as Map<String, dynamic>).entries)
        key: FoodBankRecord.fromJson(value as Map<String, dynamic>),
    });
  });
  tearDown(() => undo());

  test('the message is the one the PC writes, row for row', () async {
    final messages = cases['messages'] as List;
    expect(messages, isNotEmpty);
    for (final item in messages.cast<Map<String, dynamic>>()) {
      final text = item['text'] as String? ?? '';
      expect(mealMessage(text, await mealBankRows(text)), item['message']);
    }
  });

  for (final by in [AnsweredBy.phoneClaude, AnsweredBy.phoneModel]) {
    test('the checks of ${by.name} are the ones of the PC', () {
      final answers = cases['answers'] as List;
      expect(answers, isNotEmpty);
      for (final item in answers.cast<Map<String, dynamic>>()) {
        final got = parseMealEstimate(item['answer'], by: by);
        final want = item['estimate'] as Map<String, dynamic>?;
        final why = jsonEncode(item['answer']);
        if (want == null) {
          expect(got, isNull, reason: why);
          continue;
        }
        expect(got, isNotNull, reason: why);
        final n = got!.nutrition;
        expect(
          {
            'desc': got.desc,
            'grams': n.grams,
            'kcal': n.kcal,
            'protein_g': n.proteinG,
            'carbs_g': n.carbsG,
            'fat_g': n.fatG,
            // No parts is null or an empty list, on either side.
            'components': [...?got.components?.map((c) => c.toJson())],
          },
          {...want, 'components': want['components'] ?? const <dynamic>[]},
          reason: why,
        );
        expect(
          n.source,
          by == AnsweredBy.phoneModel ? kPhoneModelSource : kPhoneClaudeSource,
        );
      }
    });
  }

  test('a number that is none is refused', () {
    for (final bad in [double.nan, double.infinity, -1.0, 5001.0]) {
      final answer = {
        'desc': 'zupa',
        'grams': 300,
        'kcal': bad,
        'protein_g': 1,
        'carbs_g': 1,
        'fat_g': 1,
      };
      expect(parseMealEstimate(answer, by: AnsweredBy.phoneModel), isNull);
    }
  });

  test('the question keeps the id, attaches the photo, and is short for the '
      'small model', () async {
    final ask = await phoneMealAsk(
      ClaudeRelayRequest(
        requestId: '01J000000000000000000000AA',
        slotMinute: 480,
        text: 'owsianka, ' * 200,
        photoJpeg: Uint8List.fromList([1, 2, 3]),
      ),
    );
    expect(ask.id, '01J000000000000000000000AA');
    expect(ask.engine, PhoneEngine.auto);
    expect(ask.tools, isEmpty);
    expect(ask.schema, isNotNull);
    expect(ask.files.single.name, 'meal.jpg');
    expect(ask.files.single.bytes, [1, 2, 3]);
    expect(ask.system, isNot(ask.local!.system));
    expect(ask.local!.system.length + ask.local!.prompt.length, lessThan(4500));
  });
}
