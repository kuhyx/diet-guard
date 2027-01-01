/// The likeness of two texts is the one that Python's difflib gives.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:diet_guard/services/fuzzy.dart';
import 'package:test/test.dart';

import 'python_twin.dart';

void main() {
  test('random texts score as in Python', () {
    final random = Random(7);
    String text(int longest) => String.fromCharCodes([
      for (var i = random.nextInt(longest); i > 0; i--)
        'abc żół🥚'.runes.elementAt(random.nextInt(8)),
    ]);
    final pairs = [
      for (var i = 0; i < 1500; i++) [text(14), text(14)],
      for (var i = 0; i < 20; i++) [text(300), text(300)],
    ];
    final home = Directory.systemTemp.createTempSync('fuzzy_twin');
    addTearDown(() => home.deleteSync(recursive: true));
    File('${home.path}/pairs.json').writeAsStringSync(jsonEncode(pairs));
    final theirs = runPython(home.path, '''
from difflib import SequenceMatcher
pairs = json.load(open(os.environ['HOME'] + '/pairs.json'))
print(json.dumps([SequenceMatcher(None, a, b).ratio() for a, b in pairs]))
''', now: 0);
    expect([for (final pair in pairs) sequenceRatio(pair[0], pair[1])], theirs);
  });
}
