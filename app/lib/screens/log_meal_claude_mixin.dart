/// The sparkle button: send the typed text and/or photo to Claude.
///
/// Its own file because `log_meal_screen.dart` is at the repo's 250-line
/// ceiling. The transport is behind [ClaudeRelayClient]; this only drives the
/// button's states and shows the meal Claude logged.
///
/// The photo lives in [photo] for one send and nowhere else.
library;

import 'dart:async';

import 'package:diet_guard_app/screens/log_meal_draft_mixin.dart';
import 'package:diet_guard_app/screens/log_meal_due_mixin.dart';
import 'package:diet_guard_app/screens/log_meal_future_mixin.dart';
import 'package:diet_guard_app/screens/log_meal_logged_mixin.dart';
import 'package:diet_guard_app/screens/log_meal_sync_mixin.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/log_entry_lookup.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/meal_photo_source.dart';
import 'package:diet_guard_app/services/phone_meal_hints.dart';
import 'package:diet_guard_app/services/phone_meal_note.dart';
import 'package:diet_guard_app/widgets/logged_meal_row.dart';
import 'package:diet_guard_app/widgets/meal_action_row.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Photo attach and the Claude send, for the log screen's state.
mixin LogMealClaudeMixin<T extends StatefulWidget>
    on
        LogMealSyncMixin<T>,
        LogMealDueMixin<T>,
        LogMealLoggedMixin<T>,
        LogMealFutureMixin<T>,
        LogMealDraftMixin<T> {
  /// Where photos come from. Supplied by the screen.
  MealPhotoSource get photoSource;

  /// The sparkle button's state.
  ClaudeButtonState claudeState = ClaudeButtonState.idle;

  /// The attached photo's JPEG bytes, or null. Never stored or synced.
  Uint8List? photo;

  StreamSubscription<ClaudeRelayEvent>? _relaySub;

  bool _warmed = false;

  /// Opens the relay's session and key once there is something to send, so
  /// the tap itself is only the seal and the PUT. Once per screen and per
  /// send, so a locked or offline phone does not retry on every keystroke.
  void warmClaude() {
    if (_warmed || !canSend) return;
    _warmed = true;
    unawaited(relay.warmUp());
  }

  /// Whether there is something to send (a description or a photo).
  bool get canSend =>
      futureDate == null &&
      (claudeDesc.text.trim().isNotEmpty || photo != null);

  /// Attaches a photo from [origin]; backing out keeps the current one.
  ///
  /// Returns whether a new photo was attached.
  Future<bool> attachPhoto(PhotoOrigin origin) async {
    final bytes = await photoSource.pick(origin);
    if (!mounted || bytes == null) return false;
    setState(() => photo = bytes);
    warmClaude();
    return true;
  }

  /// Drops the attached photo.
  void removePhoto() => setState(() => photo = null);

  /// Sends the form to Claude and follows the request's events.
  void sendToClaude() {
    if (!canSend) return;
    final text = claudeDesc.text.trim();
    final last = unsettled;
    final same =
        last != null && last.text == text && listEquals(last.photoJpeg, photo);
    final request = ClaudeRelayRequest(
      requestId: same ? last.requestId : newRequestId(),
      slotMinute: targetSlot,
      mode: dueMode ? ClaudeRelayMode.due : ClaudeRelayMode.normal,
      text: text,
      photoJpeg: photo,
    );
    final dropped = _relaySub?.cancel();
    if (last != null && !same) {
      // Another meal took its place: take the old one back if still possible.
      unawaited(_drop(dropped, last.requestId));
    }
    if (!same) unawaited(clearPhoneMealDrafts());
    draftId = null;
    unsettled = request;
    estimate = null;
    _warmed = false;
    setState(() {
      claudeState = ClaudeButtonState.sending;
      claudeHint = null;
    });
    _relaySub = relay.send(request).listen((e) => unawaited(_onEvent(e)));
  }

  Future<void> _drop(Future<void>? unheard, String rid) async {
    await unheard;
    await relay.cancel(rid);
  }

  Future<void> _onEvent(ClaudeRelayEvent event) async {
    if (!mounted) return;
    switch (event) {
      case ClaudeRelaySent():
        // Stored on the relay: the spinner stops, Claude runs on the PC.
        setState(() => claudeState = ClaudeButtonState.working);
      case ClaudeRelayQueued(:final hint):
        setState(() {
          claudeState = ClaudeButtonState.queued;
          claudeHint = hint;
        });
      case ClaudeRelayLocked():
        setState(() => claudeState = ClaudeButtonState.locked);
      case ClaudeRelayFailed(:final hint):
        setState(() {
          claudeState = ClaudeButtonState.error;
          claudeHint = hint;
        });
      case ClaudeRelayEstimated():
        unsettled = null;
        claudeDesc.text = event.desc;
        claudeMacros.fillFrom(event.nutrition);
        estimate = (meal: event, filled: formNumbers());
        setState(() {
          claudeState = ClaudeButtonState.idle;
          claudeHint = estimateHint(event.by);
          photo = null;
        });
      case ClaudeRelayLogged(:final entry):
        unsettled = null;
        // The worker logged it under the request id; the sync would deliver
        // the same record, so this only shows it now and never doubles it.
        final stored = await LogStorageService.instance.addIfAbsent(entry);
        if (!mounted) return;
        claudeDesc.clear();
        claudeMacros.clear();
        setState(() {
          claudeState = ClaudeButtonState.idle;
          photo = null;
        });
        showLogged([LoggedMeal(stored, LoggedOrigin.claude)]);
        await publishAfterLog();
        await refreshSlots();
    }
  }

  /// Withdraws a request that is still in flight or queued, because the user
  /// just logged the meal here instead.
  ///
  /// Unclaimed: the node is deleted and the stream dropped. Already claimed
  /// (the PC is mid-estimate): the meal will be logged, so the stream stays
  /// open and its row shows with an undo rather than the entry turning up
  /// unseen after the next sync. That race is accepted, see
  /// `docs/DOCS-claude-relay.md`.
  Future<void> withdrawClaude() async {
    final rid = unsettled?.requestId;
    final waiting = claudeInFlight || claudeState == ClaudeButtonState.error;
    if (rid == null || !waiting) return;
    // The meal is logged: whatever is sent next is another one.
    unsettled = null;
    if (await relay.cancel(rid)) await _relaySub?.cancel();
  }

  /// Whether a request is on its way to Claude or being worked on.
  bool get claudeInFlight =>
      claudeState == ClaudeButtonState.sending ||
      claudeState == ClaudeButtonState.working ||
      claudeState == ClaudeButtonState.queued;

  /// Cancels the event subscription; call from `dispose`. A request still
  /// queued on the PC reaches this phone through sync instead.
  void disposeClaude() => unawaited(_relaySub?.cancel());
}
