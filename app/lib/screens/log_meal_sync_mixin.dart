import 'dart:async';
import 'dart:developer';

import 'package:diet_guard/models/day_log.dart';
import 'package:diet_guard/site_app.dart';
import 'package:diet_guard_app/services/background_tasks.dart';
import 'package:diet_guard_app/services/due_slot_check.dart';
import 'package:diet_guard_app/services/firebase_client.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/github_client_factory.dart';
import 'package:diet_guard_app/services/health_steps.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/services/sync_attempt.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:diet_guard_app/services/sync_service.dart';
import 'package:diet_guard_app/services/sync_settings.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// Background-sync and lifecycle behaviour for [LogMealScreen]'s state.
///
/// Split out of `log_meal_screen.dart` for the repo's 250-line cap. It is a
/// mixin rather than a helper class because the behaviour is inseparable from
/// the State it drives: it observes the widget lifecycle, calls `setState`,
/// and reads `mounted`. The screen's own fields stay declared on the State and
/// are reached here through the abstract members below, so the split moves
/// behaviour without moving ownership of the widget's state.
mixin LogMealSyncMixin<T extends StatefulWidget> on State<T>
    implements WidgetsBindingObserver {
  /// Single-flight guard so a launch sync and a lifecycle sync never overlap.
  bool autoSyncing = false;

  /// Latest sync health, driving the "not syncing" warning. Null until read.
  SyncHealthStatus? syncHealth;

  /// The slots that already carry a logged meal today.
  Set<int> loggedSlots = {};

  /// The screen's injected HTTP client, or null to use the default.
  ///
  /// Declared abstract so the mixin stays independent of the widget's own
  /// field: `widget` is typed `T` here, so `widget.httpClient` would not
  /// resolve. The State supplies it.
  http.Client? get syncHttpClient;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pull on resume (catch up on what another device logged while this one
    // was backgrounded) and push on pause (keep the remote near-current).
    final isResumeOrPause =
        state == AppLifecycleState.resumed || state == AppLifecycleState.paused;
    if (isResumeOrPause) {
      unawaited(autoSync());
    }
  }

  /// Best-effort background sync: silent, skips when unconfigured, and never
  /// overlaps itself. Failures are swallowed -- the Settings screen's manual
  /// "Sync now" is where errors get surfaced. The try wraps even loading
  /// [SyncSettings] itself: under `flutter test`, the shared_preferences and
  /// secure-storage platform channels are unmocked by default and throw
  /// [MissingPluginException], which must degrade exactly like "offline"
  /// rather than crash every screen that mounts this widget.
  ///
  /// [refreshSlots] only runs after an actual sync (not on the unconfigured
  /// path, which every existing screen test takes): a fire-and-forget tail
  /// await here can resolve after a *later* test's `tearDown` has already
  /// reset [LogStorageService]'s singleton -- `mounted` alone doesn't bound
  /// that, since widget disposal between tests isn't synchronized with a
  /// still-pending Future from an earlier one.
  Future<void> autoSync() async {
    if (siteApp || autoSyncing) return;
    autoSyncing = true;
    bool? landed; // null until the sync itself ran
    try {
      final settings = await SyncSettings.load();
      // Either backend counts. `isConfigured` means "has a GitHub token", so
      // gating on it alone silently skips every sync on a device connected
      // only to Firebase -- and once the mirror is retired that is every
      // device. Same fix workout_app's push() already carries.
      if (!settings.isConfigured && await openFirebase() == null) {
        // Never a silent return: an unconfigured device looked exactly like a
        // healthy one with nothing to send, which is how meals sat unpublished
        // for days. Recorded so the warning can say so.
        log(
          'diet_guard auto-sync: no backend configured; nothing to push',
          level: 900,
        );
        await SyncHealth.recordUnconfigured();
        if (mounted) await refreshSyncHealth();
        return;
      }
      final client = createGitHubClient(settings, httpClient: syncHttpClient);
      try {
        // The client outlives attemptSync: it may re-run the tick once.
        landed = await attemptSync(() async {
          // Foreground only (this mixin is UI), and never prompts: fresh
          // Health Connect steps ride along in this tick's body.json.
          await refreshSteps();
          await runSync(await syncBackend(client));
        });
      } finally {
        client.close();
      }
      if (!mounted) return;
      // Outside attemptSync: a refresh error is no sync failure.
      if (landed) await refreshSlots();
      await refreshSyncHealth();
    } on Object catch (error, stackTrace) {
      // Best-effort, but never silent: this swallowed the reason a desktop
      // install could not publish at all, which looked identical to "nothing
      // to sync". Offline and unmocked-platform-channel-under-test both land
      // here too, so it stays non-fatal -- it just says why now.
      log(
        'diet_guard auto-sync failed',
        level: 1000,
        error: error,
        stackTrace: stackTrace,
      );
      // attemptSync already recorded the sync's own outcome; only a failure
      // before it (loading settings) is one here.
      if (landed == null) await SyncHealth.recordFailure();
      if (mounted) await refreshSyncHealth();
    } finally {
      autoSyncing = false;
    }
  }

  /// A sync the user asked for: waits for one already running, then runs its
  /// own, so it always sees what the peers have now.
  Future<void> syncNow() async {
    while (autoSyncing) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await autoSync();
  }

  /// Re-reads sync health so the warning reflects the tick that just ran.
  Future<void> refreshSyncHealth() async {
    if (siteApp) return;
    final status = await SyncHealth.read();
    if (!mounted) return;
    setState(() => syncHealth = status);
  }

  /// Queues the platform's offline push backstop so a meal logged while
  /// offline still uploads on reconnect. The in-process [autoSync] covers
  /// the online case; this is the backstop (a no-op on web, which has no
  /// out-of-page scheduler -- see background_tasks.dart).
  // coverage:ignore-start
  /// Schedules the WorkManager backstop that syncs when the app is closed.
  Future<void> enqueueSyncBackstopTask() => enqueueSyncBackstop();

  // coverage:ignore-end

  /// Everything that must follow a write to the food log, shared by the
  /// manual submit and "Fill all" so a batch fill publishes exactly like a
  /// typed meal. Call it once per batch, not per entry: [autoSync] is
  /// single-flight, so a second call while the first is in flight is dropped
  /// and the later entries would wait for the next tick.
  ///
  /// Returns the log as read after the write.
  Future<DayLog> publishAfterLog() async {
    final log = await LogStorageService.instance.readLog();
    await FoodBankService.instance.rebuildAndPersist(log);
    // Push the new meal now instead of waiting for the next lifecycle event,
    // so the PC gate can see it in seconds. Fire-and-forget and best-effort:
    // autoSync is single-flight and swallows offline/transient failures.
    unawaited(autoSync());
    // Offline backstop: if the push above fails (no connectivity), a
    // connectivity-gated WorkManager task uploads the meal on reconnect.
    if (!siteApp) unawaited(enqueueSyncBackstopTask());
    // Clears a reminder the meal just logged has now satisfied; without it a
    // notification already on screen survives up to 15 min and reads as a
    // false alarm. `pullWhenDue: false` because `autoSync` above already owns
    // the network for this submit.
    await checkAndNotify(pullWhenDue: false);
    return log;
  }

  /// Re-reads which meal slots are already logged today.
  Future<void> refreshSlots() async {
    final logged = await LogStorageService.instance.loggedSlotsToday();
    if (!mounted) return;
    setState(() => loggedSlots = logged);
  }

  /// Re-derives the due slots after the settings screen pops.
  ///
  /// The meal-schedule editor lives in settings, and which slots are due (and
  /// so whether the screen is in due mode) reads `MealScheduleService.current`
  /// at refresh time. Found on the phone: without this the settings preview
  /// and the overdue reminder both updated while the screen behind them kept
  /// the old checkpoints until the app was restarted.
  Future<void> onScheduleMayHaveChanged() => refreshSlots();
}
