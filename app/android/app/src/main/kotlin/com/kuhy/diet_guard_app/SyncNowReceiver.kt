package com.kuhy.diet_guard_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import dev.fluttercommunity.workmanager.BackgroundWorker

/**
 * Syncs now, in the background, with nothing on screen:
 * `adb shell am broadcast -n com.kuhy.diet_guard_app/.SyncNowReceiver`.
 *
 * The manifest asks the sender for DUMP, which the adb shell has and other
 * apps cannot get. Runs the same Dart task as the push after a logged meal
 * (`syncPushTaskName` in background_sync_service.dart), under its own name so
 * it never replaces a queued push.
 */
class SyncNowReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
            .setInputData(
                Data.Builder().putString(BackgroundWorker.DART_TASK_KEY, SYNC_TASK).build(),
            )
            .setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
            )
        // Before Android 12 expedited work needs a notification; plain work will do there.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
        }
        WorkManager.getInstance(context)
            .enqueueUniqueWork(WORK_NAME, ExistingWorkPolicy.REPLACE, request.build())
    }

    private companion object {
        const val SYNC_TASK = "diet_guard.sync_push"
        const val WORK_NAME = "diet_guard.sync_now"
    }
}
