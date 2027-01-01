/// Brings each file besides the food log in step with the other devices.
library;

import 'package:collection/collection.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/services/kuchnia_errors.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:diet_guard_pc/src/kuchnia_files.dart';
import 'package:diet_guard_pc/src/meal_plans.dart';
import 'package:diet_guard_pc/src/schedule_store.dart';
import 'package:diet_guard_pc/src/sync/body_records.dart';
import 'package:diet_guard_pc/src/sync/budget_records.dart';
import 'package:diet_guard_pc/src/sync/device_files.dart';
import 'package:diet_guard_pc/src/sync/item_records.dart';
import 'package:diet_guard_pc/src/sync/login_records.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';
import 'package:diet_guard_pc/src/workout_sources.dart';
import 'package:python_compat/python_compat.dart';

/// Takes the records of the other devices into the files here, and writes
/// the outcome for them. One method for each file.
class SharedFiles {
  /// Creates it over the files in the shared store.
  const new(this.files);

  /// The files of all devices.
  final DeviceFiles files;

  DietHome get _home => files.home;

  /// The budget, its history and the meal times.
  Future<void> budget() async {
    const file = 'budget.json';
    final (store, meals) = (BudgetStore(_home), ScheduleStore(_home));
    final merged = await files.gather(
      budgetToRecords(
        store.readRecord(),
        store.entries(),
        meals.entries(),
        files.node,
      ),
      file,
    );
    final doc = recordsToBudget(merged);
    if (doc == null) return;
    store.writeRecord(doc.record);
    if (doc.budgets.isNotEmpty) store.writeEntries(doc.budgets);
    if (doc.meals.isNotEmpty) meals.writeEntries(doc.meals);
    await files.put(file, encodeRecords(merged));
  }

  /// The learned foods. Only foods of the log here stay: the log is shared
  /// too, so a food it lacks was deleted.
  Future<void> foods() async {
    const file = 'food_bank.json';
    final bank = FoodBank(_home);
    final local = bank.read();
    final merged = await files.gather(foodsToRecords(local, files.node), file);
    if (merged.isEmpty) return;
    final kept = {
      for (final MapEntry(:key, :value) in recordsToFoods(merged).entries)
        if (local.containsKey(key)) key: value,
    };
    bank.write(kept);
    await files.put(file, encodeRecords(foodsToRecords(kept, files.node)));
  }

  /// The foods that the user described by hand.
  Future<void> manualFoods() async {
    const file = 'food_bank_manual.json';
    final bank = FoodBank(_home);
    final merged = await files.gather(
      editedToRecords(bank.readManual(), files.node),
      file,
      primaryOnly: true,
    );
    if (merged.isEmpty) return;
    bank.writeManual(recordsToEdited(merged));
    await files.put(file, encodeRecords(merged));
  }

  /// The catering login. One that was only typed into the file here starts
  /// it when no device has sent one.
  Future<void> cateringLogin() async {
    const file = 'kuchnia.json';
    final local = KuchniaFiles(_home);
    final held = local.syncedCredential();
    var merged = await files.gather(loginToRecords(held, files.node), file);
    if (merged.isEmpty) merged = loginToRecords(_typedLogin(), files.node);
    final login = recordsToLogin(merged);
    if (login == null) return;
    if (login != held) {
      writeSecret(
        _home.kuchniaSyncedCredential,
        pythonJsonEncode({
          'username': login.username,
          'password': login.password,
          't': login.edited,
        }),
      );
    }
    await files.put(file, encodeRecords(merged));
  }

  CateringLogin? _typedLogin() {
    final file = _home.kuchniaCredentials;
    if (!file.existsSync()) return null;
    try {
      final (:username, :password) = KuchniaFiles(_home).credentials();
      return (
        username: username,
        password: password,
        edited: isoLocalSeconds(file.lastModifiedSync()),
      );
    } on KuchniaError {
      return null;
    }
  }

  /// The body file, with the [weighIns] of the phone and
  /// the workouts that this device knows.
  Future<void> body(List<WeightCandidate> weighIns) async {
    const file = 'body.json';
    final store = BodyStore(_home)..applyWeightCandidates(weighIns);
    final workouts = WorkoutSources(_home);
    if (workouts.available) store.setActivity(workouts.collect());
    final merged = await files.gather(
      bodyToRecords(store.read(), files.node),
      file,
      primaryOnly: true,
    );
    if (merged.isEmpty) return;
    store.write(recordsToBody(merged));
    await files.put(file, encodeRecords(merged, sortKeys: true));
  }

  /// The meal plans.
  Future<void> mealPlans() async {
    const file = 'meal_plans.json';
    final store = MealPlanStore(_home);
    final local = store.read();
    final merged = await files.gather(
      editedToRecords(local, files.node),
      file,
      primaryOnly: true,
    );
    if (merged.isEmpty) return;
    final plans = recordsToEdited(merged);
    if (!const DeepCollectionEquality().equals(plans, local)) {
      store.write(plans);
    }
    await files.put(file, encodeRecords(merged, ascii: false));
  }
}
