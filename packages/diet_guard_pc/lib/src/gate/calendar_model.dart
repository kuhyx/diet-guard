/// The history tab of the lock window without its widgets: the month, the
/// streaks and averages, and the edits of the budget and the meal times. The
/// Python twins are `_gatelock_calendar.py`, `_gatelock_budgetedit.py`,
/// `_gatelock_scheduleedit.py` and `_calendar_view.py`.
library;

import 'package:diet_guard/models/day_status.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/models/period_average.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/services/average_service.dart';
import 'package:diet_guard/services/day_status_service.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/clock_text.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:python_compat/python_compat.dart';

/// How many weeks the month shows.
const int kMonthRows = 6;

/// The last time that a meal may have.
const int kLastMark = kMinutesPerDay - kSlotGridMinutes;

final RegExp _whole = RegExp(r'^[-+]?\d+$');

/// The minute of the day that [text] names (`07:15` or `7`), or null.
int? minuteOf(String text) {
  try {
    return minuteOfText(text);
  } on FormatException {
    return null;
  }
}

int? _wholeOf(String text) {
  final typed = pythonStrip(text);
  return _whole.hasMatch(typed) ? int.tryParse(typed) : null;
}

/// [text] one mark of the grid later, or earlier when [isUp] is false.
String stepTime(String text, {required bool isUp, int lowest = 0}) {
  final minute = minuteOf(text);
  if (minute == null) return text;
  final mark = isUp
      ? minute ~/ kSlotGridMinutes + 1
      : ((minute - 1) / kSlotGridMinutes).floor();
  return slotLabel((mark * kSlotGridMinutes).clamp(lowest, kLastMark));
}

/// All meal times of [schedule] on one line.
String scheduleSummary(MealSchedule schedule) =>
    schedule.slots().map(slotLabel).join('  ');

/// What is wrong with [schedule], or null.
String? scheduleProblem(MealSchedule schedule) {
  final MealSchedule(:firstMinute, :lastMinute, :count) = schedule;
  if (lastMinute < firstMinute + kSlotGridMinutes) {
    return '${Sign.error} ${Sign.clock}${Sign.dash}${Sign.clock} '
        '≥ $kSlotGridMinutes min';
  }
  if (count < kMinMealCount || count > kMaxMealCount) {
    return '${Sign.error} ${Sign.times} '
        '$kMinMealCount${Sign.dash}$kMaxMealCount';
  }
  final capacity = (lastMinute - firstMinute) ~/ kSlotGridMinutes + 1;
  return count > capacity ? '${Sign.error} ${Sign.times} ≤ $capacity' : null;
}

/// One field of the month: no [day] outside of it, no [status] in the future.
typedef MonthCell = ({int? day, DayStatus? status});

/// The cells of a month, Monday first, always [kMonthRows] weeks.
List<MonthCell> monthCells(
  int year,
  int month,
  Map<String, DayStatus>? statuses,
  DateTime today,
) {
  final before = DateTime(year, month).weekday - 1;
  final length = DateTime(year, month + 1, 0).day;
  final now = localDateKey(today);
  MonthCell cell(int day) {
    if (day < 1 || day > length) return (day: null, status: null);
    final key = localDateKey(DateTime(year, month, day));
    final isOpen = statuses == null || key.compareTo(now) > 0;
    return (day: day, status: isOpen ? null : statuses[key] ?? .notLogged);
  }

  return [
    for (var i = 0; i < kMonthRows * DateTime.daysPerWeek; i++)
      cell(i - before + 1),
  ];
}

String _averagePart(PeriodAverage period) {
  final (kcal, band) = (period.avgKcal, period.band);
  if (kcal == null || band == null) return Sign.dash;
  final sign = switch (band) {
    .under => '✓',
    .slightlyOver => '△',
    .veryOver => '▲',
  };
  return '${pythonFixed(kcal, 0)} kcal $sign';
}

/// A message under an edit.
typedef EditStatus = ({String text, bool isError});

const EditStatus _quiet = (text: '', isError: false);
const EditStatus _saved = (text: Sign.ok, isError: false);

EditStatus _bad(String text) => (text: text, isError: true);

/// The history tab, shared by all monitors.
class CalendarModel {
  /// The month of [today]; [budgetChanged] runs after a new budget is saved.
  new(this.today, {this.changed = _nothing, this.budgetChanged = _nothing})
    : _year = today.home.now().year,
      _month = today.home.now().month {
    refresh();
  }

  static void _nothing() {}

  /// The day and its files.
  final Today today;

  /// Runs when something to show changed.
  void Function() changed;

  /// Runs after a new budget is saved.
  void Function() budgetChanged;

  int _year;
  int _month;

  /// The cells of the month that is shown.
  List<MonthCell> cells = const [];

  /// The streaks.
  String streaks = '';

  /// The days of this year.
  String yearToDate = '';

  /// The averages.
  String averages = '';

  /// The budget as typed.
  String budget = '';

  /// The first meal as typed.
  String first = '';

  /// The last meal as typed.
  String last = '';

  /// The number of meals as typed.
  String count = '';

  /// All meal times.
  String times = '';

  /// Whether the budget can be typed.
  bool isEditingBudget = false;

  /// Whether the meal times can be typed.
  bool isEditingSchedule = false;

  /// The message under the budget.
  EditStatus budgetStatus = _quiet;

  /// The message under the meal times.
  EditStatus scheduleStatus = _quiet;

  /// The month that is shown.
  String get monthLabel => '${'$_month'.padLeft(2, '0')} · $_year';

  /// Shows the month [by] months later.
  void turn(int by) {
    final month = DateTime(_year, _month + by);
    _year = month.year;
    _month = month.month;
    refresh();
  }

  /// Reads everything again; what is being typed stays.
  void refresh() {
    try {
      _read();
    } on Object catch (error) {
      today.home.warn('the history tab failed: $error');
      _showNoBudget();
    }
    changed();
  }

  void _read() {
    final now = today.home.now();
    final kcal = _budget();
    if (kcal == null) {
      _showNoBudget();
    } else {
      final schedule = today.budget.schedule(fallback: kcal);
      final log = {
        for (final MapEntry(:key, :value) in today.log.load().entries)
          key: value.map(toFoodEntry).toList(),
      };
      final statuses = statusMap(log, schedule: schedule);
      cells = monthCells(_year, _month, statuses, now);
      streaks =
          '${Sign.food} ${loggingStreak(statuses, today: now)}   '
          '${Sign.ok} ${adherenceStreak(statuses, today: now)}';
      final year = yearToDateTally(statuses, today: now);
      yearToDate =
          '${Sign.yearTotal} ${Sign.food} '
          '${year.loggedDays}/${year.elapsedDays}   '
          '${Sign.ok} ${year.adherentDays}';
      final week = weeklyAverage(log, schedule: schedule, today: now);
      final month = monthlyAverage(log, schedule: schedule, today: now);
      averages =
          '${Sign.average} ${Sign.span['week']} ${_averagePart(week)}   '
          '${Sign.average} ${Sign.span['month']} ${_averagePart(month)}';
    }
    if (!isEditingBudget) budget = kcal == null ? '' : '$kcal';
    if (!isEditingSchedule) _showSchedule();
  }

  void _showNoBudget() {
    cells = monthCells(_year, _month, null, today.home.now());
    streaks = '${Sign.warn} ${Sign.budget}';
    yearToDate = '';
    averages = '';
  }

  int? _budget() {
    try {
      return today.budget.daily();
    } on BudgetError catch (error) {
      return error.isMissing ? kDefaultTargetKcal : null;
    }
  }

  void _showSchedule() {
    final schedule = today.schedule.current();
    first = slotLabel(schedule.firstMinute);
    last = slotLabel(schedule.lastMinute);
    count = '${schedule.count}';
    times = scheduleSummary(schedule);
  }

  /// The button behind the budget: edit, then save.
  void editOrSaveBudget() {
    if (isEditingBudget) {
      budgetStatus = _tried(_saveBudget);
      isEditingBudget = budgetStatus.isError;
      if (!isEditingBudget) {
        refresh();
        budgetChanged();
        return;
      }
    } else {
      isEditingBudget = true;
      budgetStatus = _quiet;
    }
    changed();
  }

  EditStatus _tried(EditStatus Function() save) {
    try {
      return save();
    } on Object catch (error) {
      today.home.warn('the history tab could not save: $error');
      return _bad(Sign.warn);
    }
  }

  EditStatus _saveBudget() {
    final kcal = _wholeOf(budget);
    if (kcal == null) return _bad('${Sign.error} kcal');
    if (kcal <= 0) return _bad('${Sign.error} kcal > 0');
    double? weight;
    try {
      weight = today.budget.weight();
    } on BudgetError {
      weight = null;
    }
    today.budget.write(kcal, weightKg: weight);
    return _saved;
  }

  /// The button behind the meal times: edit, then save.
  void editOrSaveSchedule() {
    if (isEditingSchedule) {
      scheduleStatus = _tried(_saveSchedule);
      isEditingSchedule = scheduleStatus.isError;
      if (!isEditingSchedule) {
        refresh();
        return;
      }
    } else {
      isEditingSchedule = true;
      scheduleStatus = _quiet;
    }
    changed();
  }

  EditStatus _saveSchedule() {
    final (from, to) = (minuteOf(first), minuteOf(last));
    if (from == null || to == null) return _bad('${Sign.error} ${Sign.clock}');
    final meals = _wholeOf(count);
    if (meals == null) return _bad('${Sign.error} ${Sign.times}');
    final schedule = MealSchedule(
      firstMinute: from,
      lastMinute: to,
      count: meals,
    );
    final problem = scheduleProblem(schedule);
    if (problem != null) return _bad(problem);
    today.schedule.record(schedule);
    return _saved;
  }
}
