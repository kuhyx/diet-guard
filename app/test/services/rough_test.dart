/// The rough-note rules, against the fixture the Python half reads too.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/rough.dart';
import 'package:flutter_test/flutter_test.dart';

FoodEntry _entry(Object? json) =>
    FoodEntry.fromJson(json! as Map<String, dynamic>);

List<FoodEntry> _entries(Object? json) => (json! as List).map(_entry).toList();

void main() {
  final rules =
      jsonDecode(File('../tests/fixtures/rough_rules.json').readAsStringSync())
          as Map<String, dynamic>;
  List<Map<String, dynamic>> cases(String key) =>
      (rules[key] as List).cast<Map<String, dynamic>>();

  test('ways of writing nothing', () {
    final nothing = (rules['nothing_words'] as List).cast<String>();
    final food = (rules['food_words'] as List).cast<String>();
    expect(nothing.where((w) => !isNothing(w)), isEmpty);
    expect(food.where(isNothing), isEmpty);
  });

  test('kinds', () {
    for (final c in cases('kinds')) {
      expect(entryKind(_entry(c['entry'])).name, c['kind'], reason: '$c');
    }
  });

  test('days', () {
    for (final c in cases('days')) {
      final entries = _entries(c['entries']);
      expect(isBlankDay(entries), c['blank'], reason: '$c');
      expect(countsInAverage(entries), c['averaged'], reason: '$c');
    }
  });

  test('when to ask', () {
    for (final c in cases('ask')) {
      expect(shouldAsk(_entries(c['recent'])), c['ask'], reason: '$c');
    }
  });

  test('what the bank takes', () {
    for (final c in cases('bankable')) {
      final desc = c['desc'] as String;
      final source = c['source'] as String;
      expect(isBankable(desc, source), c['bankable'], reason: '$c');
      final bank = FoodBankService.rebuild({
        '2026-12-21': [
          _entry({'desc': desc, 'kcal': 0, 'source': source}),
        ],
      });
      expect(bank.isNotEmpty, c['bankable'], reason: '$c');
    }
  });
}
