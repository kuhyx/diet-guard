/// Whether the gate must lock now, and what it then says.
library;

import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:freedays/freedays.dart';
import 'package:holds/holds.dart';
import 'package:sickdays/sickdays.dart';

/// The name of this gate in the holds.
const String kHoldGate = 'diet';

/// Says whether a day takes the gate off: a free day, or a sick day that does
/// not keep this gate.
typedef DayOff = Future<bool> Function(DateTime day);

/// Decides whether meals are due.
class GateCheck {
  /// Creates it; tests pass their own [holdCovers] and [isDayOff].
  new(this.home, {bool Function(DateTime at)? holdCovers, DayOff? isDayOff})
    : _holdCovers = holdCovers ?? _sharedHold,
      _isDayOff = isDayOff ?? _sharedDayOff;

  /// Where the files are.
  final DietHome home;

  final bool Function(DateTime at) _holdCovers;
  final DayOff _isDayOff;

  static bool _sharedHold(DateTime at) => Holds().covers(kHoldGate, now: at);

  static Future<bool> _sharedDayOff(DateTime at) async {
    final day = Day(at.year, at.month, at.day);
    return await FreeDays().isFreeDay(day) ||
        await SickDays().standsDown(Locker.diet, day);
  }

  /// Whether a hold covers [at]. A hold that cannot be read does not count.
  bool holdCovers(DateTime at) {
    try {
      return _holdCovers(at);
    } on Object catch (error) {
      home.warn('holds unavailable; the gate is not on hold: $error');
      return false;
    }
  }

  /// The slots of today that passed with no meal and are not excused.
  Future<List<int>> dueSlots([DateTime? at]) async {
    final now = at ?? home.now();
    if (holdCovers(now) || await _isDayOff(now)) return const [];
    final today = Today(home);
    final schedule = today.schedule.current();
    return [
      for (final slot in missingSlots(
        now,
        today.loggedSlots(schedule),
        schedule,
      ))
        if (!holdCovers(
          DateTime(now.year, now.month, now.day, slot ~/ 60, slot % 60),
        ))
          slot,
    ];
  }

  /// The line over the log form.
  static String message(List<int> due) {
    if (due.isEmpty) return "All meals are logged. You're up to date.";
    final labels = due.map(slotLabel).join(', ');
    return due.length == 1
        ? 'Log your $labels meal to unlock.'
        : 'Log your meals for $labels to unlock.';
  }
}
