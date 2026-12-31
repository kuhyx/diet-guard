package com.kuhy.diet_guard_app

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The launcher shortcut (res/xml/shortcuts.xml) and [CaptureTileService] send this. */
const val ACTION_CAPTURE = "com.kuhy.diet_guard_app.CAPTURE"

// FlutterFragmentActivity, not FlutterActivity: the `health` plugin requests
// Health Connect permissions through registerForActivityResult, which needs a
// ComponentActivity (see the plugin README, "Android 14").
class MainActivity : FlutterFragmentActivity() {
    private var capture: MethodChannel? = null
    private var launchedForCapture = false

    // Opened from the launcher, so no camera is about to cover the screen.
    private var plainOpen = false

    /** image_picker starts the camera here (Camera.kt). */
    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) =
        super.startActivityForResult(Camera.aim(intent, packageManager), requestCode, options)

    override fun onCreate(savedInstanceState: Bundle?) {
        // A restored activity gets its old intent back; that tap is answered.
        launchedForCapture = savedInstanceState == null && wantsCapture(intent)
        plainOpen = intent?.action == Intent.ACTION_MAIN
        super.onCreate(savedInstanceState)
    }

    override fun onResume() {
        super.onResume()
        if (plainOpen) offerCaptureTile(this)
    }

    // The Dart end is lib/services/capture_requests.dart.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "diet_guard/capture")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "takeLaunch") {
                result.success(launchedForCapture)
                launchedForCapture = false
            } else {
                result.notImplemented()
            }
        }
        capture = channel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        plainOpen = intent.action == Intent.ACTION_MAIN
        if (wantsCapture(intent)) capture?.invokeMethod("capture", null)
    }

    // Opening the app from the recents list sends its first intent again.
    private fun wantsCapture(intent: Intent?): Boolean =
        intent?.action == ACTION_CAPTURE &&
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0
}
