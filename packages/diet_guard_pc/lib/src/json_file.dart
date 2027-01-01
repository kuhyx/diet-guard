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

/// The JSON object of objects in [file]: every other value is left out. A file
/// that is there and cannot be read gives a warning with [name].
Map<String, Map<String, Object?>> readJsonRecords(
  File file,
  void Function(String) warn,
  String name,
) {
  if (!file.existsSync()) return {};
  final Object? raw;
  try {
    raw = pythonJsonDecodeBytes(file.readAsBytesSync());
  } on Exception {
    warn('$name ${file.path} is unreadable');
    return {};
  }
  return {
    if (raw is Map<String, Object?>)
      for (final MapEntry(:key, :value) in raw.entries)
        if (value is Map<String, Object?>) key: value,
  };
}

/// Writes [value] as `json.dump` does, in one step: a reader sees the old file
/// or the new one, never a half.
void writeJsonFile(
  File file,
  Object? value, {
  int? indent,
  bool sortKeys = false,
  bool ascii = true,
}) {
  file.parent.createSync(recursive: true);
  final next = File('${file.path}.$pid.tmp');
  try {
    next
      ..writeAsStringSync(
        pythonJsonEncode(
          value,
          indent: indent,
          sortKeys: sortKeys,
          ascii: ascii,
        ),
        flush: true,
      )
      ..renameSync(file.path);
  } finally {
    if (next.existsSync()) next.deleteSync();
  }
}

/// Writes [text] to a file that only its owner can read, in one step.
void writeSecret(File file, String text) {
  file.parent.createSync(recursive: true);
  final next = File('${file.path}.tmp')..writeAsStringSync('');
  Process.runSync('chmod', ['600', next.path]);
  next
    ..writeAsStringSync(text, flush: true)
    ..renameSync(file.path);
}
