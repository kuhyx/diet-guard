/// A tap outside the app: camera, then straight to Claude.
library;

import 'dart:typed_data';

import 'package:diet_guard_app/screens/log_meal_screen.dart';
import 'package:diet_guard_app/services/capture_requests.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/claude_relay_fake.dart';
import 'package:diet_guard_app/services/meal_photo_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'log_meal_test_support.dart';

class _Camera implements MealPhotoSource {
  final List<PhotoOrigin> asked = [];
  Uint8List? next = Uint8List.fromList([1, 2, 3]);

  @override
  Future<Uint8List?> pick(PhotoOrigin origin) async {
    asked.add(origin);
    return next;
  }
}

void main() {
  late Future<void> Function() restore;
  late FakeClaudeRelayClient relay;
  late _Camera camera;

  setUp(() async {
    restore = await isolateLogScreenState();
    // Stored at once: the spinner of a send in flight never settles.
    relay = FakeClaudeRelayClient()..script.add(const ClaudeRelaySent());
    camera = _Camera();
  });
  tearDown(() async {
    CaptureRequests.instance.take();
    await restore();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LogMealScreen(relay: relay, photos: camera),
      ),
    );
    await settle(tester);
  }

  testWidgets('a tap that started the app: the photo is sent by itself', (
    tester,
  ) async {
    pinLogMealClock(13); // 08:00 and 12:00 are due
    await tester.runAsync(() async {
      CaptureRequests.instance.request();
      await open(tester);

      expect(camera.asked, [PhotoOrigin.camera]);
      expect(relay.sent.single.photoJpeg, camera.next);
      expect(relay.sent.single.slotMinute, 480);
    });
  });

  testWidgets('before the first slot the photo goes to that slot', (
    tester,
  ) async {
    pinLogMealClock(7, 45);
    await tester.runAsync(() async {
      CaptureRequests.instance.request();
      await open(tester);
      expect(relay.sent.single.slotMinute, 480);
    });
  });

  testWidgets('a tap while another screen is open closes that screen', (
    tester,
  ) async {
    pinLogMealClock(13);
    await tester.runAsync(() async {
      await open(tester);
      expect(camera.asked, isEmpty);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Text('other')),
      );
      await settle(tester);
      expect(find.text('other'), findsOneWidget);

      CaptureRequests.instance.request();
      await settle(tester);

      expect(find.text('other'), findsNothing);
      expect(relay.sent, hasLength(1));
    });
  });

  testWidgets('backing out of the camera sends nothing', (tester) async {
    pinLogMealClock(13);
    camera.next = null;
    await tester.runAsync(() async {
      CaptureRequests.instance.request();
      await open(tester);
      expect(camera.asked, hasLength(1));
      expect(relay.sent, isEmpty);
    });
  });
}
