/// Camera first: a tap outside the app opens the camera and sends the photo.
///
/// The photo goes to Claude without a second tap, because the tap that asked
/// for it (reminder, launcher shortcut, quick settings tile) already said
/// "log this". A wrong one is taken back with the undo on its row.
library;

import 'dart:async';

import 'package:diet_guard_app/screens/log_meal_claude_mixin.dart';
import 'package:diet_guard_app/services/capture_requests.dart';
import 'package:diet_guard_app/services/meal_photo_source.dart';
import 'package:material_ui/material_ui.dart';

/// Answers [CaptureRequests] for the log screen's state.
mixin LogMealCaptureMixin<T extends StatefulWidget> on LogMealClaudeMixin<T> {
  @override
  void initState() {
    super.initState();
    CaptureRequests.instance.addListener(_onRequest);
    // The tap that started the app came before this screen existed.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRequest());
  }

  @override
  void dispose() {
    CaptureRequests.instance.removeListener(_onRequest);
    super.dispose();
  }

  void _onRequest() {
    if (mounted && CaptureRequests.instance.take()) unawaited(_capture());
  }

  Future<void> _capture() async {
    // Another screen or a dialog may cover this one.
    Navigator.of(context).popUntil((route) => route.isFirst);
    resetFutureLog(); // the food is on the table now, not on a later day
    if (!await attachPhoto(PhotoOrigin.camera)) return;
    // Taking the photo took a while: read again which slot is open.
    await refreshSlots();
    if (mounted) sendToClaude();
  }
}
