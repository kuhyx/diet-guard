/// Requests from outside the app to photograph a meal now.
///
/// The three doors are the camera action on a reminder, the launcher shortcut
/// and the quick settings tile. The first arrives through the notification
/// plugin, the other two through `MainActivity.kt`; the log screen answers all
/// of them the same way (`log_meal_capture_mixin.dart`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The id of the camera action on a reminder.
const String captureActionId = 'capture';

/// The channel `MainActivity.kt` speaks on.
@visibleForTesting
const MethodChannel captureChannel = MethodChannel('diet_guard/capture');

/// Holds one unanswered request until the log screen takes it.
///
/// A flag and not a queue: two taps before the camera opens are one meal.
class CaptureRequests extends ChangeNotifier {
  CaptureRequests._();

  /// The app-wide instance.
  static final CaptureRequests instance = CaptureRequests._();

  bool _pending = false;

  /// Asks for the camera.
  void request() {
    _pending = true;
    notifyListeners();
  }

  /// Returns whether a request is waiting, and answers it.
  bool take() {
    final pending = _pending;
    _pending = false;
    return pending;
  }

  /// Listens to the activity and picks up a tap that started the app.
  ///
  /// The browser build has no activity, hence the swallowed
  /// [MissingPluginException].
  Future<void> connect() async {
    captureChannel.setMethodCallHandler((_) async => request());
    try {
      final launched = await captureChannel.invokeMethod<bool>('takeLaunch');
      if (launched ?? false) request();
    } on MissingPluginException {
      return;
    }
  }
}
