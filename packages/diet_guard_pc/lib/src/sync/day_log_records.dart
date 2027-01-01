/// The food log as records.
library;

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crypto/crypto.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';
import 'package:python_compat/python_compat.dart';

String _textOf(Entry entry, String key) =>
    entry.containsKey(key) ? pythonStrOf(entry[key]) : '';

/// Entries from before ids existed get one from their time and name.
String _oldId(Entry entry) {
  final key = '${pythonStrOf(entry['time'])}|${pythonStrOf(entry['desc'])}';
  return 'legacy-${'${sha256.convert(utf8.encode(key))}'.substring(0, 32)}';
}

Record _recordOf(Entry entry, String node) {
  final id = switch (entry['id']) {
    final String id when id.isNotEmpty => id,
    _ => _oldId(entry),
  };
  final clock = clockAt(node, _textOf(entry, 'time'));
  final deleted = pythonTruthOf(entry['deleted']);
  return Record(
    id: id,
    fields: {
      kBodyField: (
        {...entry}
          ..remove('id')
          ..remove('deleted'),
        clock,
      ),
    },
    deleted: deleted,
    deletedHlc: deleted ? clock : null,
  );
}

Entry _entryOf(Record record) => {
  if (record.fields[kBodyField]?.$1 case final Entry body) ...body,
  'id': record.id,
  if (record.deleted) 'deleted': true,
};

/// [days] as records of the device [node].
Log dayLogToRecords(DayLog days, String node) => {
  for (final day in days.values)
    for (final entry in day)
      if (_recordOf(entry, node) case final record) record.id: record,
};

/// The days in [log], each in the order of time.
DayLog recordsToDayLog(Log log) {
  final days = <String, List<Entry>>{};
  for (final record in log.values) {
    final entry = _entryOf(record);
    final time = _textOf(entry, 'time');
    (days[time.length > 10 ? time.substring(0, 10) : time] ??= []).add(entry);
  }
  return {
    for (final MapEntry(:key, :value) in days.entries) key: _byTime(value),
  };
}

// Python's sort keeps the order of equal times; Dart's does not promise it.
List<Entry> _byTime(List<Entry> entries) {
  final order = [for (var i = 0; i < entries.length; i++) i]
    ..sort((a, b) {
      final byTime = compareByCodePoint(
        _textOf(entries[a], 'time'),
        _textOf(entries[b], 'time'),
      );
      return byTime != 0 ? byTime : a.compareTo(b);
    });
  return [for (final i in order) entries[i]];
}

/// The log that another device sent as [text]. Old ones sent plain days.
Log parseDayLog(String text, String node) {
  final raw = asObject(pythonJsonDecode(text));
  final isRecords = raw.values.every(
    (value) =>
        value is Map<String, Object?> &&
        value.containsKey('fields') &&
        value.containsKey('id'),
  );
  if (isRecords) return recordsOf(raw);
  return dayLogToRecords({
    for (final MapEntry(:key, :value) in raw.entries)
      key: value is List<Object?>
          ? [for (final entry in value) asObject(entry)]
          : throw FormatException('day $key is not a list'),
  }, node);
}
