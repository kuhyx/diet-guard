/// Turns the quick notes of the phone ("a bowl of something") into meals.
library;

import 'package:diet_guard/services/rough.dart';
import 'package:diet_guard_pc/src/claude/estimate.dart';
import 'package:diet_guard_pc/src/claude/estimator.dart';
import 'package:diet_guard_pc/src/claude/meal_handler.dart' show kClaudeSource;
import 'package:diet_guard_pc/src/claude/turns.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:python_compat/python_compat.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:uuid/uuid.dart';

/// Estimates the notes that wait, now and then.
class RoughSweeper {
  /// Works on [meals], guarded by [turns].
  new(
    this.meals,
    this.estimate,
    this.turns, {
    required this.pull,
    required this.publish,
    this.log = logToStderr,
  });

  static const _namespace = '8f0b7b52-0c1d-5a53-8f0e-2f6f7c9a1d34';

  // After so many unusable answers a note counts as unsure.
  static const _tries = 3;

  /// The food log.
  final FoodLog meals;

  /// Claude.
  final Estimator estimate;

  /// The guard of the food log.
  final Turns turns;

  /// Takes the new meals of the other devices.
  final Sync pull;

  /// Sends the log to the other devices.
  final Sync publish;

  /// Where the log lines go.
  final RelayLog log;

  final Map<String, int> _refused = {};

  /// The id of the meal that replaces the note [id].
  static String filledId(String id) => const Uuid().v5(_namespace, id);

  /// The notes that wait, oldest day first.
  List<Entry> waiting() {
    final log = meals.load();
    return [
      for (final day in log.keys.toList()..sort())
        for (final entry in log[day]!)
          if (entry['source'] == kRoughSource) entry,
    ];
  }

  /// Puts [answer] in the place of the note [id]; false when the note is gone.
  bool replace(String id, Estimate answer, String source) {
    final log = meals.readRaw();
    for (final entries in log.values) {
      final at = entries.indexWhere(
        (entry) => entry['id'] == id && !pythonTruthOf(entry['deleted']),
      );
      if (at < 0) continue;
      final note = entries[at];
      entries[at] = meals.resign({...note, 'deleted': true});
      final filled = filledId(id);
      if (entries.every((entry) => entry['id'] != filled)) {
        entries.add(
          meals.resign({
            'id': filled,
            for (final key in const ['time', 'slot', 'slot_min'])
              if (note.containsKey(key)) key: note[key],
            'desc': answer.desc,
            ...answer.numbers,
            'source': source,
            if (answer.components.isNotEmpty) 'components': answer.components,
          }),
        );
      }
      meals.writeRaw(log);
      return true;
    }
    return false;
  }

  /// One round; gives the number of notes that were replaced.
  Future<int> sweep() async {
    if (await turns.run(pull) case final reason?) {
      log('INFO', 'rough notes wait, no fresh log: $reason');
      return 0;
    }
    var done = 0;
    for (final note in waiting()) {
      try {
        if (await _answer('${note['id']}', pythonStrOf(note['desc']))) done++;
      } on EstimateError catch (error) {
        log('WARNING', 'rough notes wait, Claude is out: $error');
        break;
      }
    }
    if (done > 0) {
      final reason = await turns.run(publish);
      log('INFO', 'rough notes answered: $done (publish: ${reason ?? 'ok'})');
    }
    return done;
  }

  Future<bool> _answer(String id, String text) async {
    var source = kClaudeSource;
    Estimate answer;
    try {
      answer = await estimate(text, null);
    } on EstimateError catch (error) {
      if (error.code != EstimateError.invalid) rethrow;
      final refused = _refused[id] = (_refused[id] ?? 0) + 1;
      if (refused < _tries) return false;
      source = kUnsureSource;
      answer = Estimate.nothing(text);
    }
    return await turns.run(() async => replace(id, answer, source));
  }
}
