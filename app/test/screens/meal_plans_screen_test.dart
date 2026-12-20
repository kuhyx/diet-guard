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
    expect(find.byIcon(Icons.event_note), findsNWidgets(2));
  });

  testWidgets('lists plans newest first and opens one', (tester) async {
    await MealPlanService.initForTesting(MemoryDocStore());
    await MealPlanService.instance.applyMerged({
      'old': {'title': 'Old', 'from': '2026-11-01', 'to': '2026-11-01'},
      'new': {
        'title': 'Delio 20.12',
        'from': '2026-12-20',
        'to': '2026-12-28',
        'text': _text,
      },
      'undated': {'title': 'Undated', 'from': 'soon'},
    });
    await tester.pumpWidget(const MaterialApp(home: MealPlansScreen()));

    final titles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title! as Text).data)
        .toList();
    expect(titles, ['Undated', 'Delio 20.12', 'Old']);
    expect(find.text('20.12.2026 – 28.12.2026'), findsOneWidget);
    expect(find.text('01.11.2026'), findsOneWidget);
    expect(find.text('soon'), findsOneWidget);

    await tester.tap(find.text('Delio 20.12'));
    await tester.pumpAndSettle();
    expect(find.byType(MealPlanDetailScreen), findsOneWidget);
    expect(find.text('Sun 20.12'), findsOneWidget);
    expect(find.text('Meal plan, Delio'), findsOneWidget);
  });

  testWidgets('a plan without days shows an empty range', (tester) async {
    const plan = MealPlan(id: 'x', title: 'x', from: '', to: '', text: '');
    await tester.pumpWidget(
      const MaterialApp(home: MealPlanDetailScreen(plan: plan)),
    );
    expect(find.byType(MealPlanText), findsOneWidget);
  });
}
