import 'package:diet_guard_app/screens/log_meal_progress.dart';
import 'package:diet_guard_app/site/today_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app shows a card only after a log, outside due mode', () {
    expect(todayFooter(null, due: false, typing: false), isEmpty);
    final progress = buildTodayProgress(const {});
    expect(todayFooter(progress, due: false, typing: false), hasLength(2));
    expect(todayFooter(progress, due: true, typing: false), isEmpty);
    expect(todayFooter(progress, due: false, typing: true), isEmpty);
  });
}
