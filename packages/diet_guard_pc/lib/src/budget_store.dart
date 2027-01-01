/// The daily budget and the budgets of the days before.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/services/budget_schedule.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:diet_guard_pc/src/python_math.dart';

/// Why there is no budget to read.
class BudgetError implements Exception {
  /// Creates it with the words of the Python twin.
  const new(this.message, {required this.isMissing});

  /// What is wrong.
  final String message;

  /// Whether `init` never ran, as against a file that is broken.
  final bool isMissing;

  @override
  String toString() => message;
}

/// How Python writes the first moment; the app writes it in its own way.
const String kEpochIso = '1970-01-01T00:00:00+00:00';

/// The protein target for each kilogram of weight.
const double kProteinPerKg = 1.8;

/// Reads and writes `.budget` and `.budget_history`.
class BudgetStore {
  /// Creates it over the files of [home].
  const new(this.home);

  /// Where the files are.
  final DietHome home;

  /// Whether `init` ran once.
  bool get isInitialized => home.budget.existsSync();

  /// The budget record as the file holds it; null if it cannot be read.
  Map<String, Object?>? readRecord() => readJsonObject(home.budget);

  /// Replaces the budget record alone, as a sync does.
  void writeRecord(Map<String, Object?> record) =>
      writeJsonFile(home.budget, record);

  Map<String, Object?> _record() {
    if (!isInitialized) {
      throw const BudgetError(
        'daily budget has not been initialized',
        isMissing: true,
      );
    }
    return readRecord() ?? (throw _corrupt);
  }

  static const _corrupt = BudgetError(
    'daily budget file is corrupt',
    isMissing: false,
  );

  /// The calories for a day, as of now.
  int daily() => switch (_record()['b']) {
    final int kcal => kcal,
    _ => throw _corrupt,
  };

  /// The weight that the budget was made for.
  double? weight() => switch (_record()['w']) {
    final num kg => kg.toDouble(),
    _ => null,
  };

  /// The grams of protein for a day; null without a weight.
  double? proteinTarget() {
    try {
      final kg = weight();
      return kg == null ? null : pythonRound(kg * kProteinPerKg, 1);
    } on BudgetError {
      return null;
    }
  }

  /// The history file as it is; null if it cannot be read.
  Map<String, Object?>? readHistory() => readJsonObject(home.budgetHistory);

  /// Each change of the budget, oldest first.
  List<BudgetEntry> entries() {
    final raw = readHistory();
    final stored = raw?['v'] == 1 ? raw!['e'] : null;
    if (stored is! Map<String, Object?>) return const [];
    return _sorted([
      for (final MapEntry(:key, :value) in stored.entries)
        if (value case {'b': final int kcal})
          _entry(key, kcal, (value as Map<String, Object?>)['t']),
    ]);
  }

  static BudgetEntry _entry(String day, int kcal, Object? edited) =>
      BudgetEntry(
        effectiveFrom: day,
        kcal: kcal,
        editedAt: edited is String ? edited : kEpochIso,
      );

  /// Replaces the history.
  void writeEntries(List<BudgetEntry> entries) =>
      writeJsonFile(home.budgetHistory, BudgetSchedule.encode(entries));

  void _seedIfEmpty(Map<String, Object?>? record) {
    if (entries().isNotEmpty) return;
    if (record?['b'] case final int kcal) {
      writeEntries([_entry(kEpochDay, kcal, record!['t'])]);
    }
  }

  /// The budget of every day; [fallback] is for the days before the first.
  BudgetSchedule schedule({required int fallback}) {
    _seedIfEmpty(readRecord());
    return BudgetSchedule(entries(), fallback: fallback);
  }

  /// Sets the budget from today on. The days before keep the one they had:
  /// the old value goes into the history first.
  void write(int kcal, {double? weightKg}) {
    _seedIfEmpty(readRecord());
    writeRecord({
      'v': 2,
      'b': kcal,
      't': isoLocalSeconds(home.now()),
      if (weightKg != null) 'w': pythonRound(weightKg, 1),
    });
    final now = home.now();
    final day = localDateKey(now);
    writeEntries(
      _sorted([
        for (final entry in entries())
          if (entry.effectiveFrom != day) entry,
        _entry(day, kcal, isoLocalSeconds(now)),
      ]),
    );
  }
}

List<BudgetEntry> _sorted(List<BudgetEntry> entries) =>
    entries..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
