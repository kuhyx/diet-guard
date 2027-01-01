/// `init`, `ate`, `status`, `undo` and `averages`.
library;

import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/models/meal_schedule.dart';
import 'package:diet_guard/models/period_average.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/models/slot_early.dart';
import 'package:diet_guard/services/average_service.dart';
import 'package:diet_guard/services/body_calc.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:diet_guard_pc/src/staples.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:python_compat/python_compat.dart';

const int _descWidth = 24;
const double _itemGrams = 100;
const int _leastBudget = 1200;

String _g(double value) => pythonGeneral(value);

String _textOf(Entry entry, String key, String none) =>
    entry.containsKey(key) ? pythonStrOf(entry[key]) : none;

/// The commands around the food log; each returns its exit code.
class LogCommands {
  /// Creates the commands. [publish] syncs and returns why it could not;
  /// [warm] fetches the catering of today for the food bank.
  new(
    this.home, {
    required this.emit,
    required this.publish,
    required this.warm,
    required this.gate,
    required this.lookup,
    required this.ask,
  });

  /// Where the files are and what time it is.
  final DietHome home;

  /// Prints one line.
  final void Function(String) emit;

  /// Prints a question and returns the answer.
  final String Function(String question) ask;

  /// Sends the change to the other devices; null when it went out.
  final Future<String?> Function() publish;

  /// Puts the delivery of today into the food bank.
  final Future<void> Function() warm;

  /// Knows which meals are due.
  final GateCheck gate;

  /// Finds what a meal is worth.
  final NutritionLookup lookup;

  late final Today _today = Today(home);

  void _summary() {
    final total = _today.totalKcal();
    final int budget;
    try {
      budget = _today.budget.daily();
    } on BudgetError catch (error) {
      final why = error.isMissing
          ? 'budget not set - run: python -m diet_guard init'
          : 'budget file corrupt - re-run init';
      emit('today: ${_g(total)} kcal  ($why)');
      return;
    }
    final left = pythonRound(budget - total, 1);
    emit(
      'today: ${_g(total)} kcal  -  ${_g(left)} kcal left of '
      '${_g(budget.toDouble())}',
    );
  }

  /// Shows the meals, the slots, the budget and the macros of today.
  Future<int> status() async {
    final entries = _today.entries();
    for (final entry in entries) {
      final stamp = _textOf(entry, 'time', '');
      final time = stamp.length > 11
          ? stamp.substring(11, stamp.length < 16 ? stamp.length : 16)
          : '';
      final name = String.fromCharCodes(
        _textOf(entry, 'desc', '?').runes.take(_descWidth),
      );
      final pad = ' ' * (_descWidth - name.runes.length);
      final kcal = pythonFixed(entryKcal(entry), 0).padLeft(6);
      emit(
        '  ${time.padLeft(5)}  $name$pad  $kcal kcal  '
        '(${_textOf(entry, 'source', '')})',
      );
    }
    if (entries.isNotEmpty) emit('-' * 48);
    await _slotLine();
    _summary();
    _macroLine();
    return 0;
  }

  Future<void> _slotLine() async {
    final schedule = _today.schedule.current();
    final logged = _today.loggedSlots(schedule);
    final due = await gate.dueSlots();
    String mark(int slot) {
      if (logged.contains(slot)) return 'logged';
      return due.contains(slot) ? 'DUE' : 'upcoming';
    }

    final marks = daySlots(schedule)
        .map((slot) => '${slotLabel(slot)} ${mark(slot)}');
    emit('slots: ${marks.join('  ')}');
  }

  void _macroLine() {
    final (:proteinG, :carbsG, :fatG) = _today.totalMacros();
    final line = 'macros: P${_g(proteinG)} C${_g(carbsG)} F${_g(fatG)} g';
    final target = _today.budget.proteinTarget();
    if (target == null) return emit(line);
    final left = pythonRound(target - proteinG, 1);
    emit(
      '$line  -  protein ${_g(proteinG)}/${_g(target)} g (${_g(left)} left)',
    );
  }

  /// Takes the newest meal of today out.
  Future<int> undo() async {
    final gone = _today.log.undoLastToday();
    if (gone == null) {
      emit('nothing to undo today.');
      return 0;
    }
    emit(
      'removed: ${_textOf(gone, 'desc', '?')}  (${_g(entryKcal(gone))} kcal)',
    );
    _summary();
    return 0;
  }

  /// Compares the eaten kcal of each week and month with the budget.
  Future<int> averages() async {
    final int budget;
    try {
      budget = _today.budget.daily();
    } on BudgetError catch (error) {
      emit(
        error.isMissing
            ? 'budget not set - run: python -m diet_guard init'
            : 'budget file corrupt - re-run init',
      );
      return 1;
    }
    emit('averages exclude today, which is still being logged.');
    final schedule = _today.budget.schedule(fallback: budget);
    final now = home.now();
    final log = {
      for (final MapEntry(:key, :value) in _today.log.load().entries)
        key: value.map(toFoodEntry).toList(),
    };
    for (final (label, back) in const [('this', 0), ('last', 1)]) {
      _period(
        '$label week',
        weeklyAverage(log, schedule: schedule, weeksAgo: back, today: now),
      );
    }
    for (final (label, back) in const [('this', 0), ('last', 1)]) {
      _period(
        '$label month',
        monthlyAverage(log, schedule: schedule, monthsAgo: back, today: now),
      );
    }
    return 0;
  }

  void _period(String label, PeriodAverage period) {
    final head = '${label.padRight(11)} ${period.start}..${period.end}';
    final PeriodAverage(:avgKcal, :avgBudget, :band) = period;
    if (avgKcal == null || avgBudget == null) {
      return emit('$head  no logged days yet');
    }
    emit(
      '$head  ${pythonFixed(avgKcal, 0)} kcal/day  -  ${bandLabel(band)} '
      '(budget ${pythonFixed(avgBudget, 0)})  '
      '[${period.loggedDays}/${period.elapsedDays} days logged]',
    );
  }

  /// Asks for the body and sets the first budget from it.
  Future<int> init() async {
    final Biometrics body;
    final double activity;
    final double deficit;
    final String sex;
    try {
      final weight = _askNumber('weight in kg:');
      final height = _askNumber('height in cm:');
      final age = _askNumber('age in years:');
      sex = ask('sex (m/f):').toLowerCase();
      activity = _askNumber(
        'activity factor (1.2 sedentary / 1.375 light / 1.55 moderate / '
        '1.725 active):',
      );
      deficit = _askNumber('daily deficit in kcal (e.g. 200):');
      body = Biometrics(
        weightKg: weight,
        heightCm: height,
        ageYears: age,
        isMale: const {'m', 'male'}.contains(sex),
      );
    } on FormatException {
      emit('that was not a number; nothing was set.');
      return 2;
    }
    if (!body.isMale && !const {'f', 'female'}.contains(sex)) {
      emit('sex must be "m" or "f"; nothing was set.');
      return 2;
    }
    final burned = mifflinStJeorBmr(body) * activity;
    final target = pythonRound(burned - deficit, 0).toInt();
    final budget = target < _leastBudget ? _leastBudget : target;
    final now = home.now();
    final birth = Day(
      now.year - body.ageYears.toInt(),
      now.month,
      now.day < 28 ? now.day : 28,
    );
    _today.budget.write(budget, weightKg: body.weightKg);
    BodyStore(home)
      ..setProfile({
        'birth': '$birth',
        'height_cm': body.heightCm,
        'sex': body.isMale ? 'm' : 'f',
      })
      ..setWeight(localDateKey(now), body.weightKg, src: 'init');
    emit(
      'budget computed from your biometrics: '
      '${_g(budget.toDouble())} kcal/day.',
    );
    emit("edit it any time from the gate's calendar tab or the phone app.");
    return 0;
  }

  double _askNumber(String question) {
    final value = pythonFloatOf(ask(question));
    if (value == null || !value.isFinite) {
      throw const FormatException('not a number');
    }
    return value;
  }

  /// Logs a meal; [values] are its arguments.
  Future<int> ate(Map<String, Object> values) async {
    final date = values['--date'] as String?;
    final hour = values['--hour'] as String?;
    if ((date == null) != (hour == null)) {
      emit('--date and --hour must be given together.');
      return 1;
    }
    final description = values['description']! as String;
    final now = home.now();
    final schedule = _today.schedule.current();
    final int slot;
    DateTime? when;
    try {
      if (date == null || hour == null) {
        slot = slotForMeal(now, _today.loggedSlots(schedule), schedule);
      } else {
        slot = minuteOfText(hour);
        when = futureMeal(date, slot, schedule, now);
      }
    } on FormatException catch (error) {
      emit(error.message);
      return 1;
    }
    final kcal = values['--kcal'] as double?;
    final food = await lookup.resolve(
      description,
      grams: _eaten(description, values),
      macros: kcal == null
          ? null
          : (
              kcal: kcal,
              proteinG: values['--protein'] as double? ?? 0,
              carbsG: values['--carbs'] as double? ?? 0,
              fatG: values['--fat'] as double? ?? 0,
              perGrams: values['--per'] as double?,
            ),
    );
    if (food == null) {
      emit(
        'no food bank, staple, or Open Food Facts match for "$description". '
        're-run with --kcal <number> to log it manually.',
      );
      return 1;
    }
    _today.log.logMeal(description, food, slot: slot, when: when);
    FoodBank(home).remember(description, food);
    emit(
      'logged: $description  ${_g(food.kcal)} kcal  '
      '(P${_g(food.proteinG)} C${_g(food.carbsG)} F${_g(food.fatG)})  '
      '[${food.source}, '
      '${food.grams == 0 ? 'portion n/a' : '${_g(food.grams)} g'}]'
      '${when == null ? '' : ' for $date ${slotLabel(slot)}'}',
    );
    final sending = Future.wait([_publish(), _warm()]);
    _summary();
    await sending;
    return 0;
  }

  double? _eaten(String description, Map<String, Object> values) {
    final count = values['--count'] as double?;
    if (count == null) return values['--grams'] as double?;
    final unit = stapleFor(description)?.unitGrams;
    if (unit == null) {
      emit('(assumed ${_g(_itemGrams)} g per item; pass --grams to be exact)');
    }
    return count * (unit ?? _itemGrams);
  }

  Future<void> _publish() async {
    final reason = await publish();
    if (reason != null) {
      emit('logged locally, not yet published ($reason).');
    }
  }

  // The meal is on the disk by now: a broken catering import must not turn
  // that into an error.
  Future<void> _warm() async {
    try {
      await warm();
    } on Object catch (error) {
      home.warn('catering import failed: $error');
    }
  }
}

/// Reads `7`, `07:15` or `20` as a minute of the day.
int minuteOfText(String text) {
  final match = RegExp(r'^([0-9]{1,2})(?::([0-9]{2}))?$')
      .firstMatch(pythonStrip(text));
  if (match == null) {
    throw FormatException(
      'invalid time ${pythonReprOf(text)}, expected HH:MM (e.g. 07:15) or HH',
    );
  }
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  if (hour >= 24 || minute >= 60) {
    throw FormatException(
      'invalid time ${pythonReprOf(text)}: hour must be 0-23 and minutes 0-59',
    );
  }
  return hour * 60 + minute;
}

/// The moment of the meal at [slot] on [date], a day after [now].
DateTime futureMeal(
  String date,
  int slot,
  MealSchedule schedule,
  DateTime now,
) {
  final day = Day.tryParse(date);
  if (day == null) {
    throw FormatException(
      'invalid date ${pythonReprOf(date)}, expected YYYY-MM-DD',
    );
  }
  final slots = daySlots(schedule);
  if (!slots.contains(slot)) {
    throw FormatException(
      '${slotLabel(slot)} is not a meal slot; choose one of '
      '${slots.map(slotLabel).join(', ')}',
    );
  }
  if (day.compareTo(Day.of(now)) <= 0) {
    throw FormatException('$date is not a future date');
  }
  final start = day.start;
  return DateTime(start.year, start.month, start.day, slot ~/ 60, slot % 60);
}
