/// An async open that is done once and shared.
library;

/// A memoised async open: concurrent callers share one attempt, a failed
/// attempt is not kept, and [forget] makes the next call open afresh.
class Once<T> {
  /// Creates it around the opener.
  Once(this._open);

  final Future<T> Function() _open;
  Future<T>? _pending;

  /// Opens, or joins the attempt under way.
  Future<T> call() async {
    final pending = _pending ??= _open();
    try {
      return await pending;
    } on Object {
      if (identical(_pending, pending)) _pending = null;
      rethrow;
    }
  }

  /// Drops what was opened.
  void forget() => _pending = null;
}
