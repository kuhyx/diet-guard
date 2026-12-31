import 'package:diet_guard_app/screens/meal_plans_screen.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/widgets/meal_plan_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../services/body_test_support.dart';

const _text = '''
# Meal plan, Delio

Fresh days 20, 21.

| Day | 1 breakfast | 2 snack |
|---|---|---|
| Sun 20.12 | Serek (260) | Kabanosy (325) | extra |
| Mon 21.12 | Serek (260) | |

Left for 30.12: 1 gulasz.
''';

void main() {
  tearDown(MealPlanService.resetForTesting);

  test('parsePlan turns table rows into labelled cards', () {
    final blocks = parsePlan(_text);
    expect(blocks.first, isA<PlanHeading>());
    expect((blocks[1] as PlanParagraph).text, 'Fresh days 20, 21.');
    final sun = blocks[2] as PlanRow;
    expect(sun.title, 'Sun 20.12');
    expect(sun.cells, [
      ('1 breakfast', 'Serek (260)'),
      ('2 snack', 'Kabanosy (325)'),
      ('', 'extra'),
    ]);
    expect((blocks[3] as PlanRow).cells, [('1 breakfast', 'Serek (260)')]);
    expect(blocks.last, isA<PlanParagraph>());
    // A blank line ends the table: the next pipe line is a new header.
    expect(parsePlan('| a | b |\n\n| c | d |\n| 1 | 2 |'), hasLength(1));
  });

  testWidgets('without plans it shows only the icon', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MealPlansScreen()));
    expect(find.byType(ListTile), findsNothing);
    expect(find.byIcon(Icons.event_note), findsOneWidget);
  });

  test('orderDays puts today first, then coming days, past on request', () {
    PlannedDay day(String d) => PlannedDay(day: d, meals: const []);
    final days = [day('2026-12-18'), day('2026-12-23'), day('2026-12-20')];
    String order({required bool past}) => orderDays(
      days,
      today: '2026-12-20',
      showPast: past,
    ).map((d) => d.day).join(',');
    expect(order(past: false), '2026-12-20,2026-12-23');
    expect(order(past: true), '2026-12-20,2026-12-23,2026-12-18');
    expect(dayLabel('2026-12-20'), 'Sun 20.12');
    expect(dayLabel('soon'), 'soon');
    expect(clockLabel(645), '10:45');
  });

  testWidgets('lists days, hides past ones, opens a day at slot times', (
    tester,
  ) async {
    await MealPlanService.initForTesting(MemoryDocStore());
    Map<String, Object> meal(String name, int kcal) => {
      'name': name,
      'kcal': kcal,
      'protein_g': 10,
      'fat_g': 2,
      'carbs_g': 30.4,
    };
    await MealPlanService.instance.applyMerged({
      'new': {
        'title': 'Delio',
        'from': '2026-12-19',
        'to': '2026-12-21',
        'days': [
          {
            'day': '2026-12-19',
            'meals': [meal('Old', 100)],
          },
          {
            'day': '2026-12-21',
            'meals': [meal('Skyr', 200), meal('Lasagne', 600), 'bad'],
          },
          {'day': '2026-12-20', 'meals': 'bad'},
          {'no': 'day'},
          'bad',
        ],
      },
      'older': {
        'title': 'Older',
        'from': '2026-12-01',
        'days': [
          {
            'day': '2026-12-21',
            'meals': [meal('Shadowed', 1)],
          },
        ],
      },
      'text': {'title': 'Free text', 'from': '2026-11-01', 'text': _text},
    });
    await tester.pumpWidget(
      MaterialApp(home: MealPlansScreen(today: DateTime(2026, 12, 20))),
    );
    expect(find.text('Sun 20.12'), findsOneWidget);
    expect(find.text('Mon 21.12'), findsOneWidget);
    expect(find.text('Sat 19.12'), findsNothing);
    expect(find.text('800'), findsOneWidget);
    expect(find.text('Free text'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.history));
    await tester.pump();
    expect(find.text('Sat 19.12'), findsOneWidget);

    await tester.tap(find.text('Mon 21.12'));
    await tester.pumpAndSettle();
    expect(find.byType(MealPlanDayScreen), findsOneWidget);
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('12:00'), findsOneWidget);
    expect(find.text('Lasagne'), findsOneWidget);
    expect(find.text('Shadowed'), findsNothing);
    expect(find.text('30'), findsNWidgets(2));
    expect(find.text('60'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free text'));
    await tester.pumpAndSettle();
    expect(find.byType(MealPlanDetailScreen), findsOneWidget);
    expect(find.text('Sun 20.12'), findsOneWidget);
  });
}
