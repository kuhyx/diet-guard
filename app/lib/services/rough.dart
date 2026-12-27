/// Rough notes: entries that say something was eaten without saying how much.
///
/// ROUGH NOTE SPEC: `diet_guard/_rough.py` holds the text; keep both in sync.
/// They are checked against the same `tests/fixtures/rough_rules.json`.
library;

import 'package:diet_guard_app/models/food_entry.dart';

/// `source` of a note without calories: takes its slot now, estimated later.
const String kRoughSource = 'rough';

/// `source` of "something was eaten, nobody knows what".
const String kUnsureSource = 'unsure';

/// `source` of a confirmed "nothing was eaten": a true zero.
const String kSkippedSource = 'skipped';

/// `source` of a meal the small model on the phone estimated: food like any
/// other, but less sure than `claude`.
const String kPhoneModelSource = 'phone model';

/// `source` of a meal Claude on the phone estimated, the PC being out.
const String kPhoneClaudeSource = 'phone claude';

/// How many entries in a row without food make "nothing" worth asking about.
const int kAskAfter = 2;

/// What an entry stands for.
enum EntryKind {
  /// A note waiting for its estimate.
  rough,

  /// Eaten, unknown.
  unsure,

  /// Confirmed not eaten.
  skipped,

  /// A bare "nothing" nobody confirmed; never stored as a `source`.
  nothing,

  /// An ordinary entry.
  food,
}

const Set<EntryKind> _unknown = {EntryKind.rough, EntryKind.unsure};

const Set<EntryKind> _notFood = {
  EntryKind.unsure,
  EntryKind.skipped,
  EntryKind.nothing,
};

const String _trim = ' \t\r\n.,!?-–—_/';

const Set<String> _nothingWords = {
  '',
  '0',
  'ate nothing',
  "didn't eat",
  'didnt eat',
  'i ate nothing',
  'n',
  'n/a',
  'na',
  'nic',
  'nic nie jadlem',
  'nic nie jadłem',
  'nie jadlem',
  'nie jadłem',
  'nil',
  'no',
  'none',
  'nope',
  'nothing',
  'nothing eaten',
  'zero',
};

/// Whether [description] is only a way of writing "nothing".
bool isNothing(String description) {
  final text = description.toLowerCase();
  var start = 0;
  var end = text.length;
  while (start < end && _trim.contains(text[start])) {
    start++;
  }
  while (end > start && _trim.contains(text[end - 1])) {
    end--;
  }
  return _nothingWords.contains(text.substring(start, end));
}

/// What [entry] stands for.
EntryKind entryKind(FoodEntry entry) => switch (entry.source) {
  kRoughSource => EntryKind.rough,
  kUnsureSource => EntryKind.unsure,
  kSkippedSource => EntryKind.skipped,
  _ =>
    entry.kcal == 0 && isNothing(entry.desc)
        ? EntryKind.nothing
        : EntryKind.food,
};

/// Whether a day's [entries] hold no calories and do not confirm that.
bool isBlankDay(Iterable<FoodEntry> entries) =>
    !entries.any((entry) => entry.kcal > 0) &&
    entries.map(entryKind).any((k) => _unknown.contains(k) || k == .nothing);

/// Whether a day's total is known well enough to be averaged.
bool countsInAverage(Iterable<FoodEntry> entries) =>
    !isBlankDay(entries) && !entries.map(entryKind).any(_unknown.contains);

/// Whether another "nothing" is suspicious, given [recent] oldest first.
bool shouldAsk(List<FoodEntry> recent) =>
    recent.length >= kAskAfter &&
    recent
        .sublist(recent.length - kAskAfter)
        .map(entryKind)
        .every(_notFood.contains);

/// Whether an entry names a food worth suggesting again. A guess of the small
/// model does not: later estimates take the bank's numbers as the user's own.
bool isBankable(String description, String source) =>
    !const {
      kRoughSource,
      kUnsureSource,
      kSkippedSource,
      kPhoneModelSource,
    }.contains(source) &&
    !isNothing(description);
