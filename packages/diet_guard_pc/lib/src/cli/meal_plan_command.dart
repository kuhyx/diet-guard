/// `meal-plan`: lists, shows, adds and deletes meal plans.
library;

import 'dart:io';

import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/meal_plans.dart';
import 'package:python_compat/python_compat.dart';

final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// The meal plans on the command line.
class MealPlanCommand {
  /// Creates the command.
  const new(this.home, {required this.emit, required this.publish});

  /// Where the files are and what time it is.
  final DietHome home;

  /// Prints one line.
  final void Function(String) emit;

  /// Sends the change to the other devices; null when it went out.
  final Future<String?> Function() publish;

  /// Runs it; returns the exit code.
  Future<int> run(Map<String, Object> values) async {
    final action = values['action'] ?? 'list';
    final target = values['target'] as String?;
    if (action == 'add') return await _add(values, target ?? '');
    final store = MealPlanStore(home);
    if (action == 'list') {
      final plans = store.visible();
      if (plans.isEmpty) emit('no meal plans yet.');
      for (final (id, plan) in plans) {
        final [from, to, title] = [
          for (final key in const ['from', 'to', 'title'])
            pythonStrOf(plan[key]),
        ];
        emit('$id  $from .. $to  $title');
      }
      return 0;
    }
    final plan = store.read()[target ?? ''];
    if (target == null || plan == null || pythonTruthOf(plan['deleted'])) {
      emit('no meal plan ${target == null ? 'None' : pythonReprOf(target)}.');
      return 1;
    }
    if (action == 'delete') {
      store.delete(target);
      emit('deleted meal plan $target.');
      await publish();
      return 0;
    }
    emit(plan.containsKey('text') ? pythonStrOf(plan['text']) : '');
    return 0;
  }

  Future<int> _add(Map<String, Object> values, String target) async {
    if (target.isEmpty) {
      emit('add needs a Markdown file.');
      return 1;
    }
    final path = PythonPath(target);
    final String text;
    try {
      text = File(path.text)
          .readAsStringSync()
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n');
    } on FileSystemException catch (error) {
      // A file that is not UTF-8 has no reason of the system.
      emit(
        'cannot read ${path.text}: ${error.osError?.message ?? 'not UTF-8'}',
      );
      return 1;
    }
    String? given(String option) => switch (values[option]) {
      final String text when text.isNotEmpty => text,
      _ => null,
    };
    final id = given('--id') ?? path.stem;
    final made = path.suffix == '.json' ? _structured(text) : null;
    if (path.suffix == '.json' && made == null) {
      emit('${path.text} is not a plan: want {title, from, to, days: [...]}.');
      return 1;
    }
    String? field(String key) =>
        pythonTruthOf(made?[key]) ? pythonStrOf(made![key]) : null;
    final start = id.length < 10 ? id : id.substring(0, 10);
    final first =
        given('--from') ?? field('from') ?? (_day.hasMatch(start) ? start : '');
    final last = given('--to') ?? field('to') ?? first;
    if (!_day.hasMatch(first) ||
        !_day.hasMatch(last) ||
        last.compareTo(first) < 0) {
      emit(
        'give --from/--to as YYYY-MM-DD (or name the file after the first '
        'day).',
      );
      return 1;
    }
    final title = given('--title') ?? field('title') ?? _titleOf(text, id);
    MealPlanStore(home).save(id, {
      'title': title,
      'from': first,
      'to': last,
      if (made == null) 'text': text else 'days': made['days'],
    });
    emit('saved meal plan $id ($first .. $last): $title');
    final failure = await publish();
    if (failure != null) {
      emit('saved locally, not yet published ($failure).');
    }
    return 0;
  }

  static String _titleOf(String text, String otherwise) {
    for (final line in pythonSplitLines(text)) {
      if (line.startsWith('# ')) return pythonStrip(line.substring(2));
    }
    return otherwise;
  }

  static MealPlan? _structured(String text) {
    try {
      return switch (pythonJsonDecode(text)) {
        final MealPlan plan when plan['days'] is List<Object?> => plan,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}
