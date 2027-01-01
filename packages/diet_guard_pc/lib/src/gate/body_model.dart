/// The body tab of the lock window without its widgets. The Python twins are
/// `_gatelock_body.py`, `_gatelock_body_logs.py` and
/// `_gatelock_body_input.py`; the texts and files are the same.
library;

import 'dart:async';

import 'package:diet_guard/models/body_entries.dart';
import 'package:diet_guard/models/local_time.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/goal_wire.dart';
import 'package:diet_guard/services/week_plan.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/body_view.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/gate/body_glyphs.dart';
import 'package:diet_guard_pc/src/gate/body_graph.dart';
import 'package:diet_guard_pc/src/gate/day_texts.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:diet_guard_pc/src/phone_weight.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:python_compat/python_compat.dart';

/// The size of the graph.
const GraphBox kGraphBox = GraphBox(720, 300);

const double _minHeight = 50;
const double _maxHeight = 260;
const _dayShape = '0000-00-00';
const _dayHint = '${Sign.error} ${Sign.delete} $_dayShape';
const _kgLimits = '20${Sign.dash}400 kg';

/// The fields of the body tab.
enum BodyField {
  /// The birth date.
  birth,

  /// The height in cm.
  height,

  /// A weight to save, in kg.
  weight,

  /// The day of that weight.
  weightDay,

  /// A body fat to save, in percent.
  fat,

  /// The day of that body fat.
  fatDay,

  /// How much to lose or gain.
  amount,

  /// The lowest calories.
  floor,

  /// The weight that the calories are for.
  atKg,

  /// The target weight.
  target,

  /// The average of the week plan.
  planTarget,
}

/// The blocks of lines on the tab.
enum BodyBlock {
  /// Who the body belongs to.
  summary,

  /// What it burns in all.
  table,

  /// Its fat.
  bodyFat,

  /// The BMI.
  bmi,

  /// The ideal weight.
  ideal,

  /// What it burns at rest.
  bmr,

  /// The workouts.
  workouts,

  /// The plan of the week.
  plan,

  /// When the target comes.
  outlook,

  /// How well the formulas fit.
  accuracy,
}

double? _number(String text) {
  final value = pythonFloatOf(pythonStrip(text).replaceAll(',', '.'));
  return value != null && value.isFinite ? value : null;
}

/// The day that [text] names, or null.
String? dayOf(String text) => switch (Day.tryParse(pythonStrip(text))) {
  final day? => '$day',
  null => null,
};

double? _kg(String text) => targetFromRaw(_number(text));

/// The body tab, shared by all monitors.
class BodyModel {
  /// The body in [home]; [publish] sends a change to the other devices.
  new(this.home, {required this.publish, this.changed = _nothing}) {
    final view = BodyView.of(home, today: _now);
    final store = BodyStore(home);
    isProfileFirst = !view.profile.complete;
    sex = view.profile.sex;
    final day = localDateKey(_now);
    _texts.addAll({
      .birth: view.profile.birth ?? '',
      .height: _shortOr(view.profile.heightCm),
      .weightDay: day,
      .fatDay: day,
      .planTarget: '${budgetOrDefault(home)}',
      .atKg: _shortOr(view.weight),
      .target: _shortOr(store.savedTargetKg()),
    });
    goal = store.savedGoal();
    _showGoal();
    refresh();
  }

  static void _nothing() {}
  static String _shortOr(double? value) => value == null ? '' : short(value);

  /// The files.
  final DietHome home;

  /// Sends a change to the other devices; the reason when it failed.
  final Sync publish;

  /// Runs when something to show changed.
  void Function() changed;

  final Map<BodyField, String> _texts = {
    for (final field in BodyField.values) field: '',
  };

  /// The calories typed for the days of this week, from Monday.
  final List<String> planDays = List.filled(DateTime.daysPerWeek, '');

  /// Whether the profile comes first, because something in it is missing.
  late final bool isProfileFirst;

  /// The sex: `m`, `f` or null.
  String? sex;

  /// The goal that is chosen.
  late Goal goal;

  /// The calories that the goal allows.
  String answer = '';

  /// The last message.
  String status = '';

  /// Whether the graph shows body fat, not weight.
  bool isFatGraph = false;

  /// How many days the graph shows; null for all.
  int? days = kDefaultRangeDays;

  /// Whether the log says enough for the "calibrated" choice.
  bool canCalibrate = false;

  /// The graph; null when there is nothing to draw.
  WeightGraph? graph;

  Map<BodyBlock, String> _blocks = const {};

  Future<void>? _publishing;
  bool _isPublishDue = false;

  /// Done when no change waits to be sent: the program must not end before.
  Future<void> get published => _publishing ?? Future.value();

  DateTime get _now => home.now();

  /// What stands in [field].
  String text(BodyField field) => _texts[field]!;

  /// The lines of [block].
  String block(BodyBlock block) => _blocks[block] ?? '';

  /// The user typed [value] into [field].
  void typed(BodyField field, String value) => _texts[field] = value;

  // An error here must not take the window down: kuhy would be locked out.
  void _safely(void Function() action) {
    try {
      action();
    } on Object catch (error, stack) {
      home.warn('the body tab failed: $error\n$stack');
      status = Sign.warn;
    }
    changed();
  }

  void _showGoal() =>
      _texts.addAll({.amount: short(goal.amount), .floor: '${goal.floor}'});

  /// Reads and counts everything again.
  void refresh() => _safely(_refresh);

  void _refresh() {
    final now = _now;
    final view = BodyView.of(
      home,
      today: now,
      goal: goal,
      atKg: _kg(text(.atKg)),
      days: days,
    );
    answer = answerText(view.numbers?.target, goal);
    canCalibrate = view.outlook?.accuracy?.calibratedOk ?? false;
    _blocks = {
      for (final MapEntry(key: block, value: lines) in {
        BodyBlock.summary: profileGlyphs(view, now),
        BodyBlock.table: targetGlyphs(view),
        BodyBlock.bodyFat: bodyFatGlyphs(view),
        BodyBlock.bmi: bmiGlyphs(view),
        BodyBlock.ideal: idealGlyphs(view),
        BodyBlock.bmr: bmrGlyphs(view),
        BodyBlock.workouts: activityGlyphs(view),
        BodyBlock.plan: planGlyphs(_plan(now)),
        BodyBlock.outlook: outlookGlyphs(view),
        BodyBlock.accuracy: accuracyGlyphs(view),
      }.entries)
        block: lines.join('\n'),
    };
    graph = WeightGraph.of(
      inRange(isFatGraph ? view.bodyFats : view.weights, now, days),
      kGraphBox,
      healthy: isFatGraph ? null : view.numbers?.healthy,
      outlook: isFatGraph ? null : view.outlook,
    );
  }

  WeekPlan _plan(DateTime now) {
    int? whole(String text) => _number(text)?.toInt();
    final target = _number(text(.planTarget)) == 0
        ? null
        : whole(text(.planTarget));
    return planWeek(now, target ?? budgetOrDefault(home), kcalByDay(home), {
      for (final (index, text) in planDays.indexed) index: ?whole(text),
    });
  }

  /// Shows the last [count] days, or all.
  void setRange(int? count) {
    days = count;
    refresh();
  }

  /// Shows body fat or weight.
  void showFat({required bool isFat}) {
    isFatGraph = isFat;
    refresh();
  }

  void _save(String? Function() action) => _safely(() {
    final problem = action();
    if (problem != null) {
      status = problem;
      return;
    }
    _publish();
    _refresh();
  });

  void _publish() {
    _isPublishDue = true;
    _publishing ??= _publishAll();
  }

  Future<void> _publishAll() async {
    while (_isPublishDue) {
      _isPublishDue = false;
      String? reason;
      try {
        reason = await publish();
      } on Object catch (error) {
        reason = 'sync failed: $error';
      }
      if (reason == null) continue;
      home.warn('the body was not published: $reason');
      status = '${Sign.ok}   ${Sign.error} ${Sign.sync}';
      changed();
    }
    _publishing = null;
  }

  /// Takes the goal as it is typed, with what the user just chose.
  void setGoal({
    String? direction,
    String? amount,
    String? weightUnit,
    String? timeUnit,
    String? activity,
    bool? auto,
  }) => _save(() {
    if (amount != null) typed(.amount, amount);
    final much = _number(text(.amount));
    goal = goalFromJson({
      ...goalToJson(goal),
      'dir': ?direction,
      if (much != null && much >= 0) 'amt': much,
      'wu': ?weightUnit,
      'tu': ?timeUnit,
      'act': ?activity,
      'auto': ?auto,
      'fl': ?_number(text(.floor)),
    });
    _showGoal();
    BodyStore(home).setGoal(goal);
    status = Sign.ok;
    return null;
  });

  /// Saves the target weight; an empty field goes back to the ideal one.
  void saveTarget() => _save(() {
    final typed = pythonStrip(text(.target));
    final kg = _kg(typed);
    if (typed.isNotEmpty && kg == null) return '${Sign.error} $_kgLimits';
    BodyStore(home).setTargetKg(kg);
    final said = kg == null ? Sign.dash : '${short(kg)} kg';
    status = '${Sign.ok} $kTargetSign $said';
    return null;
  });

  /// Saves the profile.
  void saveProfile() => _save(() {
    final (birth, height) = (dayOf(text(.birth)), _number(text(.height)));
    final isTall =
        height != null && height >= _minHeight && height <= _maxHeight;
    if (birth == null || !isTall || sex == null) {
      return '${Sign.error} ${Sign.birth}  cm  ${Sign.sex.values.join()}';
    }
    BodyStore(home)
        .setProfile({'birth': birth, 'height_cm': height, 'sex': sex});
    status = Sign.ok;
    return null;
  });

  /// Saves the weight of a day.
  void saveWeight() => _save(() {
    final (kg, day) = (_number(text(.weight)), dayOf(text(.weightDay)));
    if (day == null || kg == null || !plausibleKg(kg)) {
      return '${Sign.error} $_kgLimits  $_dayShape';
    }
    _storeWeight(day, kg);
    if (BodyStore(home).newestWeight()?.$1 == day) typed(.atKg, short(kg));
    status = '${Sign.ok} ${short(kg)} kg  $day';
    return null;
  });

  /// Deletes the weight of a day.
  void deleteWeight() => _save(() {
    final day = dayOf(text(.weightDay));
    if (day == null) return _dayHint;
    _storeWeight(day, null);
    status = '${Sign.delete} $day';
    return null;
  });

  // The budget counts the protein with the newest weight.
  void _storeWeight(String day, double? kg) {
    final store = BodyStore(home)..setWeight(day, kg);
    if (store.newestWeight() case (final last, final newest)
        when day.compareTo(last) >= 0) {
      updateWeight(home, newest);
    }
  }

  /// Saves the body fat of a day.
  void saveBodyFat() => _save(() {
    final (percent, day) = (_number(text(.fat)), dayOf(text(.fatDay)));
    if (day == null || percent == null || !plausibleBodyFat(percent)) {
      return '${Sign.error} 3${Sign.dash}70%  $_dayShape';
    }
    BodyStore(home).setBodyFat(day, percent);
    status = '${Sign.ok} ${short(percent)}%  $day';
    return null;
  });

  /// Deletes the body fat of a day.
  void deleteBodyFat() => _save(() {
    final day = dayOf(text(.fatDay));
    if (day == null) return _dayHint;
    BodyStore(home).setBodyFat(day, null);
    status = '${Sign.delete} $day';
    return null;
  });
}
