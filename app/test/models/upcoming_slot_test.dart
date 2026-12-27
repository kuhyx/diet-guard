/// When the phone may remind about a meal before it is due.
library;

import 'package:diet_guard_app/models/meal_schedule.dart';
import 'package:diet_guard_app/models/slot_early.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const schedule = kDefaultSchedule; // 08:00, 12:00, 16:00, 20:00
  int? at(int hour, int minute, Set<int> logged) =>
      upcomingSlot(DateTime(2026, 1, 1, hour, minute), logged, schedule);

  test('from 30 min before a slot until it is due', () {
    expect(at(11, 29, {480}), isNull);
    expect(at(11, 30, {480}), 720);
    expect(at(11, 59, {480}), 720);
    expect(at(12, 0, {480}), isNull); // due now, the other reminder has it
  });

  test('the first slot of the day has no slot before it', () {
    expect(at(7, 45, {}), 480);
  });

  test('not while an older slot is still owed: the meal would fill that', () {
    expect(at(11, 45, {}), isNull);
  });

  test('not for a slot which already has its meal', () {
    expect(at(11, 45, {480, 720}), isNull);
  });
}
