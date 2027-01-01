/// Writes `app/assets/phone_meal_prompt.json` and
/// `tests/fixtures/phone_meal_cases.json`. Run it after a change of
/// `skills/diet-food`, the schema, the message or the checks:
///
///     cd packages/diet_guard_pc; dart run tool/phone_meal_prompt.dart
library;

import 'dart:io';

import 'package:diet_guard_pc/phone_prompt.dart';

void main() =>
    PhonePrompt(Directory.fromUri(Platform.script.resolve('../../..'))).write();
