/// The tab that logs a meal and so opens the lock.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard/services/rough.dart';
import 'package:diet_guard_gate/src/bits.dart';
import 'package:diet_guard_gate/src/gate_state.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter/services.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';

const double _width = 640;

final List<TextInputFormatter> _numbers = [
  TextInputFormatter.withFunction(
    (before, after) => isNumberOrBlank(after.text) ? after : before,
  ),
];

/// The log tab on one monitor.
class LogTab extends StatefulWidget {
  /// Draws [state].
  const new(this.state, this.at, {super.key});

  /// What all monitors share.
  final GateState state;

  /// The monitor.
  final GateSurface at;

  @override
  State<LogTab> createState() => _LogTabState();
}

class _LogTabState extends State<LogTab> {
  final MealFocus _cursor = {
    for (final field in MealField.values) field: FocusNode(),
  };

  GateState get _state => widget.state;
  GateTheme get _theme => widget.at.theme;

  @override
  void initState() {
    super.initState();
    _state.cursors.add(_cursor);
  }

  @override
  void dispose() {
    _state.cursors.remove(_cursor);
    for (final node in _cursor.values) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _field(MealField field, double width) => GateField(
    key: ValueKey(field),
    controller: _state.meal[field]!,
    focusNode: _cursor[field],
    autofocus: field == .desc && widget.at.first,
    onChanged: (text) => _state.form.typed(field, text),
    onSubmitted: _state.form.submit,
    width: width,
    maxLines: field == .desc ? 2 : 1,
    formatters: field == .desc ? const [] : _numbers,
    theme: _theme,
  );

  Widget _macro(MealField field, String sign, Color color) => Column(
    children: [
      Text(sign, style: _theme.caption(color)),
      _field(field, 90),
    ],
  );

  Widget _said(String text, TextStyle style) => SizedBox(
    width: _width,
    child: Text(text, style: style, textAlign: TextAlign.center),
  );

  Widget _suggestions() {
    final rows = _state.form.fields.suggestionRows;
    final style = _theme.label(kText);
    return Container(
      width: _width * _theme.density,
      height: kSuggestionRows * 24 * _theme.density,
      margin: EdgeInsets.symmetric(vertical: _theme.xs),
      color: AppPalette.inkRaised1,
      child: Column(
        children: [
          for (final (index, row) in rows.take(kSuggestionRows).indexed)
            Expanded(
              child: AppTap(
                onTap: () => _state.form.pickSuggestion(index),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(row, style: style, maxLines: 1),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (form, theme) = (_state.form, _theme);
    final fields = form.fields;
    GateButton button(String sign, VoidCallback act, {bool isMain = false}) =>
        GateButton(sign, act, theme: theme, isMain: isMain);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _said(form.header, theme.subtitle(kText, bold: true)),
        Text(Sign.food, style: theme.body(kText)),
        _field(.desc, _width),
        _suggestions(),
        line(theme, [
          Text(Sign.amount, style: theme.body(kText)),
          _field(.amount, 110),
          GateChoice(
            options: const {false: 'g', true: Sign.times},
            picked: fields.isPieces,
            onPicked: (pieces) => form.setPieces(pieces: pieces),
            theme: theme,
          ),
          Text(fields.basisPrefix, style: theme.label(kText)),
          _field(.per, 80),
          Text('g', style: theme.label(kText)),
        ]),
        line(theme, [
          _macro(.kcal, 'kcal', kText),
          _macro(.protein, Sign.protein, context.statusColors.success),
          _macro(.carbs, Sign.carbs, context.statusColors.warning),
          _macro(.fat, Sign.fat, Theme.of(context).colorScheme.error),
        ]),
        _said(form.projection, theme.label(kText, bold: true)),
        _said(
          form.preview,
          theme.body(Theme.of(context).colorScheme.primary, bold: true),
        ),
        line(theme, [
          button(Sign.ok, form.submit, isMain: true),
          button(form.claudeLabel, () => unawaited(form.claude())),
          button(Sign.sync, () => unawaited(form.sync())),
          button(Sign.delivery, () => unawaited(form.loadDelivery())),
          button(form.fillLabel, () => unawaited(form.fillAll())),
        ]),
        _said(
          form.status,
          theme.label(
            form.isError ? Theme.of(context).colorScheme.error : kText,
          ),
        ),
        if (form.isAskingNothing)
          line(theme, [
            for (final source in [kSkippedSource, kUnsureSource])
              button(sourceSign(source), () => form.pickNothing(source)),
          ]),
        _said(
          form.headline,
          theme.title(Theme.of(context).colorScheme.primary, bold: true),
        ),
        Text(
          form.dashboard,
          style: theme.caption(kMuted).copyWith(fontFamily: 'DejaVu Sans Mono'),
        ),
      ],
    );
  }
}
