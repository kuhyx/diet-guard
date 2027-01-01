/// The tab with the month, the budget and the meal times.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_gate/src/bits.dart';
import 'package:diet_guard_gate/src/gate_state.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';

/// The history tab on one monitor.
class HistoryTab extends StatelessWidget {
  /// Draws [state].
  const new(this.state, this.theme, {super.key});

  /// What all monitors share.
  final GateState state;

  /// The sizes.
  final GateTheme theme;

  CalendarModel get _model => state.calendar;

  Widget _field(CalendarField field, double width, {required bool isOpen}) =>
      GateField(
        key: ValueKey(field),
        controller: state.history[field]!,
        onChanged: (text) => state.typedHistory(field, text),
        width: width,
        isReadOnly: !isOpen,
        theme: theme,
      );

  Widget _time(CalendarField field) {
    final isOpen = _model.isEditingSchedule;
    Widget step(String sign, {required bool isUp}) => GateButton(
      sign,
      isOpen ? () => state.step(field, isUp: isUp) : null,
      theme: theme,
    );
    return line(theme, [
      step('▼', isUp: false),
      _field(field, 80, isOpen: isOpen),
      step('▲', isUp: true),
    ]);
  }

  Widget _status(BuildContext context, EditStatus said) => Text(
    said.text,
    style: theme.label(
      said.isError
          ? Theme.of(context).colorScheme.error
          : context.statusColors.success,
    ),
  );

  Widget _cell(MonthCell cell) {
    final tone = switch (cell.status) {
      null || .notLogged => AppPillTone.neutral,
      .green => AppPillTone.success,
      .yellow => AppPillTone.warning,
      .red => AppPillTone.danger,
    };
    final day = cell.day;
    return Container(
      width: 48 * theme.density,
      margin: EdgeInsets.all(theme.xs / 2),
      // A place before or after the month stays empty.
      child: day == null
          ? const SizedBox(height: 48)
          : AppDayCell('$day', tone: tone, onTap: null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = theme.label(kText);
    final cells = _model.cells;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        line(theme, [
          Text('${Sign.budget} kcal', style: label),
          _field(.budget, 110, isOpen: _model.isEditingBudget),
          GateButton(
            _model.isEditingBudget ? Sign.ok : Sign.food,
            _model.editOrSaveBudget,
            theme: theme,
          ),
        ]),
        _status(context, _model.budgetStatus),
        line(theme, [
          Text(Sign.clock, style: label),
          _time(.first),
          Text(Sign.dash, style: label),
          _time(.last),
          Text(Sign.times, style: label),
          _field(.count, 60, isOpen: _model.isEditingSchedule),
          GateButton(
            _model.isEditingSchedule ? Sign.ok : Sign.food,
            _model.editOrSaveSchedule,
            theme: theme,
          ),
        ]),
        Text(_model.times, style: label),
        _status(context, _model.scheduleStatus),
        line(theme, [
          GateButton('◀', () => _model.turn(-1), theme: theme),
          Text(_model.monthLabel, style: theme.subtitle(kText, bold: true)),
          GateButton('▶', () => _model.turn(1), theme: theme),
        ]),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, dot) in Sign.weekdays.indexed)
              SizedBox(
                width: 48 * theme.density + theme.xs,
                child: Text(
                  dot,
                  textAlign: TextAlign.center,
                  style: theme.caption(
                    index < 5 ? kMuted : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
        for (var week = 0; week < kMonthRows; week++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final cell in cells.skip(week * 7).take(7)) _cell(cell),
            ],
          ),
        Text(_model.streaks, style: theme.label(kText, bold: true)),
        Text(_model.yearToDate, style: theme.caption(kMuted)),
        Text(_model.averages, style: theme.caption(kMuted)),
      ],
    );
  }
}
