/// The body file as records.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';

const String _profile = 'profile';
const String _activity = 'activity';
const String _sessions = 'sessions';

/// The sections with one cell a day: the start of the record id, the field
/// and the keys of a cell.
const List<({String section, String prefix, String field, List<String> keys})>
_dated = [
  (section: 'weights', prefix: 'w:', field: 'kg', keys: ['kg', 'src']),
  (section: 'bodyfat', prefix: 'bf:', field: 'pct', keys: ['pct']),
  (section: 'steps', prefix: 'st:', field: 'n', keys: ['n']),
];

Map<String, Object?> _pick(Map<String, Object?> cell, List<String> keys) => {
  for (final key in keys)
    key: cell.containsKey(key) ? cell[key] : (key == 'src' ? '' : null),
};

/// The body file [doc] of the device [node].
Log bodyToRecords(BodyDoc doc, String node) {
  final profile = {
    for (final MapEntry(:key, :value) in doc[_profile]!.entries)
      if (value is Map<String, Object?>)
        key: (value['v'], clockAt(node, value['t'])),
  };
  final activity = doc[_activity]!;
  return {
    if (profile.isNotEmpty) _profile: Record(id: _profile, fields: profile),
    for (final (:section, :prefix, :field, :keys) in _dated)
      for (final MapEntry(key: day, value: cell) in doc[section]!.entries)
        if (cell is Map<String, Object?>)
          '$prefix$day': wholeRecord(
            '$prefix$day',
            field,
            _pick(cell, keys),
            clockAt(node, cell['t']),
          ),
    if (activity[_sessions] case final List<Object?> sessions)
      _activity: wholeRecord(
        _activity,
        _sessions,
        sessions,
        clockAt(node, activity['t']),
      ),
  };
}

/// The body file in [log].
BodyDoc recordsToBody(Log log) => {
  _profile: {
    if (log[_profile] case final profile?)
      for (final MapEntry(:key, value: (value, clock))
          in profile.fields.entries)
        key: {'v': value, 't': stampOf(clock)},
  },
  _activity: switch (log[_activity]?.fields[_sessions]) {
    (final List<Object?> sessions, final clock) => {
      _sessions: sessions,
      't': stampOf(clock),
    },
    _ => {},
  },
  for (final (:section, :prefix, :field, :keys) in _dated)
    section: {
      for (final MapEntry(key: id, value: record) in log.entries)
        if (id.startsWith(prefix))
          if (record.fields[field] case (
            final Map<String, Object?> cell,
            final clock,
          ))
            id.substring(prefix.length): {
              ..._pick(cell, keys),
              't': stampOf(clock),
            },
    },
};
