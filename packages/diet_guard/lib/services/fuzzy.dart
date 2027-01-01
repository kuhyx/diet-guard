/// Typo-tolerant matching of a typed text against food names.
///
/// The PC twin is `_fuzzy.py`; both give the same score for the same texts.
library;

/// The likeness of two texts, 0 to 1: `SequenceMatcher(None, a, b).ratio()` of
/// Python's difflib, so that the PC and the phone rank foods the same way.
double sequenceRatio(String a, String b) {
  final left = a.runes.toList();
  final right = b.runes.toList();
  if (left.isEmpty && right.isEmpty) return 1;
  final places = <int, List<int>>{};
  for (final (index, rune) in right.indexed) {
    (places[rune] ??= []).add(index);
  }
  if (right.length >= 200) {
    final most = right.length ~/ 100 + 1;
    places.removeWhere((_, found) => found.length > most);
  }
  var matches = 0;
  final open = [(0, left.length, 0, right.length)];
  while (open.isNotEmpty) {
    final (fromA, toA, fromB, toB) = open.removeLast();
    final (startA, startB, size) = _longestMatch(left, right, places, (
      fromA,
      toA,
      fromB,
      toB,
    ));
    if (size == 0) continue;
    matches += size;
    open
      ..add((fromA, startA, fromB, startB))
      ..add((startA + size, toA, startB + size, toB));
  }
  return 2.0 * matches / (left.length + right.length);
}

/// The first longest run that both sides have inside [window].
(int, int, int) _longestMatch(
  List<int> left,
  List<int> right,
  Map<int, List<int>> places,
  (int, int, int, int) window,
) {
  final (fromA, toA, fromB, toB) = window;
  var bestA = fromA;
  var bestB = fromB;
  var size = 0;
  var lengths = <int, int>{};
  for (var i = fromA; i < toA; i++) {
    final next = <int, int>{};
    for (final j in places[left[i]] ?? const <int>[]) {
      if (j < fromB) continue;
      if (j >= toB) break;
      final length = next[j] = (lengths[j - 1] ?? 0) + 1;
      if (length > size) {
        bestA = i - length + 1;
        bestB = j - length + 1;
        size = length;
      }
    }
    lengths = next;
  }
  while (bestA > fromA &&
      bestB > fromB &&
      left[bestA - 1] == right[bestB - 1]) {
    bestA--;
    bestB--;
    size++;
  }
  while (bestA + size < toA &&
      bestB + size < toB &&
      left[bestA + size] == right[bestB + size]) {
    size++;
  }
  return (bestA, bestB, size);
}

/// Returns the non-empty whitespace-separated words in [text].
List<String> _words(String text) =>
    text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// Scores [query] against [name] word-by-word (length-penalty free).
///
/// Mirrors `_fuzzy.token_score`.
double tokenScore(String query, String name) {
  final queryWords = _words(query);
  final nameWords = _words(name);
  if (queryWords.isEmpty || nameWords.isEmpty) {
    return sequenceRatio(query, name);
  }
  var total = 0.0;
  for (final word in queryWords) {
    var best = 0.0;
    for (final target in nameWords) {
      final score = sequenceRatio(word, target);
      if (score > best) best = score;
    }
    total += best;
  }
  return total / queryWords.length;
}

/// Scores how well [name] matches [query] (higher is better).
///
/// A substring hit scores at or above 1.0 (boosted by how much of [name]
/// the query covers); otherwise falls back to the token-aware fuzzy score.
/// Mirrors `_fuzzy.match_score`.
double matchScore(String query, String name) {
  if (query.isNotEmpty && name.contains(query)) {
    return 1.0 + query.runes.length / name.runes.length;
  }
  return tokenScore(query, name);
}
