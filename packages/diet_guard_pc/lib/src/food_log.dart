/// The food log: each day's entries, signed, as raw JSON objects.
///
/// An entry stays the object that the file holds, so a field that this version
/// does not know survives a rewrite, and the signature keeps its bytes.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:python_compat/python_compat.dart';
import 'package:uuid/uuid.dart';

/// One row of the log.
typedef Entry = Map<String, Object?>;

/// The rows of each day, by `YYYY-MM-DD`.
typedef DayLog = Map<String, List<Entry>>;

/// Reads and writes `food_log.json`.
class FoodLog {
  /// Creates it over the files of [home].
  new(this.home);

  /// Where the file is.
  final DietHome home;

  /// Every row in the file, the deleted and the unsigned ones too.
  DayLog readRaw() {
    final data = readJsonObject(home.foodLog);
    if (data == null) {
      if (home.foodLog.existsSync()) {
        home.warn('Cannot read food log ${home.foodLog.path}');
      }
      return {};
    }
    return {
      for (final MapEntry(:key, :value) in data.entries)
        if (value is List<Object?>) key: [...value.whereType<Entry>()],
    };
  }

  /// Replaces the file.
  void writeRaw(DayLog log) => writeJsonFile(home.foodLog, log, indent: 2);

  /// Whether [entry] counts: signed by us, or unsigned on a PC with no key.
  bool isValid(Entry entry) => entry['hmac'] is String
      ? home.integrity.verify(entry)
      : home.integrity.sign({'_probe': true}) == null;

  /// The rows that count, without the deleted ones and the empty days.
  DayLog load() => {
    for (final MapEntry(:key, :value) in readRaw().entries)
      if ([
            for (final entry in value)
              if (isValid(entry) && !_isDeleted(entry)) entry,
          ]
          case final kept when kept.isNotEmpty)
        key: kept,
  };

  static bool _isDeleted(Entry entry) => pythonTruthOf(entry['deleted']);

  /// Adds a meal at [when], or now; a time in the past is an error.
  Entry logMeal(
    String description,
    Nutrition nutrition, {
    int? slot,
    List<Entry>? components,
    DateTime? when,
  }) {
    if (when != null && when.isBefore(home.now())) {
      throw ArgumentError('cannot log a meal in the past');
    }
    return store(const Uuid().v4(), when ?? home.now(), {
      'desc': description,
      'grams': nutrition.grams,
      'kcal': nutrition.kcal,
      'protein_g': nutrition.proteinG,
      'carbs_g': nutrition.carbsG,
      'fat_g': nutrition.fatG,
      'source': nutrition.source,
      if (slot != null) ...slotFields(slot),
      'components': ?components,
    });
  }

  /// Signs the row and appends it to its day.
  Entry store(String id, DateTime when, Entry fields) {
    final entry = <String, Object?>{
      'id': id,
      'time': isoLocalSeconds(when.toLocal()),
      ...fields,
    };
    final signature = home.integrity.sign(entry);
    if (signature == null) {
      home.warn('HMAC key unavailable - logging unsigned entry');
    } else {
      entry['hmac'] = signature;
    }
    final log = readRaw();
    (log[localDateKey(when.toLocal())] ??= []).add(entry);
    writeRaw(log);
    return entry;
  }
}

/// The calories of [entry].
double entryKcal(Entry entry) => asFloat(entry['kcal']);
