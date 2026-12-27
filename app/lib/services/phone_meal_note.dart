/// What the phone writes while it estimates a meal itself: a draft note.
///
/// Once the request is withdrawn from the PC, only this app knows the meal. The
/// note is never logged from here: it goes back into the form, and only the
/// user's tap on Log meal saves it. A model's answer is never written here, and
/// never a photo: a photo is not stored anywhere.
library;

import 'dart:async';
import 'dart:convert';

import 'package:diet_guard_app/models/local_time.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/log_entry_lookup.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prefix = 'phone_meal:';

/// A typed meal that nobody has logged yet.
typedef PhoneMealDraft = ({String requestId, String text, int slot});

/// Keeps the typed text of [request]; a photo alone leaves nothing to keep.
Future<void> savePhoneMealNote(ClaudeRelayRequest request) async {
  if (request.text.isEmpty) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(
    '$_prefix${request.requestId}',
    jsonEncode({
      'text': request.text,
      'slot': request.slotMinute,
      'time': isoLocalSeconds(DateTime.now()),
    }),
  );
}

/// Drops the note of [requestId]: the meal is logged, or back with the PC.
Future<void> clearPhoneMealNote(String requestId) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove('$_prefix$requestId');
}

/// Drops every note: the user logged a meal, or sends another one.
Future<void> clearPhoneMealDrafts() async {
  final prefs = await SharedPreferences.getInstance();
  for (final key in prefs.getKeys().toList()) {
    if (key.startsWith(_prefix)) await prefs.remove(key);
  }
}

/// The newest note of today with no entry yet, or null.
///
/// Notes of earlier days are dropped, and so are those the log already has
/// (the PC's, or one the user undid).
Future<PhoneMealDraft?> phoneMealDraft() async {
  final prefs = await SharedPreferences.getInstance();
  final keys = [
    for (final key in prefs.getKeys())
      if (key.startsWith(_prefix)) key,
  ]..sort(); // request ids are ULIDs: the newest is last
  if (keys.isEmpty) return null;
  final logged = await LogStorageService.instance.allEntryIds();
  final today = localDateKey(DateTime.now());
  PhoneMealDraft? draft;
  for (final key in keys) {
    final note = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
    final rid = key.substring(_prefix.length);
    if (!(note['time'] as String).startsWith(today) ||
        logged.contains(claudeEntryId(rid))) {
      await prefs.remove(key);
      continue;
    }
    draft = (
      requestId: rid,
      text: note['text'] as String,
      slot: note['slot'] as int,
    );
  }
  return draft;
}

/// At the start: the phone may still run what the last process asked, so each
/// run is taken back. Logs nothing.
Future<void> recoverPhoneMealNotes() async {
  final prefs = await SharedPreferences.getInstance();
  for (final key in prefs.getKeys()) {
    if (!key.startsWith(_prefix)) continue;
    // Not awaited: the start must not wait for claude-phone, or need it.
    unawaited(
      PhoneClaude.instance
          .cancel(key.substring(_prefix.length))
          .catchError((Object _) => false),
    );
  }
  await phoneMealDraft();
}
