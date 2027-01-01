/// `body`, `bodyfat`, `weight`, `profile` and `plan-week`.
library;

import 'package:diet_guard/models/body_entries.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/goal_wire.dart';
import 'package:diet_guard/services/week_plan.dart';
import 'package:diet_guard_pc/src/body_report.dart';
import 'package:diet_guard_pc/src/body_report_outlook.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/cli/command_line.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/phone_weight.dart';
import 'package:python_compat/python_compat.dart';

const int _listed = 14;

/// The body commands; each returns its exit code.
class BodyCommands {
  /// Creates the commands. [publish] syncs and returns why it could not.
  const new(this.home, {required this.emit, required this.publish});

  /// Where the files are and what time it is.
  final DietHome home;

  /// Prints one line.
  final void Function(String) emit;

  /// Sends the change to the other devices; null when it went out.
  final Future<String?> Function() publish;

  Future<void> _publish() async {
    final failure = await publish();
    if (failure != null) {
      emit('saved locally, not yet published ($failure).');
    }
  }

  DateTime get _today => Day.of(home.now()).start;

  Goal _goal(Map<String, Object> values) {
    final auto = switch (values) {
      {'--no-auto': _} => false,
      {'--auto': _} => true,
      _ => null,
    };
    return goalFromJson(
      goalToJson(
        BodyStore(home).savedGoal().copyWith(
          direction: values['--direction'] as String?,
          amount: values['--amount'] as double?,
          weightUnit: values['--weight-unit'] as String?,
          timeUnit: values['--time-unit'] as String?,
          activity: values['--activity'] as String?,
          auto: auto,
          floor: values['--floor'] as int?,
        ),
      ),
    );
  }

  /// Prints the whole report; may save the goal and the target weight.
  Future<int> body(Map<String, Object> values) async {
    final goal = _goal(values);
    final store = BodyStore(home);
    if (values['--target-kg'] case final double kg) {
      if (kg != 0 && !plausibleKg(kg)) {
        emit('target must be between 20 and 400 kg (0 clears).');
        return 1;
      }
      store.setTargetKg(kg == 0 ? null : kg);
      emit('target saved.');
      await _publish();
    }
    if (values.containsKey('--save')) {
      store.setGoal(goal);
      emit('goal saved.');
    }
    final atKg = values['--at'] as double?;
    final view = BodyView.of(home, today: _today, goal: goal, atKg: atKg);
    final profile = profileLines(view, _today);
    final known = view.profile.complete;
    for (final block in [
      if (!known) profile,
      targetLines(view),
      outlookLines(view),
      accuracyLines(view),
      bmiLines(view),
      idealLines(view),
      bmrLines(view),
      activityLines(view),
      if (known) profile,
      bodyFatLines(view),
    ]) {
      block.forEach(emit);
      emit('');
    }
    return 0;
  }

  /// Logs or lists body fat.
  Future<int> bodyFat(Map<String, Object> values) => _log(
    values,
    value: values['pct'] as double?,
    all: BodyStore(home).bodyFats,
    unit: '%',
    believed: plausibleBodyFat,
    range: 'body fat must be between 3 and 70 %.',
    save: BodyStore(home).setBodyFat,
  );

  /// Logs or lists body weight.
  Future<int> weight(Map<String, Object> values) => _log(
    values,
    value: values['kg'] as double?,
    all: BodyStore(home).weights,
    unit: ' kg',
    believed: plausibleKg,
    range: 'weight must be between 20 and 400 kg.',
    save: (day, kg) {
      final store = BodyStore(home)..setWeight(day, kg);
      if (store.newestWeight() case (final last, final newest)
          when day.compareTo(last) >= 0) {
        updateWeight(home, newest);
      }
    },
  );

  Future<int> _log(
    Map<String, Object> values, {
    required double? value,
    required Map<String, double> Function() all,
    required String unit,
    required bool Function(Object?) believed,
    required String range,
    required void Function(String day, double? value) save,
  }) async {
    final delete = values.containsKey('--delete');
    if (value == null && !delete) {
      final rows = all().entries.toList();
      final from = rows.length > _listed ? rows.length - _listed : 0;
      for (final MapEntry(key: day, :value) in rows.skip(from)) {
        emit('$day  ${pythonFixed(value, 1)}$unit');
      }
      return 0;
    }
    if (value != null && !believed(value)) {
      emit(range);
      return 1;
    }
    final day = values['--date'] as String? ?? localDateKey(home.now());
    save(day, delete ? null : value);
    final said = delete ? 'deleted' : '${pythonGeneral(value!)}$unit';
    emit('$said for $day.');
    await _publish();
    return 0;
  }

  /// Sets the profile, or prints it.
  Future<int> profile(Map<String, Object> values) async {
    final fields = {
      'birth': ?values['--birth'],
      'height_cm': ?values['--height'],
      'sex': ?values['--sex'],
    };
    if (fields.isEmpty) {
      emit(profileLines(BodyView.of(home, today: _today), _today).first);
      return 0;
    }
    BodyStore(home).setProfile(fields);
    emit('profile saved.');
    await _publish();
    return 0;
  }

  /// Prints the plan of this week.
  Future<int> planWeekDays(Map<String, Object> values) async {
    final target = values['--target'] as int? ?? 0;
    final typed = [
      for (final text in values['--day'] as List<Object>? ?? const [])
        dayKcal('$text'),
    ];
    planLines(
      planWeek(
        _today,
        target == 0 ? budgetOrDefault(home) : target,
        kcalByDay(home),
        {for (final (day, kcal) in typed) day: kcal},
      ),
    ).forEach(emit);
    return 0;
  }
}
