/// One piece of work at a time.
library;

import 'dart:async';

/// Everything that reads, merges and writes the food log goes through one:
/// two at once would lose a meal.
class Turns {
  Future<void> _last = Future.value();

  /// Runs [work] after all that came before.
  Future<T> run<T>(Future<T> Function() work) {
    final mine = _last.then((_) => work());
    _last = mine.then((_) {}, onError: (_, _) {});
    return mine;
  }
}
