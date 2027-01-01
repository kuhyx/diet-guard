/// The calorie goal the user last picked -- remembered and synced.
///
/// Stored as one extra field, `goal`, on the synced `profile` record (its
/// own stamp: saving it never counts as editing birth, height or sex), so the
/// sentence "To lose 0.5 kg / week on Moderate eat ..." reads the same on
/// the PC gate and the phone. Each part is validated on read: an unknown
/// direction, unit or activity falls back to that part of [defaultGoal].
///
/// Port of `diet_guard/_body_prefs.py`.
library;

import 'package:diet_guard/services/body_energy.dart';
import 'package:diet_guard/services/goal_wire.dart';
import 'package:diet_guard_app/services/body_service.dart';

export 'package:diet_guard/services/goal_wire.dart';

/// The remembered goal (the default until one is saved).
Goal savedGoal(BodyService body) => goalFromJson(body.profileValue(goalField));

/// Remembers (and syncs) [goal].
Future<void> setGoal(BodyService body, Goal goal) =>
    body.setProfileFields({goalField: goalToJson(goal)});

/// The typed target weight, or null while the default applies.
double? savedTargetKg(BodyService body) =>
    targetFromRaw(body.profileValue(targetField));

/// Remembers (and syncs) a typed target; null clears it to the default.
Future<void> setTargetKg(BodyService body, double? kg) =>
    body.setProfileFields({targetField: kg});
