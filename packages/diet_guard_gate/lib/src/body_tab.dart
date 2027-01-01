/// The tab with the weight, the goal and the plan of the week.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard_gate/src/bits.dart';
import 'package:diet_guard_gate/src/gate_state.dart';
import 'package:diet_guard_gate/src/graph_painter.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';

const double _graphWidth = 560;
const double _dayWidth = 130;

/// The body tab on one monitor.
///
/// It has three columns, where the Python one scrolled: a lock must fit.
class BodyTab extends StatelessWidget {
  /// Draws [state].
  const new(this.state, this.theme, {super.key});

  /// What all monitors share.
  final GateState state;

  /// The sizes.
  final GateTheme theme;

  BodyModel get _model => state.body;

  Widget _field(BodyField field, double width) => GateField(
    key: ValueKey(field),
    controller: state.bodyTexts[field]!,
    onChanged: (text) => _model.typed(field, text),
    width: width,
    theme: theme,
  );

  Widget _word(String text) => Text(text, style: theme.label(kText));

  Widget _button(String sign, VoidCallback act, {bool isMain = false}) =>
      GateButton(sign, act, theme: theme, isMain: isMain);

  Widget _block(BodyBlock block, {double? width}) => Padding(
    padding: EdgeInsets.symmetric(vertical: theme.xs / 2),
    child: SizedBox(
      width: width,
      child: Text(
        _model.block(block),
        key: ValueKey(block),
        style: theme.caption(kText).copyWith(fontFamily: 'DejaVu Sans Mono'),
      ),
    ),
  );

  Widget _goal(BuildContext context) {
    final goal = _model.goal;
    return line(theme, [
      GateChoice(
        options: Sign.direction,
        picked: goal.direction,
        onPicked: (to) => _model.setGoal(direction: to),
        theme: theme,
      ),
      _field(.amount, 64),
      GateMenu(
        sign: '',
        options: {for (final much in presetAmounts) short(much): short(much)},
        onPicked: (much) => _model.setGoal(amount: much),
        theme: theme,
      ),
      GateMenu(
        sign: goal.weightUnit,
        options: {for (final unit in weightUnits.keys) unit: unit},
        onPicked: (unit) => _model.setGoal(weightUnit: unit),
        theme: theme,
      ),
      _word('/'),
      GateChoice(
        options: Sign.span,
        picked: goal.timeUnit,
        onPicked: (unit) => _model.setGoal(timeUnit: unit),
        theme: theme,
      ),
      GateMenu(
        sign: kActivitySigns[goal.activity] ?? goal.activity,
        options: {
          for (final choice in activityChoices)
            choice: kActivitySigns[choice] ?? choice,
        },
        disabled: {if (!_model.canCalibrate) calibrated},
        onPicked: (choice) => _model.setGoal(activity: choice),
        theme: theme,
      ),
      _button(Sign.ok, _model.setGoal, isMain: true),
      Text(
        _model.answer,
        style: theme.title(Theme.of(context).colorScheme.primary, bold: true),
      ),
    ]);
  }

  Widget _extras() => line(theme, [
    Checkbox(
      semanticLabel: 'Automatic pace',
      value: _model.goal.auto,
      onChanged: (isOn) => _model.setGoal(auto: isOn ?? false),
    ),
    _word(kAutoSign),
    _word('≥'),
    _field(.floor, 70),
    _word('kcal   @'),
    _field(.atKg, 70),
    _word('kg'),
    _button(Sign.ok, _model.setGoal),
    _word(kTargetSign),
    _field(.target, 70),
    _word('kg'),
    _button(Sign.ok, _model.saveTarget),
    _block(.table),
  ]);

  Widget _dated(
    String caption,
    (BodyField, BodyField) fields,
    VoidCallback save,
    VoidCallback delete,
  ) => line(theme, [
    _word(caption),
    _field(fields.$1, 70),
    _word(Sign.clock),
    _field(fields.$2, 120),
    _button(Sign.ok, save),
    _button(Sign.delete, delete),
  ]);

  Widget _graph(BuildContext context) => CustomPaint(
    size:
        Size(_graphWidth, _graphWidth * kGraphBox.height / kGraphBox.width) *
        theme.density,
    painter: GraphPainter(
      _model.graph,
      theme,
      scheme: Theme.of(context).colorScheme,
      status: context.statusColors,
    ),
  );

  List<Widget> _profile() => [
    line(theme, [
      _word(Sign.birth),
      _field(.birth, 120),
      _field(.height, 60),
      _word('cm'),
      GateChoice(
        options: Sign.sex,
        picked: _model.sex,
        onPicked: state.pickSex,
        theme: theme,
      ),
      _button(Sign.ok, _model.saveProfile),
    ]),
    _block(.summary),
  ];

  Widget _weights(BuildContext context) => _column([
    if (_model.isProfileFirst) ..._profile(),
    _dated(
      '${Sign.amount} kg',
      (.weight, .weightDay),
      _model.saveWeight,
      _model.deleteWeight,
    ),
    line(theme, [
      GateChoice(
        options: const {false: Sign.amount, true: '%'},
        picked: _model.isFatGraph,
        onPicked: (isFat) => _model.showFat(isFat: isFat),
        theme: theme,
      ),
      GateChoice(
        options: {for (final (text, days) in kGraphRanges) days ?? 0: text},
        picked: _model.days ?? 0,
        onPicked: (days) => _model.setRange(days == 0 ? null : days),
        theme: theme,
      ),
    ]),
    _graph(context),
    Text(_model.status, style: theme.label(kMuted)),
    _block(.outlook),
    if (!_model.isProfileFirst) ..._profile(),
  ]);

  Widget _numbers() => _column([
    _block(.bmi),
    _block(.ideal),
    _block(.bmr),
    _block(.accuracy),
    _block(.workouts),
    _dated('%', (.fat, .fatDay), _model.saveBodyFat, _model.deleteBodyFat),
    _block(.bodyFat),
  ]);

  Widget _week() => _column([
    line(theme, [
      _word('${Sign.average} kcal'),
      _field(.planTarget, 70),
      _button(Sign.ok, _model.refresh),
    ]),
    for (final (day, dot) in Sign.weekdays.indexed)
      line(theme, [
        SizedBox(width: 16, child: _word(dot)),
        GateField(
          key: ValueKey('plan-$day'),
          controller: state.planDays[day],
          onChanged: (text) => _model.planDays[day] = text,
          onSubmitted: _model.refresh,
          width: _dayWidth,
          theme: theme,
        ),
      ]),
    _block(.plan),
  ]);

  Widget _column(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  );

  @override
  Widget build(BuildContext context) => _column([
    _goal(context),
    _extras(),
    Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: theme.md,
      children: [_weights(context), _numbers(), _week()],
    ),
  ]);
}
