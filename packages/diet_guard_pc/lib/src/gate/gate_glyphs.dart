/// The signs of the lock window, which has almost no words.
///
/// The Python twin is `_gatelock_glyphs.py`; the texts must be the same.
library;

import 'package:diet_guard/services/rough.dart';

/// Signs for the states of an action.
abstract final class Sign {
  /// Done, and the buttons that log or save.
  static const ok = '✓';

  /// Failed.
  static const error = '✗';

  /// Going on.
  static const busy = '⋯';

  /// Nothing there.
  static const empty = '∅';

  /// Not in the demo.
  static const demoOnly = '⊘';

  /// Look here.
  static const warn = '⚠';

  /// Not known.
  static const unsure = '?';

  /// Food, and the buttons that edit.
  static const food = '✎';

  /// Weight.
  static const amount = '⚖';

  /// Protein.
  static const protein = '●';

  /// Carbohydrates.
  static const carbs = '▲';

  /// Fat.
  static const fat = '■';

  /// The calories that may be eaten.
  static const budget = '⚑';

  /// Time.
  static const clock = '◷';

  /// An average.
  static const average = '⌀';

  /// The birth date.
  static const birth = '✱';

  /// What the body burns at rest.
  static const resting = '☾';

  /// The ideal weight.
  static const ideal = '◎';

  /// Steps.
  static const steps = '⇶';

  /// Measured, not estimated.
  static const measured = '◉';

  /// How many.
  static const times = '×';

  /// Deletes.
  static const delete = '⌫';

  /// Closes the demo.
  static const close = '✕';

  /// Gets the meals of the other devices.
  static const sync = '⟳';

  /// The catering.
  static const delivery = '▣';

  /// Logs the whole day of the catering.
  static const fillAll = '⇊';

  /// Never.
  static const infinite = '∞';

  /// The lock opens.
  static const unlocking = '⇥';

  /// Claude.
  static const claude = '✦';

  /// Claude thinks.
  static const claudeBusy = ['◐', '◓', '◑', '◒'];

  /// The tabs.
  static const tabs = ['✚', '▦', '♙'];

  /// The body.
  static const body = '♙';

  /// The sexes, by what is stored.
  static const sex = {'m': '♂', 'f': '♀'};

  /// The directions of a goal.
  static const direction = {'lose': '↓', 'maintain': '=', 'gain': '↑'};

  /// Spans of time.
  static const span = {'day': '◔', 'week': '◑', 'month': '◕', 'year': '●'};

  /// The sum of a year.
  static const yearTotal = 'Σ';

  /// No value, and from-to.
  static const dash = '–';

  /// The days of a week, from Monday.
  static const weekdays = ['•', '•', '•', '•', '•', '●', '●'];
}

/// The sign for where a number of calories comes from.
String sourceSign(String source) => switch (source.split(':').first.trim()) {
  'food bank' => '▤',
  'staple' => '★',
  'catering' => Sign.delivery,
  'claude' || kPhoneClaudeSource => Sign.claude,
  kPhoneModelSource => '✧',
  'manual' => Sign.food,
  kRoughSource => Sign.busy,
  kUnsureSource => Sign.unsure,
  kSkippedSource => Sign.empty,
  _ => '≈',
};
