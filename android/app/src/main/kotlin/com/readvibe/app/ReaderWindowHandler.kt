package com.readvibe.app

import android.app.Activity
import android.content.pm.ActivityInfo
import android.os.Build
import android.view.WindowManager
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** System bars, physical cutouts, and bedtime orientation locks independent of the page grid. */
class ReaderWindowHandler(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.readvibe.app/reader_window")
    private var orientationOverridden = false

    init {
        val window = activity.window
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setChrome" -> {
                    WindowCompat.setDecorFitsSystemWindows(window, false)
                    WindowCompat.getInsetsController(window, window.decorView).apply {
                        systemBarsBehavior =
                            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                        show(WindowInsetsCompat.Type.navigationBars())
                        if (call.argument<Boolean>("visible") != false) {
                            show(WindowInsetsCompat.Type.statusBars())
                        } else {
                            hide(WindowInsetsCompat.Type.statusBars())
                        }
                    }
                    result.success(null)
                }
                "setSecure" -> {
                    if (call.argument<Boolean>("enabled") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                "setKeepScreenOn" -> {
                    if (call.argument<Boolean>("enabled") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "setOrientationLock" -> {
                    val mode = when (val args = call.arguments) {
                        is String -> args
                        else -> call.argument<String>("mode")
                    }
                    applyOrientationLock(mode)
                    result.success(null)
                }
                "metrics" -> {
                    val insets = ViewCompat.getRootWindowInsets(window.decorView)
                    if (insets == null) {
                        result.success(null)
                    } else {
                        val density = activity.resources.displayMetrics.density.toDouble()
                        val cutout = insets.getInsets(WindowInsetsCompat.Type.displayCutout())
                        val bars = insets.getInsetsIgnoringVisibility(WindowInsetsCompat.Type.systemBars())
                        result.success(mapOf(
                            "cutout" to listOf(cutout.left, cutout.top, cutout.right, cutout.bottom).map { it / density },
                            "bars" to listOf(bars.left, bars.top, bars.right, bars.bottom).map { it / density },
                        ))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun applyOrientationLock(mode: String?) {
        if (activity.isDestroyed) return
        val requested = when (mode) {
            "portrait" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            "landscape" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
        orientationOverridden = requested != ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        if (activity.requestedOrientation != requested) {
            try {
                activity.requestedOrientation = requested
            } catch (_: Throwable) {
                // Ignore if the host window rejects orientation changes during teardown.
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        val shouldRestore = orientationOverridden ||
            activity.requestedOrientation != ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        orientationOverridden = false
        if (shouldRestore && !activity.isDestroyed) {
            try {
                activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            } catch (_: Throwable) {
                // Activity may already be tearing down.
            }
        }
    }
}
