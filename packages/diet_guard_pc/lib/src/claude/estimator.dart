/// A meal as typed or as a photo, estimated by Claude.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:diet_guard_pc/src/claude/bank_rows.dart';
import 'package:diet_guard_pc/src/claude/claude_model.dart';
import 'package:diet_guard_pc/src/claude/estimate.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:python_compat/python_compat.dart';

/// Estimates one meal.
typedef Estimator = Future<Estimate> Function(String? text, Uint8List? photo);

/// There is no estimate; [code] is for the phone.
class EstimateError implements Exception {
  /// Creates it.
  const new(this.code, this.message);

  /// Claude took too long.
  static const String timeout = 'estimate_timeout';

  /// Claude did not answer.
  static const String failed = 'estimate_failed';

  /// Claude's answer breaks the rules.
  static const String invalid = 'estimate_invalid';

  /// One of the codes of the contract.
  final String code;

  /// For the log.
  final String message;

  @override
  String toString() => message;
}

/// Asks Claude.
class ClaudeEstimator {
  /// Asks [model], with help from [bank].
  const new(this.model, this.bank);

  /// Who answers.
  final ClaudeModel model;

  /// The foods that were logged before.
  final FoodBank bank;

  static const _limit = Duration(seconds: 45);

  /// What the model reads, next to its rules.
  static List<Map<String, Object?>> contentOf(
    FoodBank bank,
    String? text,
    Uint8List? photo,
  ) {
    final typed = pythonStrip(text ?? '');
    final rows = bankRows(bank, text);
    final lines = [
      if (typed.isEmpty) 'No text.' else 'Meal as typed: $typed',
      if (rows.isNotEmpty)
        'Food bank (name | grams | kcal | macros per logged portion):',
      ...rows,
    ];
    return [
      {'type': 'text', 'text': lines.join('\n')},
      if (photo != null)
        {
          'type': 'image',
          'source': {
            'type': 'base64',
            'media_type': 'image/jpeg',
            'data': base64.encode(photo),
          },
        },
    ];
  }

  /// An [Estimator]; throws [EstimateError].
  Future<Estimate> estimate(String? text, Uint8List? photo) async {
    if (pythonStrip(text ?? '').isEmpty && photo == null) {
      throw ArgumentError('nothing to estimate: no text and no photo');
    }
    try {
      return Estimate.from(
        await model.ask(
          model.home.skillText(),
          contentOf(bank, text, photo),
          kEstimateSchema,
          limit: _limit,
        ),
      );
    } on ModelError catch (error) {
      throw EstimateError(
        error.isTimeout ? EstimateError.timeout : EstimateError.failed,
        error.message,
      );
    } on InvalidEstimate catch (error) {
      throw EstimateError(EstimateError.invalid, error.message);
    }
  }
}
