/// Changes to rows that are in the log already, and rows with an id of ours.
library;

import 'package:diet_guard/models/food_entry.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:python_compat/python_compat.dart';

/// The fields of a meal, in the order that the file has them.
Entry mealFields(
  String description,
  Nutrition nutrition, {
  int? slot,
  List<Entry>? components,
}) => {
  'desc': description,
  'grams': nutrition.grams,
  'kcal': nutrition.kcal,
  'protein_g': nutrition.proteinG,
  'carbs_g': nutrition.carbsG,
  'fat_g': nutrition.fatG,
  'source': nutrition.source,
  if (slot != null) ...slotFields(slot),
  'components': ?components,
};

/// What [entry] says, for code that only reads it. A field with a wrong type
/// counts as empty, as in the Python twin.
FoodEntry toFoodEntry(Entry entry) {
  String text(String key, String none) => switch (entry[key]) {
    null => none,
    final value => pythonStrOf(value),
  };
  return FoodEntry(
    id: entry['id'] is String ? entry['id']! as String : null,
    time: text('time', ''),
    desc: text('desc', ''),
    grams: asFloat(entry['grams']),
    kcal: entryKcal(entry),
    proteinG: asFloat(entry['protein_g']),
    carbsG: asFloat(entry['carbs_g']),
    fatG: asFloat(entry['fat_g']),
    source: text('source', ''),
    slotMinute: entrySlotMinute(entry),
    deleted: pythonTruthOf(entry['deleted']),
  );
}

/// Edits of the food log.
extension LogEdits on FoodLog {
  /// [entry] with a new signature, for a row that changed.
  Entry resign(Entry entry) {
    final bare = {...entry}..remove('hmac');
    final signature = home.integrity.sign(bare);
    return signature == null ? bare : (bare..['hmac'] = signature);
  }

  /// Marks the last row of today as deleted; null if there is none.
  Entry? undoLastToday() {
    final log = readRaw();
    final rows = log[localDateKey(home.now())] ?? const [];
    for (var i = rows.length - 1; i >= 0; i--) {
      if (pythonTruthOf(rows[i]['deleted'])) continue;
      final gone = resign({...rows[i], 'deleted': true});
      rows[i] = gone;
      writeRaw(log);
      return gone;
    }
    return null;
  }

  /// The row with [id], a deleted one too.
  Entry? find(String id) {
    for (final rows in readRaw().values) {
      for (final row in rows) {
        if (row['id'] == id) return row;
      }
    }
    return null;
  }

  /// Logs a meal under an [id] that the caller chose.
  Entry logMealAs(
    String id,
    String description,
    Nutrition nutrition, {
    int? slot,
    List<Entry>? components,
  }) => store(
    id,
    home.now(),
    mealFields(description, nutrition, slot: slot, components: components),
  );
}
