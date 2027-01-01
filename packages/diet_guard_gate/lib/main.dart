/// `diet_guard_gate [--demo]`: the lock that asks for the meals.
///
/// Only `diet_guard gate` starts it, after its checks. The exit codes: 0 when
/// the lock is over, 3 when none was shown, else it broke.
library;

import 'dart:io';

import 'package:diet_guard_gate/src/gate_program.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:gatelock_window/gatelock_window.dart';

void main(List<String> arguments) {
  final folder = File(Platform.resolvedExecutable).parent.parent;
  runLock(dietErrors(), (run) {
    final home = DietHome.ofUser();
    final sync = DietSync(home);
    return GateProgram(
      GateCheck(home),
      isDemo: arguments.contains('--demo'),
      screen: GtkXScreen(),
      pull: sync.tryPullMeals,
      publish: Publisher(home, sync: sync.tryRun).publish,
      askClaude: askWith(
        ClaudeEstimator(
          ClaudeModel(
            ClaudeHome(home, Directory('${folder.path}/skills/diet-food')),
          ),
          FoodBank(home),
        ).estimate,
      ),
      emit: stdout.writeln,
    ).run(run.show);
  });
}
