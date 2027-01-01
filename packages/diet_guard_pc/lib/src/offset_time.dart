/// A moment with the offset it was first seen at, as Python keeps it: adding
/// time does not change the offset, also over a change to summer time.
library;

import 'package:python_compat/python_compat.dart';

/// [minutes] as a duration, to the microsecond.
Duration minutesOf(double minutes) =>
    Duration(microseconds: (minutes * 60 * 1e6).round());

/// The moment and its offset.
class OffsetTime {
  const new _(this.moment, this.offset);

  /// The moment of [text] with the offset of this PC at that moment; null if
  /// it is no date and time.
  static OffsetTime? local(String text) {
    final at = pythonInstantOf(text)?.toLocal();
    return at == null ? null : ._(at, at.timeZoneOffset);
  }

  /// The moment.
  final DateTime moment;

  /// How far local time is from UTC.
  final Duration offset;

  /// The moment [time] later, at the same offset.
  OffsetTime operator +(Duration time) => ._(moment.add(time), offset);

  /// The ISO text to the second.
  @override
  String toString() {
    final wall = moment.toUtc().add(offset).toIso8601String().substring(0, 19);
    String two(int value) => '$value'.padLeft(2, '0');
    final size = offset.abs();
    return '$wall${offset.isNegative ? '-' : '+'}'
        '${two(size.inHours)}:${two(size.inMinutes % 60)}';
  }
}
