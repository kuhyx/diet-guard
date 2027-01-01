/// What the phone needs to estimate a meal the way this PC does: the prompts
/// with the schema, and cases that hold its own copy of the code to this one.
library;

import 'dart:io';

import 'package:diet_guard_pc/src/claude/claude_home.dart';
import 'package:diet_guard_pc/src/claude/estimate.dart';
import 'package:diet_guard_pc/src/claude/estimator.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:python_compat/python_compat.dart';

/// The two files of the repo folder that [PhonePrompt] writes.
class PhonePrompt {
  /// Works on the checkout in [repo].
  const new(this.repo);

  /// The checkout.
  final Directory repo;

  /// The prompts and the schema, which the app ships.
  File get promptFile => File('${repo.path}/app/assets/phone_meal_prompt.json');

  /// The cases, which the tests of the app read.
  File get casesFile =>
      File('${repo.path}/tests/fixtures/phone_meal_cases.json');

  /// What [promptFile] must hold.
  String promptText() {
    final skill = Directory('${repo.path}/skills/diet-food');
    final local = File('${skill.path}/LOCAL.md').readAsStringSync();
    return _textOf({
      'system': ClaudeHome(DietHome(repo.path), skill).skillText(),
      'local_system': pythonStrip(local),
      'schema': kEstimateSchema,
    });
  }

  /// What [casesFile] must hold: its own bank, texts and answers, with the
  /// results of now. A new case goes into the file by hand, without a result.
  String casesText() {
    final cases = readJsonObject(casesFile)!;
    final home = Directory.systemTemp.createTempSync('phone_prompt');
    try {
      final diet = DietHome(home.path);
      writeJsonFile(diet.foodBank, cases['bank']);
      final bank = FoodBank(diet);
      return _textOf({
        'bank': cases['bank'],
        'messages': [
          for (final row in _rowsOf(cases, 'messages'))
            {
              'text': row['text'],
              'message': ClaudeEstimator.contentOf(
                bank,
                row['text'] as String?,
                null,
              ).single['text'],
            },
        ],
        'answers': [
          for (final row in _rowsOf(cases, 'answers'))
            {'answer': row['answer'], 'estimate': _verdictOn(row['answer'])},
        ],
      });
    } finally {
      home.deleteSync(recursive: true);
    }
  }

  /// Writes both files.
  void write() {
    promptFile.writeAsStringSync(promptText());
    casesFile.writeAsStringSync(casesText());
  }

  static List<Map<String, Object?>> _rowsOf(
    Map<String, Object?> cases,
    String name,
  ) => (cases[name]! as List<Object?>).cast();

  /// The checked estimate; null when [answer] is refused.
  static Map<String, Object?>? _verdictOn(Object? answer) {
    try {
      final estimate = Estimate.from(answer);
      final hasParts = (answer! as Map<String, Object?>)['components'] != null;
      return {
        'desc': estimate.desc,
        ...estimate.numbers,
        'components': hasParts ? estimate.components : null,
      };
    } on InvalidEstimate {
      return null;
    }
  }

  static String _textOf(Object? value) =>
      '${pythonJsonEncode(value, indent: 1, ascii: false)}\n';
}
