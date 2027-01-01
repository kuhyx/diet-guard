// The questions and sheets of logging and mirroring hold WCAG 2.2 AAA.

import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:diet_guard/models/food_suggestion.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_app/screens/github_mirror_screen.dart';
import 'package:diet_guard_app/screens/log_meal_screen.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/widgets/autocomplete_suggestion_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'e2e_github_header.dart';
import 'fake_secure_storage.dart';
import 'label_finders.dart';
import 'screens/log_meal_test_support.dart';

const _nothing = Nutrition(
  kcal: 0,
  proteinG: 0,
  carbsG: 0,
  fatG: 0,
  grams: 100,
  source: 'manual',
);

void main() {
  late Future<void> Function() restore;

  setUp(() async {
    restore = await isolateLogScreenState();
    SharedPreferences.setMockInitialValues({});
    installFakeSecureStorage();
  });
  tearDown(() => restore());

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      MaterialApp(
        // The debug banner is not in a release, and lies over the top right.
        debugShowCheckedModeBanner: false,
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        home: screen,
      ),
    );
  }

  Future<void> rest(WidgetTester tester) async {
    await tester.runAsync(() => settle(tester));
    await tester.pumpAndSettle();
  }

  testWidgets('the question about a repeated "nothing" holds WCAG AAA', (
    tester,
  ) async {
    // The screen reads its files from the first frame on, so it is built and
    // driven in the real async zone; the audit starts its own runAsync.
    await tester.runAsync(() async {
      for (var i = 0; i < 2; i++) {
        await LogStorageService.instance.logMeal('nothing', _nothing);
      }
      await show(tester, const LogMealScreen());
      await settle(tester);
      await tester.enterText(find.byType(TextField).at(0), 'nothing');
      await settle(tester);
      await tester.tap(controlByLabel('Log meal'));
      await settle(tester);
    });
    expect(find.byType(AlertDialog), findsOneWidget);
    await expectWcagAaa(tester);
  });

  testWidgets('the sheet of more suggestions holds WCAG AAA', (tester) async {
    // A phone's window: every row of the sheet fits in it.
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(
      tester,
      Scaffold(
        body: AutocompleteSuggestionList(
          compact: true,
          suggestions: [
            for (final name in ['Oats', 'Skyr', 'Rice', 'Apple', 'Egg'])
              FoodSuggestion(name: name, nutrition: _nothing),
          ],
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  testWidgets('connecting GitHub holds WCAG AAA in both dialogs', (
    tester,
  ) async {
    final mock = e2eMock((req) async {
      if (req.url.path.contains('device/code')) {
        return http.Response(
          jsonEncode({
            'device_code': 'dev123',
            'user_code': 'WXYZ-1234',
            'verification_uri': 'https://github.com/login/device',
            'interval': 60,
            'expires_in': 900,
          }),
          200,
        );
      }
      return http.Response('', 404);
    });
    await show(tester, GitHubMirrorScreen(httpClient: mock));
    await rest(tester);
    // No client id yet: the setup dialog asks for it.
    await tester.tap(byIconLabel('Connect GitHub'));
    // Not rest(): the dialog's cursor blinks for ever in the real async zone.
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    await tester.enterText(find.byType(TextField).last, 'cid');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // The code dialog waits with a spinner, which never settles.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('WXYZ-1234'), findsOneWidget);
    await expectWcagAaa(tester);
    // Close the dialog and let its last poll wait run out.
    await tester.binding.handlePopRoute();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 61));
  });
}
