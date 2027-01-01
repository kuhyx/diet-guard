/// `kuchnia`: the catering delivery of today.
library;

import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/services/kuchnia_spread.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:diet_guard_pc/src/schedule_store.dart';
import 'package:python_compat/python_compat.dart';

/// Imports the delivery; with `--log` it also logs the dishes as eaten.
class CateringCommand {
  /// Creates the command.
  const new(
    this.kuchnia, {
    required this.emit,
    required this.ask,
    required this.publish,
  });

  /// The catering account.
  final Kuchnia kuchnia;

  /// Prints one line.
  final void Function(String) emit;

  /// Prints a question and returns the answer.
  final String Function(String question) ask;

  /// Sends the change to the other devices; null when it went out.
  final Future<String?> Function() publish;

  /// Runs it; returns the exit code.
  Future<int> run(Map<String, Object> values) async {
    final home = kuchnia.home;
    final (:dishes, :reason) = await kuchnia.refresh(home.now());
    if (reason != null) {
      emit('catering unavailable: $reason');
      return 1;
    }
    if (dishes.isEmpty) {
      emit('no catering delivery today.');
      return 0;
    }
    final slotted = assignSlots(
      dishes,
      daySlots(ScheduleStore(home).current()),
    );
    emit('${dishes.length} dish(es) delivered today, banked:');
    for (final SlottedDish(:dish, :slot) in slotted) {
      emit(
        '  ${slotLabel(slot)}  ${dish.name}  '
        '(${pythonGeneral(dish.kcal)} kcal, ${pythonGeneral(dish.grams)} g)',
      );
    }
    final total = pythonSum([for (final dish in dishes) dish.kcal]);
    emit('  total: ${pythonGeneral(total)} kcal');
    if (!values.containsKey('--log')) {
      emit('not logged -- pass --log to record these as eaten.');
      return 0;
    }
    await _log(kuchnia.fillPlan(slotted), sure: values.containsKey('--yes'));
    return 0;
  }

  Future<void> _log(List<SlottedDish> plan, {required bool sure}) async {
    if (plan.isEmpty) {
      emit('every slot already logged today; nothing to add.');
      return;
    }
    if (!sure) {
      final answer = ask(
        "log ${plan.length} into today's empty slots as eaten? [y/N] ",
      );
      if (pythonStrip(answer).toLowerCase() != 'y') {
        emit('nothing logged.');
        return;
      }
    }
    emit('logged ${kuchnia.logDishes(plan).length} meal(s).');
    final failure = await publish();
    if (failure != null) {
      emit('saved locally, not yet published ($failure).');
    }
  }
}
