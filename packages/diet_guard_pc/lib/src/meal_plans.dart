/// The meal plans that Claude wrote, kept in `meal_plans.json`.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:python_compat/python_compat.dart';

/// One plan, as the file has it.
typedef MealPlan = Map<String, Object?>;

/// Reads and writes the plans.
class MealPlanStore {
  /// Creates it over the files of [home].
  const new(this.home);

  /// Where the file is.
  final DietHome home;

  /// Every plan by id, the deleted ones too.
  Map<String, MealPlan> read() =>
      readJsonRecords(home.mealPlans, home.warn, 'Meal plans file');

  /// Replaces the file.
  void write(Map<String, MealPlan> plans) =>
      writeJsonFile(home.mealPlans, plans, ascii: false);

  /// When [plan] changed last.
  static String editTime(MealPlan plan) =>
      plan['t'] is String ? plan['t']! as String : kEpochIso;

  /// The plans that are not deleted, the latest start first.
  List<(String, MealPlan)> visible() {
    String from(MealPlan plan) =>
        plan.containsKey('from') ? pythonStrOf(plan['from']) : '';
    return [
      for (final MapEntry(:key, :value) in read().entries)
        if (!pythonTruthOf(value['deleted'])) (key, value),
    ]..sort((a, b) {
      final byStart = from(b.$2).compareTo(from(a.$2));
      return byStart != 0 ? byStart : b.$1.compareTo(a.$1);
    });
  }

  /// Saves [plan] under [id].
  void save(String id, MealPlan plan) => write(
    read()
      ..[id] = {
        for (final key in const ['title', 'from', 'to', 'text', 'days'])
          if (plan.containsKey(key)) key: plan[key],
        't': isoLocalSeconds(home.now()),
      },
  );

  /// Deletes the plan with [id]; false if there is none.
  bool delete(String id) {
    final plans = read();
    if (!plans.containsKey(id) || pythonTruthOf(plans[id]!['deleted'])) {
      return false;
    }
    plans[id] = {'deleted': true, 't': isoLocalSeconds(home.now())};
    write(plans);
    return true;
  }
}
