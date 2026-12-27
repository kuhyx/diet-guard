package com.kuhy.diet_guard_app

import android.Manifest
import android.app.Activity
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build

private const val PREFS = "capture_tile"
private const val ANSWERED = "answered"

/**
 * Lets Android ask once to add [CaptureTileService] to the quick settings, so
 * that nobody has to look for it in their editor.
 *
 * Waits for the notification permission: its dialog comes first on a new phone.
 */
fun offerCaptureTile(activity: Activity) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
    val prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    if (prefs.getBoolean(ANSWERED, false)) return
    val notifies = activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
    if (notifies != PackageManager.PERMISSION_GRANTED) return
    activity.getSystemService(StatusBarManager::class.java).requestAddTileService(
        ComponentName(activity, CaptureTileService::class.java),
        "DietGuard", // the label in the manifest
        Icon.createWithResource(activity, R.drawable.ic_capture),
        activity.mainExecutor,
    ) { result ->
        // Any other result is an error, not an answer: the next open asks again.
        if (result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED ||
            result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED ||
            result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED
        ) {
            prefs.edit().putBoolean(ANSWERED, true).apply()
        }
    }
}
