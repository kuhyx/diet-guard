/// Reads a time of the day as kuhy types it.
library;

import 'package:python_compat/python_compat.dart';

final RegExp _clock = RegExp(r'^([0-9]{1,2})(?::([0-9]{2}))?$');

/// The minute of the day in [text]: `7`, `07:15` or `20`.
int minuteOfText(String text) {
  final match = _clock.firstMatch(pythonStrip(text));
  if (match == null) {
    throw FormatException(
      'invalid time ${pythonReprOf(text)}, expected HH:MM (e.g. 07:15) or HH',
    );
  }
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  if (hour >= 24 || minute >= 60) {
    throw FormatException(
      'invalid time ${pythonReprOf(text)}: hour must be 0-23 and minutes 0-59',
    );
  }
  return hour * 60 + minute;
}
