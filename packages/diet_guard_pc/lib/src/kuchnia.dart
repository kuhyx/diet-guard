/// Brings the catering's dishes of a day, and logs the ones that are due.
library;

import 'dart:async';
import 'dart:io';

import 'package:diet_guard/models/kuchnia_dish.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/services/kuchnia_client.dart';
import 'package:diet_guard/services/kuchnia_errors.dart';
import 'package:diet_guard/services/kuchnia_orders.dart';
import 'package:diet_guard/services/kuchnia_spread.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia_files.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

/// The dishes of a day, and why there are none.
typedef Delivery = ({List<KuchniaDish> dishes, String? reason});

/// The source of a dish in the log.
const String kKuchniaSource = 'kuchnia wikinga';

/// The id of a dish that is logged by itself: the phone makes the same one, so
/// the two logs agree.
String autologId(String day, String key) =>
    const Uuid().v5(Namespace.url.value, 'kuchnia:$day:$key');

/// The catering as the PC uses it.
class Kuchnia {
  /// Creates it over the files of [home]; tests pass their own [newClient].
  new(this.home, {this.newClient = http.Client.new})
    : files = KuchniaFiles(home);

  /// Where the files are.
  final DietHome home;

  /// Makes the HTTP client of one import.
  final http.Client Function() newClient;

  /// The files of the catering.
  final KuchniaFiles files;

  /// Adds [dishes] to the foods, and returns how many are new or changed.
  int bank(List<KuchniaDish> dishes) {
    final bank = FoodBank(home);
    final known = bank.readManual();
    var written = 0;
    for (final dish in dishes) {
      final record = dish.toBankRecord();
      final before = known[foodKey(dish.name)];
      if (before != null &&
          record.entries.every(
            (field) => field.key == 'count' || before[field.key] == field.value,
          )) {
        continue;
      }
      bank.addManual(dish.name, record);
      written++;
    }
    return written;
  }

  /// Gets the dishes of [day] from the panel. If that fails, the ones that
  /// came before count.
  Future<Delivery> refresh(DateTime day) async {
    final stamp = isoDay(day);
    final List<KuchniaDish> dishes;
    try {
      dishes = await _fetch(day);
    } on KuchniaError catch (error) {
      final kept = files.delivery(stamp);
      return kept.isNotEmpty
          ? (dishes: kept, reason: null)
          : (dishes: const <KuchniaDish>[], reason: error.message);
    }
    bank(dishes);
    if (dishes.isNotEmpty) files.saveDelivery(stamp, dishes);
    return (dishes: dishes, reason: null);
  }

  Future<List<KuchniaDish>> _fetch(DateTime day) async {
    final login = files.credentials();
    final cookie = files.sessionCookie();
    final session = KuchniaSession(
      username: login.username,
      password: login.password,
      passwordPlace: home.kuchniaCredentials.path,
      client: newClient(),
    )..sessionCookie = cookie;
    try {
      return await fetchDishes(session, day);
    } finally {
      if (session.sessionCookie != cookie) {
        files.keepSessionCookie(session.sessionCookie);
      }
      session.close();
    }
  }

  /// [refresh], but only once a day.
  Future<Delivery> refreshOnce(DateTime day) async {
    final stamp = isoDay(day);
    if (files.lastImportDay() == stamp) {
      return (dishes: files.delivery(stamp), reason: null);
    }
    final result = await refresh(day);
    if (result.reason == null && result.dishes.isNotEmpty) {
      files.recordImportDay(stamp);
    }
    return result;
  }

  /// The numbers of [dish], to log them.
  static Nutrition nutritionOf(KuchniaDish dish) => Nutrition(
    kcal: dish.kcal,
    proteinG: dish.proteinG,
    carbsG: dish.carbsG,
    fatG: dish.fatG,
    grams: dish.grams,
    source: kKuchniaSource,
  );

  /// The dishes whose slot has no meal yet.
  List<SlottedDish> fillPlan(List<SlottedDish> slotted) {
    final today = Today(home);
    final taken = satisfiedSlots([
      for (final row in today.entries()) ?entrySlotMinute(row),
    ], today.schedule.current());
    return [
      for (final item in slotted)
        if (!taken.contains(item.slot)) item,
    ];
  }

  /// Logs the [chosen] dishes that are not there yet, and returns their names.
  List<String> logDishes(List<SlottedDish> chosen) {
    final today = Today(home);
    final there = {
      for (final row in today.entries())
        (foodKey(toFoodEntry(row).desc), entrySlotMinute(row)),
    };
    return [
      for (final SlottedDish(:dish, :slot) in chosen)
        if (there.add((foodKey(dish.name), slot))) _logged(today, dish, slot),
    ];
  }

  static String _logged(Today today, KuchniaDish dish, int slot) {
    today.log.logMeal(dish.name, nutritionOf(dish), slot: slot);
    return dish.name;
  }

  /// Logs the dishes of the slots that are due, and returns how many.
  Future<int> autologDue(
    GateCheck gate,
    void Function(String line) emit, {
    Duration limit = const Duration(seconds: 5),
  }) async {
    final due = await gate.dueSlots();
    if (due.isEmpty) return 0;
    final now = home.now();
    Delivery delivery;
    try {
      delivery = await refresh(now).timeout(limit);
    } on TimeoutException {
      delivery = (
        dishes: const [],
        reason: 'catering fetch timed out after ${limit.inSeconds}s',
      );
    } on Object catch (error) {
      home.warn('catering fetch failed: $error');
      delivery = (
        dishes: const [],
        reason: 'catering fetch failed (unexpected error)',
      );
    }
    if (delivery.reason case final reason?) {
      emit('catering auto-log skipped: ${reason.split('\n').first}');
      return 0;
    }
    try {
      final written = logDue(delivery.dishes, due, isoDay(now));
      if (written.isNotEmpty) {
        emit('catering auto-logged: ${written.join(', ')}');
      }
      return written.length;
    } on FileSystemException catch (error) {
      home.warn('catering auto-log failed while writing: $error');
      emit('catering auto-log skipped: could not write the log (disk error)');
      return 0;
    }
  }

  /// Logs those of [dishes] whose slot is in [due]. One that was logged for
  /// [day] before stays as it is, also if it was deleted since.
  List<String> logDue(List<KuchniaDish> dishes, List<int> due, String day) {
    final today = Today(home);
    final written = <String>[];
    for (final item in assignSlots(dishes, today.schedule.current().slots())) {
      if (!due.contains(item.slot)) continue;
      final id = autologId(day, item.dish.autologKey);
      if (today.log.find(id) != null) continue;
      today.log.logMealAs(
        id,
        item.dish.name,
        nutritionOf(item.dish),
        slot: item.slot,
      );
      written.add(item.dish.name);
    }
    return written;
  }
}
