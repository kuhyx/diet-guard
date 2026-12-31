import 'package:diet_guard_app/screens/log_meal_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('logMealNavActions tooltips name each icon', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: logMealNavActions(
              onFoodBank: () {},
              onHistory: () {},
              onCalendar: () {},
              onSettings: () {},
              onBody: () {},
              onMealPlans: () {},
            ),
          ),
        ),
      ),
    );

    for (final label in [
      'Body',
      'Plans',
      'Foods',
      'History',
      'Calendar',
      'Sync',
    ]) {
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
  });
}
