/// How records, clocks and times look in the files of the sync.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:python_compat/python_compat.dart';

/// The one field that holds a whole entry.
const String kBodyField = 'body';

/// [stamp] as milliseconds since 1970; 0 when it is no time.
///
/// Python multiplies a float here, so a time with microseconds can come out
/// one millisecond lower. Both sides must make the same clock.
int wallTimeMs(Object? stamp) {
  final moment = pythonInstantOf(stamp);
  return moment == null
      ? 0
      : (moment.microsecondsSinceEpoch / 1e6 * 1000).toInt();
}

/// The clock of an edit that the device [node] made at [stamp].
Hlc clockAt(String node, Object? stamp) =>
    Hlc.newTick(node, wallTimeMsOverride: wallTimeMs(stamp));

/// The local time of [clock], to the second.
String stampOf(Hlc clock) =>
    isoLocalSeconds(DateTime.fromMillisecondsSinceEpoch(clock.wallTimeMs));

/// The records in [text]; a [FormatException] when it holds something else.
Log parseRecords(String text) => recordsOf(pythonJsonDecode(text));

/// The records in the decoded document [raw].
Log recordsOf(Object? raw) => {
  for (final MapEntry(:key, :value) in asObject(raw).entries)
    key: _recordOf(value),
};

/// [raw] when it is a JSON object, else a [FormatException].
Map<String, Object?> asObject(Object? raw) => raw is Map<String, Object?>
    ? raw
    : throw const FormatException('not a JSON object');

Record _recordOf(Object? raw) {
  final record = asObject(raw);
  final fields = asObject(record['fields']).values;
  final isWhole =
      record['id'] is String &&
      record.containsKey('deleted') &&
      record['deleted_hlc'] is String? &&
      fields.every(
        (pair) => pair is List && pair.length == 2 && pair[1] is String,
      );
  if (!isWhole) throw const FormatException('not a record');
  return Record.fromJson({
    ...record,
    'deleted': pythonTruthOf(record['deleted']),
  });
}

/// [log] as the text that goes to the other devices.
String encodeRecords(Log log, {bool sortKeys = false, bool ascii = true}) =>
    pythonJsonEncode(
      {for (final MapEntry(:key, :value) in log.entries) key: value.toJson()},
      indent: 2,
      sortKeys: sortKeys,
      ascii: ascii,
    );

/// A record that holds [value] as one field.
Record wholeRecord(String id, String field, Object? value, Hlc clock) =>
    Record(id: id, fields: {field: (value, clock)});
