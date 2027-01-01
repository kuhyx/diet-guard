/// The JSON files that the Python twin reads and writes too.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// The JSON object in [file]; null if it is not there, not readable or not an
/// object.
Map<String, Object?>? readJsonObject(File file) {
  try {
    final raw = pythonJsonDecodeBytes(file.readAsBytesSync());
    return raw is Map<String, Object?> ? raw : null;
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// Writes [value] as `json.dump` does, in one step: a reader sees the old file
/// or the new one, never a half.
void writeJsonFile(File file, Object? value, {int? indent}) {
  file.parent.createSync(recursive: true);
  final next = File('${file.path}.$pid.tmp');
  try {
    next
      ..writeAsStringSync(pythonJsonEncode(value, indent: indent), flush: true)
      ..renameSync(file.path);
  } finally {
    if (next.existsSync()) next.deleteSync();
  }
}
