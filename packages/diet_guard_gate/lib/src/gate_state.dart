/// What all monitors share: the three tabs, and one controller per field, so
/// that each monitor shows what is typed on another.
library;

import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter/widgets.dart';

/// The fields of the history tab.
enum CalendarField {
  /// The calories of a day.
  budget,

  /// The first meal.
  first,

  /// The last meal.
  last,

  /// The number of meals.
  count,
}

/// The cursors of one monitor.
typedef MealFocus = Map<MealField, FocusNode>;

/// The state behind the window.
class GateState extends ChangeNotifier {
  /// Listens to the three models.
  new(this.form, this.calendar, this.body) {
    form
      ..changed = _changed
      ..focus = _focus;
    calendar
      ..changed = _changed
      ..budgetChanged = () {
        form.refresh();
        body.refresh();
      };
    body.changed = _changed;
    _copy();
  }

  /// The log tab.
  final LogForm form;

  /// The history tab.
  final CalendarModel calendar;

  /// The body tab.
  final BodyModel body;

  /// The tab that is shown.
  int get tab => _tab;
  int _tab = 0;
  set tab(int value) {
    _tab = value;
    notifyListeners();
  }

  /// The texts of the log tab.
  final Map<MealField, TextEditingController> meal = {
    for (final field in MealField.values) field: TextEditingController(),
  };

  /// The texts of the history tab.
  final Map<CalendarField, TextEditingController> history = {
    for (final field in CalendarField.values) field: TextEditingController(),
  };

  /// The texts of the body tab.
  final Map<BodyField, TextEditingController> bodyTexts = {
    for (final field in BodyField.values) field: TextEditingController(),
  };

  /// The texts of the week plan, from Monday.
  final List<TextEditingController> planDays = [
    for (var day = 0; day < DateTime.daysPerWeek; day++)
      TextEditingController(),
  ];

  /// The cursors of each monitor that shows the log tab.
  final List<MealFocus> cursors = [];

  void _focus(MealField field) {
    final active = cursors
        .where((one) => one.values.any((node) => node.hasFocus))
        .firstOrNull;
    (active ?? cursors.firstOrNull)?[field]?.requestFocus();
  }

  void _changed() {
    _copy();
    notifyListeners();
  }

  void _copy() {
    void put(TextEditingController to, String text) {
      if (to.text != text) {
        to.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    }

    for (final MapEntry(:key, :value) in meal.entries) {
      put(value, form.fields.text(key));
    }
    for (final MapEntry(:key, :value) in bodyTexts.entries) {
      put(value, body.text(key));
    }
    put(history[CalendarField.budget]!, calendar.budget);
    put(history[CalendarField.first]!, calendar.first);
    put(history[CalendarField.last]!, calendar.last);
    put(history[CalendarField.count]!, calendar.count);
  }

  /// The user typed [text] into [field] of the history tab.
  void typedHistory(CalendarField field, String text) {
    switch (field) {
      case .budget:
        calendar.budget = text;
      case .first:
        calendar.first = text;
      case .last:
        calendar.last = text;
      case .count:
        calendar.count = text;
    }
  }

  /// The user chose the sex.
  void pickSex(String sex) {
    body.sex = sex;
    notifyListeners();
  }

  /// Moves a meal time to the next mark, or the one before.
  void step(CalendarField field, {required bool isUp}) {
    final text = stepTime(
      history[field]!.text,
      isUp: isUp,
      lowest: field == .last ? 15 : 0,
    );
    typedHistory(field, text);
    _changed();
  }

  @override
  void dispose() {
    form.dispose();
    calendar
      ..changed = () {}
      ..budgetChanged = () {};
    body.changed = () {};
    for (final one in [
      ...meal.values,
      ...history.values,
      ...bodyTexts.values,
      ...planDays,
    ]) {
      one.dispose();
    }
    super.dispose();
  }
}
