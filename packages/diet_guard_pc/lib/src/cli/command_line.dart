/// The commands of `diet_guard` and how each reads its arguments.
library;

import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/week_plan.dart';
import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';

const _number = Option(kind: Kind.number);
const _integer = Option(kind: Kind.integer);
const _text = Option();
const _flag = Option.flag();

const Map<String, Option> _dated = {'--date': _text, '--delete': _flag};

/// What each command takes.
const Map<String, Arguments> kCommands = {
  'init': Arguments(),
  'ate': Arguments(
    places: [(name: 'description', kind: Kind.text, optional: false)],
    options: {
      '--grams': _number,
      '--kcal': _number,
      '--protein': _number,
      '--carbs': _number,
      '--fat': _number,
      '--per': _number,
      '--count': _number,
      '--date': _text,
      '--hour': _text,
    },
  ),
  'status': Arguments(),
  'undo': Arguments(),
  'averages': Arguments(),
  'body': Arguments(
    options: {
      '--direction': _text,
      '--amount': _number,
      '--weight-unit': _text,
      '--time-unit': _text,
      '--activity': _text,
      '--auto': _flag,
      '--no-auto': _flag,
      '--floor': _integer,
      '--at': _number,
      '--target-kg': _number,
      '--save': _flag,
    },
  ),
  'bodyfat': Arguments(
    places: [(name: 'pct', kind: Kind.number, optional: true)],
    options: _dated,
  ),
  'weight': Arguments(
    places: [(name: 'kg', kind: Kind.number, optional: true)],
    options: _dated,
  ),
  'profile': Arguments(
    options: {'--birth': _text, '--height': _number, '--sex': _text},
  ),
  'plan-week': Arguments(
    options: {'--target': _integer, '--day': Option(again: true)},
  ),
  'kuchnia': Arguments(options: {'--log': _flag, '--yes': _flag}),
  'meal-plan': Arguments(
    places: [
      (name: 'action', kind: Kind.text, optional: true),
      (name: 'target', kind: Kind.text, optional: true),
    ],
    options: {'--id': _text, '--title': _text, '--from': _text, '--to': _text},
  ),
  'gate': Arguments(options: {'--check': _flag, '--demo': _flag}),
  'sync': Arguments(),
  'prune-peers': Arguments(
    options: {
      '--keep': Option(again: true),
      '--backup-dir': _text,
      '--apply': _flag,
    },
  ),
  'claude-worker': Arguments(),
  'mcp': Arguments(),
};

final Map<String, List<String>> _choices = {
  '--direction': directions,
  '--weight-unit': weightUnits.keys.toList(),
  '--time-unit': timeUnits.keys.toList(),
  '--activity': activityChoices,
  '--sex': const ['m', 'f'],
  'action': const ['list', 'show', 'add', 'delete'],
};

/// The values of [command], by the name of the place or the option.
///
/// Throws a [UsageError] for what Python's argparse refuses too.
Map<String, Object> readArguments(String command, List<String> arguments) {
  final read = kCommands[command]!.read(arguments);
  if (read.unknown.isNotEmpty) {
    throw UsageError('unrecognized arguments: ${read.unknown.join(' ')}');
  }
  final values = read.values;
  for (final MapEntry(key: name, value: allowed) in _choices.entries) {
    final value = values[name];
    if (value == null || allowed.contains(value)) continue;
    throw UsageError(
      'argument $name: invalid choice: ${pythonReprOf('$value')} '
      '(choose from ${allowed.map(pythonReprOf).join(', ')})',
    );
  }
  // For `ate`, the date is checked with the slot, in its own words.
  for (final name in ['--birth', if (command != 'ate') '--date']) {
    if (values[name] case final String text) {
      final day = Day.tryParse(text);
      if (day == null) {
        throw UsageError(
          'argument $name: not a YYYY-MM-DD date: ${pythonReprOf(text)}',
        );
      }
      values[name] = '$day';
    }
  }
  return values;
}

/// Reads `mon=2500` as a weekday (0 is Monday) and its kcal.
(int, int) dayKcal(String text) {
  final cut = text.indexOf('=');
  final name = cut < 0 ? text : text.substring(0, cut);
  final day = weekdays.indexWhere(
    (weekday) => name.toLowerCase().startsWith(weekday.toLowerCase()),
  );
  final kcal = cut < 0 ? '' : text.substring(cut + 1);
  if (day < 0 || !RegExp(r'^[0-9]+$').hasMatch(kcal)) {
    throw UsageError(
      'argument --day: expected e.g. mon=2500, got ${pythonReprOf(text)}',
    );
  }
  return (day, int.parse(kcal));
}
