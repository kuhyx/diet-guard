/// The fixtures that the Python and the Dart tests share.
library;

import 'dart:io';

/// The repo root, found by walking up from wherever the tests run.
Directory get repoRoot {
  var dir = Directory.current.absolute;
  while (!Directory('${dir.path}/tests/fixtures').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('no tests/fixtures above ${Directory.current.path}');
    }
    dir = parent;
  }
  return dir;
}
