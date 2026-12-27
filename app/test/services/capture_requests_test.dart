/// The doors from outside the app to the meal camera.
library;

import 'package:diet_guard_app/services/capture_requests.dart';
import 'package:diet_guard_app/services/notification_backend_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final requests = CaptureRequests.instance;

  tearDown(() {
    requests.take();
    messenger.setMockMethodCallHandler(captureChannel, null);
  });

  void activity({required bool? launched}) => messenger
      .setMockMethodCallHandler(captureChannel, (call) async => launched);

  Future<void> tapWhileOpen(MethodChannel channel, MethodCall call) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(call),
        (_) {},
      );

  test('one request is answered once, however many taps', () {
    requests
      ..request()
      ..request();
    expect(requests.take(), isTrue);
    expect(requests.take(), isFalse);
  });

  test('a tap that started the app is picked up', () async {
    activity(launched: true);
    await requests.connect();
    expect(requests.take(), isTrue);
  });

  test('a plain start asks for nothing', () async {
    activity(launched: false);
    await requests.connect();
    expect(requests.take(), isFalse);
  });

  test('without an activity (the browser) connecting is harmless', () async {
    await requests.connect();
    expect(requests.take(), isFalse);
  });

  test('a tap while the app is open notifies the screen', () async {
    activity(launched: false);
    await requests.connect();
    var told = 0;
    void listen() => told++;
    requests.addListener(listen);
    addTearDown(() => requests.removeListener(listen));

    await tapWhileOpen(captureChannel, const MethodCall('capture'));

    expect(told, 1);
    expect(requests.take(), isTrue);
  });

  group('the reminder', () {
    const plugin = MethodChannel('dexterous.com/flutter/local_notifications');

    Future<void> respond(String? actionId) => tapWhileOpen(
      plugin,
      MethodCall('didReceiveNotificationResponse', {
        'notificationId': 720,
        'actionId': actionId,
        'notificationResponseType': actionId == null ? 0 : 1,
      }),
    );

    test('its camera action asks, a tap on its body does not', () async {
      installFakeAndroidNotifications();
      await LocalNotificationsBackend(
        FlutterLocalNotificationsPlugin(),
      ).initialize();

      await respond(null);
      expect(requests.take(), isFalse);

      await respond(captureActionId);
      expect(requests.take(), isTrue);
    });

    test('carries the camera action, and is loud once while early', () async {
      final log = installFakeAndroidNotifications();
      final backend = LocalNotificationsBackend(
        FlutterLocalNotificationsPlugin(),
      );
      await backend.show(720, '12:00');
      await backend.show(960, '16:00', upcoming: true);

      final sent = [
        for (final call in log)
          if (call.method == 'show')
            (call.arguments as Map)['platformSpecifics'] as Map,
      ];
      expect(sent.map((s) => s['onlyAlertOnce']), [false, true]);
      for (final details in sent) {
        final action = (details['actions'] as List).single as Map;
        expect(action['id'], captureActionId);
        // Without it Android would run the tap in the background, with no
        // activity to open the camera from.
        expect(action['showsUserInterface'], isTrue);
      }
    });
  });
}
