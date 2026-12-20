/// The meal plans' part of a sync tick.
///
/// Its own file because `sync_service.dart` is near the repo's 250-line cap.
/// Pulls peers' `meal_plans.json`, merges last-writer-wins per plan id,
/// stores the result and pushes. Mirrors `diet_guard/_sync_meal_plans.py`.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/services/sync_device_id.dart';
import 'package:diet_guard_app/services/sync_merge_meal_plans.dart';

/// Runs the meal-plans sync against [client], under [devicesDir].
///
/// No-ops when [MealPlanService] is uninitialised (a widget test, or an
/// isolate that never loaded it), so it can neither publish nor clobber.
Future<void> syncMealPlans(
  RemoteStore client, {
  required String devicesDir,
}) async {
  if (!MealPlanService.isInitialized) return;
  final merged = await syncLog(
    client: client,
    deviceId: currentSyncDeviceId,
    legacyDeviceId: legacySyncDeviceId,
    pathPrefix: devicesDir,
    revsPath: syncRevsDir,
    localLog: mealPlansToLog(MealPlanService.instance.plans),
    encode: encodeMealPlansForPush,
    decode: parseRemoteMealPlans,
    filename: MealPlanService.documentName,
    commitMessage: 'diet_guard_app sync',
  );
  await MealPlanService.instance.applyMerged(logToMealPlans(merged));
}
