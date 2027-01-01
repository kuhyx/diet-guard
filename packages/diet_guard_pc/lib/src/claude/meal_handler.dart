/// One request of the phone: the estimate, the slot and the log entry.
library;

import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard_pc/src/claude/estimate.dart';
import 'package:diet_guard_pc/src/claude/estimator.dart';
import 'package:diet_guard_pc/src/claude/meal_request.dart';
import 'package:diet_guard_pc/src/claude/turns.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

/// The `source` of a meal that Claude estimated.
const String kClaudeSource = 'claude';

/// Answers the requests of the kind `meal`.
class MealHandler {
  /// Asks [gate] for the due slots, and [estimate] for the numbers; [turns]
  /// guards the food log.
  const new(this.gate, this.estimate, this.turns, {this.log = logToStderr});

  /// The lock's view of the day.
  final GateCheck gate;

  /// Claude.
  final Estimator estimate;

  /// The guard of the food log.
  final Turns turns;

  /// Where the log lines go.
  final RelayLog log;

  FoodLog get _meals => FoodLog(gate.home);

  /// Serves [body], which also has the `rid` and the `created` of its request.
  Future<Map<String, Object?>> handle(Map<String, Object?> body) async {
    final rid = '${body['rid']}';
    if (_logged(rid) case final done?) {
      log('INFO', 'request $rid was logged before: answering from the log');
      return done;
    }
    if (isExpired(body['created'], gate.home.now())) {
      throw const RequestError('expired', 'request older than 24 h');
    }
    final MealRequest request;
    try {
      request = MealRequest.from(body);
    } on BadRequest catch (error) {
      throw RequestError('bad_request', error.message);
    }
    final Estimate answer;
    try {
      answer = await estimate(request.text, request.photo);
    } on EstimateError catch (error) {
      throw RequestError(error.code, error.message, retry: true);
    }
    return await turns.run(
      () async => _logged(rid) ?? await _store(rid, answer, request),
    );
  }

  Map<String, Object?>? _logged(String rid) =>
      switch (_meals.find(entryIdOf(rid))) {
        null => null,
        final entry => resultOf(entry),
      };

  Future<Map<String, Object?>> _store(
    String rid,
    Estimate answer,
    MealRequest request,
  ) async {
    final Estimate(:desc, :numbers, :components) = answer;
    return resultOf(
      _meals.logMealAs(
        entryIdOf(rid),
        desc,
        Nutrition(
          kcal: numbers['kcal']!,
          proteinG: numbers['protein_g']!,
          carbsG: numbers['carbs_g']!,
          fatG: numbers['fat_g']!,
          grams: numbers['grams']!,
          source: kClaudeSource,
        ),
        slot: await _slotFor(request),
        components: components.isEmpty ? null : components,
      ),
    );
  }

  /// A due meal goes to the oldest due slot, another one near the slot that
  /// the phone saw.
  Future<int> _slotFor(MealRequest request) async {
    final schedule = Today(gate.home).schedule.current();
    if (!request.isDue) return nearestSlot(request.slot, schedule);
    final now = gate.home.now();
    final due = await gate.dueSlots(now);
    return due.isEmpty ? slotForLog(now, schedule) : due.first;
  }

  /// What the phone gets for the logged [entry].
  static Map<String, Object?> resultOf(Entry entry) => {
    'entry_id': entry['id'],
    for (final key in const [
      'desc',
      'grams',
      'kcal',
      'protein_g',
      'carbs_g',
      'fat_g',
    ])
      key: entry[key],
    'slot_min': entrySlotMinute(entry),
    'time': entry['time'],
  };
}
