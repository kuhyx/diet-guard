/// The phone's copy of the meal prompt and its cases are what this code makes.
library;

import 'dart:io';

import 'package:diet_guard_pc/phone_prompt.dart';
import 'package:test/test.dart';

const _hint = 'run: dart run tool/phone_meal_prompt.dart';

void main() {
  final files = PhonePrompt(Directory('../..'));

  test('the app ships this prompt and schema', () {
    expect(
      files.promptFile.readAsStringSync(),
      files.promptText(),
      reason: _hint,
    );
  });

  test('the shared cases are what this PC does', () {
    expect(
      files.casesFile.readAsStringSync(),
      files.casesText(),
      reason: _hint,
    );
  });
}
