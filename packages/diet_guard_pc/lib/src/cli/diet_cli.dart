/// The `diet_guard` program: picks the command and runs it.
library;

import 'package:diet_guard_pc/src/cli/body_commands.dart';
import 'package:diet_guard_pc/src/cli/catering_command.dart';
import 'package:diet_guard_pc/src/cli/command_line.dart';
import 'package:diet_guard_pc/src/cli/gate_command.dart';
import 'package:diet_guard_pc/src/cli/log_commands.dart';
import 'package:diet_guard_pc/src/cli/meal_plan_command.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';

/// Runs one command with its arguments; returns the exit code.
typedef Command = Future<int> Function(Map<String, Object> values);

/// What the program needs from outside.
class DietCli {
  /// Creates the program.
  const new(
    this.home, {
    required this.emit,
    required this.complain,
    required this.ask,
    required this.publisher,
    required this.pullLogs,
    required this.gate,
    required this.lookup,
    required this.kuchnia,
    required this.lockScreen,
    this.others = const {},
  });

  /// Where the files are and what time it is.
  final DietHome home;

  /// Prints one line of the answer.
  final void Function(String) emit;

  /// Prints one line about wrong arguments.
  final void Function(String) complain;

  /// Prints a question and returns the answer.
  final String Function(String question) ask;

  /// Sends changes to the other devices.
  final Publisher publisher;

  /// Fetches the meals of the other devices; returns why it could not.
  final Sync pullLogs;

  /// Knows which meals are due.
  final GateCheck gate;

  /// Finds what a meal is worth.
  final NutritionLookup lookup;

  /// The catering account.
  final Kuchnia kuchnia;

  /// Shows the lock; false when none was shown.
  final Future<bool> Function({required bool isDemo}) lockScreen;

  /// The commands that run elsewhere, by name.
  final Map<String, Command> others;

  Map<String, Command> _commands() {
    final log = LogCommands(
      home,
      emit: emit,
      ask: ask,
      publish: publisher.publish,
      warm: () => kuchnia.refreshOnce(home.now()),
      gate: gate,
      lookup: lookup,
    );
    final body = BodyCommands(home, emit: emit, publish: publisher.publish);
    return {
      'init': (_) => log.init(),
      'ate': log.ate,
      'status': (_) => log.status(),
      'undo': (_) => log.undo(),
      'averages': (_) => log.averages(),
      'body': body.body,
      'bodyfat': body.bodyFat,
      'weight': body.weight,
      'profile': body.profile,
      'plan-week': body.planWeekDays,
      'kuchnia': CateringCommand(
        kuchnia,
        emit: emit,
        ask: ask,
        publish: publisher.publish,
      ).run,
      'meal-plan': MealPlanCommand(
        home,
        emit: emit,
        publish: publisher.publish,
      ).run,
      'gate': GateCommand(
        gate,
        emit: emit,
        publisher: publisher,
        pullLogs: pullLogs,
        kuchnia: kuchnia,
        lockScreen: lockScreen,
      ).run,
      ...others,
    };
  }

  /// Runs the command in [arguments]; returns the exit code. Wrong arguments
  /// give 2, as with argparse.
  Future<int> run(List<String> arguments) async {
    final commands = _commands();
    final name = arguments.firstOrNull;
    if (name == '-h' || name == '--help') {
      emit(_usage(commands.keys));
      return 0;
    }
    try {
      if (name == null) {
        throw const UsageError('the following arguments are required: command');
      }
      if (!commands.containsKey(name)) {
        throw UsageError(
          'argument command: invalid choice: ${pythonReprOf(name)} '
          '(choose from ${commands.keys.join(', ')})',
        );
      }
      // `plan-week` reads its days itself, so the command runs in here too.
      return await commands[name]!(readArguments(name, arguments.sublist(1)));
    } on HelpAsked {
      emit(_usageOf(name!));
      return 0;
    } on UsageError catch (error) {
      complain('diet_guard: error: ${error.message}');
      return 2;
    }
  }

  static String _usage(Iterable<String> commands) => [
    'usage: diet_guard COMMAND ...',
    'Log calories and check your daily budget.',
    for (final name in commands) '  ${_usageOf(name).substring(7)}',
  ].join('\n');

  static String _usageOf(String command) {
    final Arguments(:places, :options) = kCommands[command]!;
    return [
      'usage: diet_guard $command',
      for (final (:name, :optional, kind: _) in places)
        if (optional) '[$name]' else name,
      for (final MapEntry(key: name, value: option) in options.entries)
        if (option.values == 0) '[$name]' else '[$name ...]',
    ].join(' ');
  }
}
