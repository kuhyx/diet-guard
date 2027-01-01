/// Sums and roundings that must give the digits of the Python twin.
library;

import 'package:python_compat/python_compat.dart';

/// `round(value, places)`: half to even, over the exact binary value.
double pythonRound(double value, int places) =>
    value.isFinite ? double.parse(pythonFixed(value, places)) : value;

/// `sum(values)`: since 3.12 Python carries the lost low bits along.
double pythonSum(Iterable<double> values) {
  var total = 0.0;
  var lost = 0.0;
  for (final value in values) {
    final next = total + value;
    lost += total.abs() >= value.abs()
        ? (total - next) + value
        : (value - next) + total;
    total = next;
  }
  return lost != 0 && lost.isFinite ? total + lost : total;
}

/// The number in [value], or 0.0: a bool and a text are none.
double asFloat(Object? value) => switch (value) {
  final num number => number.toDouble(),
  final BigInt number => number.toDouble(),
  _ => 0.0,
};

/// `moment.isoformat()` of a local time: with its offset, and with the
/// microseconds if there are any.
String isoLocalMicros(DateTime moment, String Function(DateTime) seconds) {
  final text = seconds(moment);
  final micros = moment.millisecond * 1000 + moment.microsecond;
  if (micros == 0) return text;
  final part = micros.toString().padLeft(6, '0');
  return '${text.substring(0, 19)}.$part${text.substring(19)}';
}
