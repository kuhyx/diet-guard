/// The meal in the form that only the user's tap logs: the phone's estimate,
/// or a text that came back after the phone took it.
///
/// Its own file because `log_meal_claude_mixin.dart` is at the 250-line cap.
library;

import 'dart:async';

import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/screens/log_meal_due_mixin.dart';
import 'package:diet_guard_app/screens/log_meal_sync_mixin.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/phone_meal_hints.dart';
import 'package:diet_guard_app/services/phone_meal_note.dart';
import 'package:diet_guard_app/widgets/logged_meal_row.dart';
import 'package:diet_guard_app/widgets/macro_input_row.dart';
import 'package:material_ui/material_ui.dart';

/// The unlogged meal of the log screen's state.
mixin LogMealDraftMixin<T extends StatefulWidget>
    on LogMealSyncMixin<T>, LogMealDueMixin<T> {
  /// The relay this screen sends through. Supplied by the screen.
  ClaudeRelayClient get relay;

  /// The food field. Supplied by the screen.
  TextEditingController get claudeDesc;

  /// The macro fields. Supplied by the screen.
  MacroControllers get claudeMacros;

  /// What can be done about a wait or a failure, under the buttons.
  String? claudeHint;

  /// The last send with no entry yet: the same meal sent again keeps its id,
  /// so it cannot be logged twice.
  ClaudeRelayRequest? unsettled;

  /// The phone's estimate now in the form, not logged, and the form's numbers
  /// as it filled them.
  ({ClaudeRelayEstimated meal, String filled})? estimate;

  /// The request id of a text that came back into the form.
  String? draftId;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDraft());
  }

  /// Puts back a meal that the phone took and nobody logged.
  Future<void> _restoreDraft() async {
    final draft = await phoneMealDraft();
    if (!mounted || draft == null || claudeDesc.text.isNotEmpty) return;
    draftId = draft.requestId;
    unsettled = ClaudeRelayRequest(
      requestId: draft.requestId,
      slotMinute: draft.slot,
      text: draft.text,
    );
    claudeDesc.text = draft.text;
    setState(() {
      pickedSlot = draft.slot;
      claudeHint = kDraftHint;
    });
  }

  /// The macro fields as one string, to tell an edit.
  String formNumbers() => [
    claudeMacros.kcal,
    claudeMacros.protein,
    claudeMacros.carbs,
    claudeMacros.fat,
    claudeMacros.perGrams,
    claudeMacros.grams,
  ].map((c) => c.text).join('|');

  /// The user's tap on Log meal. A phone estimate left as it was filled in is
  /// logged with its source and parts; either way under its request's id.
  Future<LoggedMeal> logConfirmed(
    String desc,
    Nutrition nutrition, {
    required int? slot,
    DateTime? when,
  }) async {
    final shown = estimate;
    final draft = draftId;
    estimate = null;
    draftId = null;
    claudeHint = null;
    final kept = shown != null && shown.filled == formNumbers();
    final rid = shown?.meal.requestId ?? draft;
    // The user's own log takes the place of every note.
    await clearPhoneMealDrafts();
    if (draft != null) unawaited(relay.cancel(draft));
    final entry = await LogStorageService.instance.logMeal(
      desc,
      kept ? shown.meal.nutrition : nutrition,
      id: rid == null ? null : claudeEntryId(rid),
      components: kept ? shown.meal.components : null,
      slotMinute: slot,
      when: when,
    );
    return shown == null
        ? LoggedMeal(entry, LoggedOrigin.local)
        : LoggedMeal(entry, LoggedOrigin.claude, by: shown.meal.by);
  }
}
