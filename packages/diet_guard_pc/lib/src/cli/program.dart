/// Puts the real parts together behind the `diet_guard` program.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/stdio.dart';
import 'package:diet_guard_pc/src/claude/worker.dart';
import 'package:diet_guard_pc/src/cli/diet_cli.dart';
import 'package:diet_guard_pc/src/cli/lock_window.dart';
import 'package:diet_guard_pc/src/cli/sync_commands.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/mcp/meal_server.dart';
import 'package:diet_guard_pc/src/mcp/meal_tools.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:diet_guard_pc/src/sync/diet_sync.dart';
import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';

/// Reports the errors of this app under the name that Python used.
ErrorReporter dietErrors() =>
    ErrorReporter(app: 'diet-guard-gate', repo: 'kuhyx/diet-guard');

/// Shows [question] and returns the answer, without the spaces around it.
String askOnTerminal(String question) {
  stdout.writeln(question);
  return pythonStrip(stdin.readLineSync(encoding: utf8) ?? '');
}

/// The program for [home]. The lock program and the skill are in [folder],
/// next to the program itself.
DietCli dietCli(
  DietHome home,
  Directory folder, {
  DietSync? sync,
  GateCheck? gate,
}) {
  final shared = sync ?? DietSync(home);
  final check = gate ?? GateCheck(home);
  final publisher = Publisher(home, sync: shared.tryRun);
  final commands = SyncCommands(shared, emit: stdout.writeln);
  return DietCli(
    home,
    emit: stdout.writeln,
    complain: stderr.writeln,
    ask: askOnTerminal,
    publisher: publisher,
    pullLogs: shared.tryPullMeals,
    gate: check,
    lookup: NutritionLookup(home),
    kuchnia: Kuchnia(home),
    lockScreen: LockWindow(
      '${folder.path}/gate/diet_guard_gate',
      emit: stdout.writeln,
    ).show,
    others: {
      'sync': (_) => commands.run(),
      'prune-peers': commands.prune,
      'claude-worker': (_) => ClaudeWorker(
        check,
        skill: Directory('${folder.path}/skills/diet-food'),
        pull: shared.tryPullMeals,
        publish: publisher.publish,
      ).run(),
      'mcp': (_) async {
        final server = MealMcpServer(
          stdioChannel(input: stdin, output: stdout),
          MealTools(check, NutritionLookup(home), publish: publisher.publish),
        );
        await server.done;
        return 0;
      },
    },
  );
}

/// Runs the program; an error that nobody expected is reported and gives 1.
Future<int> runReporting(
  ErrorReporter errors,
  Future<int> Function() program,
) async {
  final done = Completer<int>();
  void fail(Object error, StackTrace stack) {
    errors.report('uncaught', error, stack);
    stderr.writeln('$error\n$stack');
    if (!done.isCompleted) done.complete(1);
  }

  unawaited(
    runZonedGuarded(() async {
      try {
        final code = await program();
        if (!done.isCompleted) done.complete(code);
      } on Object catch (error, stack) {
        fail(error, stack);
      }
    }, fail),
  );
  return await done.future;
}
