/// The catering login as a record.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';

const String _id = 'kuchnia';
const String _name = 'username';
const String _password = 'password';

/// A catering login and when it was typed.
typedef CateringLogin = ({String username, String password, String edited});

/// [login] of the device [node]; empty without a whole login.
Log loginToRecords(CateringLogin? login, String node) {
  if (login == null || login.username.isEmpty || login.password.isEmpty) {
    return {};
  }
  final clock = clockAt(node, login.edited);
  return {
    _id: Record(
      id: _id,
      fields: {
        _name: (login.username, clock),
        _password: (login.password, clock),
      },
    ),
  };
}

/// The login in [log], or null when there is no whole one.
CateringLogin? recordsToLogin(Log log) {
  final fields = log[_id]?.fields ?? const {};
  return switch ((fields[_name]?.$1, fields[_password])) {
    (final String name, (final String password, final clock))
        when name.isNotEmpty && password.isNotEmpty =>
      (username: name, password: password, edited: stampOf(clock)),
    _ => null,
  };
}
