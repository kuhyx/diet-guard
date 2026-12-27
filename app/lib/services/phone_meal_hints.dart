/// What stands in the way of an estimate on the phone, and what to do.
library;

import 'dart:async';

import 'package:phone_claude/phone_claude.dart';

/// The PC may still run the request, and it cannot be withdrawn now.
const kPcMayHaveIt = 'pc_may_have_it';

/// Claude on the phone answered, and it was not a meal.
const kNoFood = 'no_food';

/// The small model's answer broke the checks.
const kBadAnswer = 'bad_answer';

/// A photo, and Claude on the phone is not logged in.
const kPhotoNotLoggedIn = 'photo_not_logged_in';

/// A photo, and Claude on the phone is not set up.
const kPhotoNotSetUp = 'photo_not_set_up';

/// Under a text that came back into the form.
const kDraftHint =
    'This meal is not logged yet. Check it, then tap Log meal or Ask Claude.';

/// Why the phone cannot estimate a meal now, or null when it can.
Future<String?> phoneObstacle({required bool photo}) async {
  final PhoneStatus status;
  try {
    status = await PhoneClaude.instance.status().timeout(
      const Duration(seconds: 3),
    );
  } on PhoneClaudeException catch (error) {
    return error.code;
  } on TimeoutException {
    return PhoneClaudeException.timeout;
  }
  if (status.canAnswer(photo ? PhoneEngine.claude : PhoneEngine.auto)) {
    return null;
  }
  if (photo && status.local == 'ready') {
    // Claude could read the photo: name what is in its way too.
    return switch (status.claude) {
      'not_logged_in' => kPhotoNotLoggedIn,
      'not_set_up' => kPhotoNotSetUp,
      _ => 'no_vision',
    };
  }
  return status.online ? status.claude : 'offline';
}

/// The line for the screen, or null when there is nothing to do about [code].
String? phoneHint(String code) => switch (code) {
  'not_logged_in' =>
    'To get an estimate without the PC, open the Claude app '
        'on this phone and log in.',
  'not_set_up' =>
    'To get an estimate without the PC, open the Claude app on '
        'this phone and finish its setup.',
  'limit' =>
    'Claude is at its usage limit, and the small model is not on '
        'this phone yet. It downloads on Wi-Fi.',
  'offline' =>
    'The phone is offline, and the small model is not on it yet. '
        'It downloads on Wi-Fi.',
  'no_local_model' =>
    'The small model is not on this phone yet. It downloads '
        'on Wi-Fi.',
  'no_vision' =>
    'The small model on the phone cannot see photos. Remove the '
        'photo and type what you ate.',
  kPhotoNotLoggedIn =>
    'To read the photo without the PC, open the Claude app on this phone '
        'and log in. Or remove the photo and type what you ate.',
  kPhotoNotSetUp =>
    'To read the photo without the PC, open the Claude app on this phone '
        'and finish its setup. Or remove the photo and type what you ate.',
  'busy_update' =>
    'The Claude app on this phone is updating. Try again in a minute.',
  'not_allowed' =>
    'The Claude app on this phone does not accept this app. Update both.',
  'bad_request' =>
    'The Claude app on this phone could not read the request. Update both.',
  'timeout' ||
  'model_error' ||
  'disconnected' => 'The phone gave no estimate this time.',
  kBadAnswer => 'The small model gave numbers that cannot be right.',
  kNoFood => 'Claude found no food in this. Type what you ate.',
  kPcMayHaveIt =>
    'The PC may already have this meal. Try again when the '
        'phone is online.',
  _ => null,
};

/// The line under an estimate that waits for the user's check.
String estimateHint(AnsweredBy by) => by == AnsweredBy.phoneModel
    ? 'The small model on this phone guessed this; it is less sure. Check it, '
          'then tap Log meal. Nothing is saved yet.'
    : 'Claude on this phone estimated this. Check it, then tap Log meal. '
          'Nothing is saved yet.';
