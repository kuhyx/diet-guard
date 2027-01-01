/// Offers the [MealTools] to Claude over the standard input and output.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp/server.dart';
import 'package:diet_guard_pc/src/mcp/meal_tools.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';

final _readOnly = ToolAnnotations(
  readOnlyHint: true,
  idempotentHint: true,
  openWorldHint: false,
);

final _appends = ToolAnnotations(
  readOnlyHint: false,
  destructiveHint: false,
  idempotentHint: false,
  openWorldHint: true,
);

const _statusHelp = '''
Return today's intake status without ever revealing the daily budget.

Reports the calories and macros consumed so far, how they stand against the budget ("on track" / "approaching limit" / "OVER BUDGET", or null when no budget is set), which slots are due (HH:MM labels), and which are logged and current (minutes of day, e.g. 435 for 07:15).''';

const _mealsHelp = '''
List today's logged meals (valid entries only), newest last.

Each has its description, calories, macros, portion, source and slot minute.''';

const _averagesHelp = '''
Return average kcal/day for this and last week, and this and last month.

Only logged days count. The band ("under" / "slightly_over" / "very_over") is against the budgets of those same days. Every period ends yesterday, as today is still being logged. A period without a finished logged day has avg_kcal null. The budget itself is never returned.''';

const _slotsHelp = '''
Return today's meal slots and which one is current.

Each slot is {"minute": m, "label": "HH:MM"}; the label is what the slot argument of log_meal accepts. current_slot is a minute too, or null before the first slot.''';

const _logHelp = '''
Resolve and (on confirm) log a meal to today's food log (gated write).

With confirm=false (the default) nothing is written: the answer shows the nutrition and the slot that the entry would satisfy. Call again with confirm=true to append it. Nutrition comes from the given macros, else from the food bank and the staples, else from Open Food Facts.

Returns a preview or the applied result; {"ok": false, "reason": ...} when the food is not known or the log cannot be written.''';

/// The server; it ends when the input does.
base class MealMcpServer extends MCPServer with ToolsSupport {
  /// Serves [_meals] on [channel].
  new(super.channel, this._meals)
    : super.fromStreamChannel(
        implementation: Implementation(name: 'diet-guard', version: '1.0.0'),
      ) {
    final none = ObjectSchema();
    void read(
      String name,
      String title,
      String help,
      FutureOr<Answer> Function() ask,
    ) => registerTool(
      Tool(
        name: name,
        title: title,
        description: help,
        inputSchema: none,
        annotations: _readOnly,
      ),
      (_) async => _result(await ask()),
    );
    read('get_status', "Today's intake status", _statusHelp, _meals.status);
    read('list_today', 'Meals logged today', _mealsHelp, _meals.meals);
    read(
      'get_averages',
      'Weekly and monthly average intake',
      _averagesHelp,
      _meals.averages,
    );
    read('get_slots', 'Meal slots for the day', _slotsHelp, _meals.slots);
    registerTool(_logTool, _log);
  }

  final MealTools _meals;

  static final _logTool = Tool(
    name: 'log_meal',
    title: 'Log',
    description: _logHelp,
    annotations: _appends,
    inputSchema: ObjectSchema(
      properties: {
        'description': StringSchema(
          description: 'What was eaten, e.g. "big mac".',
        ),
        'grams': _orNull(
          NumberSchema(),
          'Portion size in grams; rescales what the lookup finds.',
        ),
        'macros': _orNull(
          ObjectSchema(
            properties: {
              'kcal': NumberSchema(),
              'protein': NumberSchema(),
              'carbs': NumberSchema(),
              'fat': NumberSchema(),
            },
            required: ['kcal'],
          ),
          'Nutrition that is already known; then nothing is looked up.',
        ),
        'slot': Schema.combined(
          description:
              'The slot as "HH:MM", or an hour; one of get_slots. Without it '
              'the slot that fits the time now.',
          anyOf: [IntegerSchema(), StringSchema(), NullSchema()],
        ),
        'confirm': BooleanSchema(
          description: 'true appends the entry; otherwise only a preview.',
        ),
      },
      required: ['description'],
    ),
  );

  static Schema _orNull(Schema schema, String help) =>
      Schema.combined(description: help, anyOf: [schema, NullSchema()]);

  static CallToolResult _result(Answer answer) => CallToolResult(
    content: [
      TextContent(text: const JsonEncoder.withIndent('  ').convert(answer)),
    ],
    structuredContent: answer,
  );

  Future<CallToolResult> _log(CallToolRequest request) async {
    final values = request.arguments!;
    double of(Map<Object?, Object?> map, String key) =>
        (map[key] as num? ?? 0).toDouble();
    final slot = values['slot'];
    return _result(
      await _meals.log(
        values['description']! as String,
        grams: (values['grams'] as num?)?.toDouble(),
        macros: switch (values['macros']) {
          final Map<Object?, Object?> typed => (
            kcal: of(typed, 'kcal'),
            proteinG: of(typed, 'protein'),
            carbsG: of(typed, 'carbs'),
            fatG: of(typed, 'fat'),
            perGrams: null,
          ) as ManualMacros,
          _ => null,
        },
        slot: slot is double ? slot.toInt() : slot,
        isConfirmed: values['confirm'] == true,
      ),
    );
  }
}
