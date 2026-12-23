package com.readvibe.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Resources
import android.os.BatteryManager
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Hardware ergonomics bridge for the reader surface:
 * - per-window screen brightness override with clean restoration on exit,
 * - offline local battery level and charging status queries,
 * - hardware volume-key capture with repeat throttling and full DOWN/UP
 *   consumption so Android's volume overlay never interrupts reading.
 */
class ReaderErgonomicsHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    companion object {
        const val CHANNEL_NAME = "com.readvibe.app/reader_ergonomics"
        private const val MIN_BRIGHTNESS = 0.01f
        private const val MAX_BRIGHTNESS = 1.0f
        private const val VOLUME_KEY_THROTTLE_MS = 180L
        private const val DEFAULT_SYSTEM_BRIGHTNESS_MAX = 255
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val capturedDownKeyCodes = mutableSetOf<Int>()

    @Volatile
    private var disposed = false

    @Volatile
    private var volumeKeyCaptureEnabled = false

    private var brightnessOverridden = false
    private var hasDispatchedVolumeKey = false
    private var lastVolumeDispatchMs = 0L

    init {
        channel.setMethodCallHandler { call, result ->
            if (disposed) {
                result.success(null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "setBrightness" -> {
                    val value = extractBrightnessArg(call.arguments)
                    setWindowBrightness(value)
                    result.success(null)
                }
                "getBrightness" -> {
                    result.success(getEffectiveBrightness())
                }
                "getBatteryStatus" -> {
                    result.success(readBatteryStatus())
                }
                "setVolumeKeyCapture" -> {
                    val enabled = extractBooleanArg(call.arguments, "enabled")
                    setVolumeKeyCapture(enabled)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Called from [MainActivity.dispatchKeyEvent].
     *
     * Consumes both [KeyEvent.ACTION_DOWN] and [KeyEvent.ACTION_UP] for
     * [KeyEvent.KEYCODE_VOLUME_UP] and [KeyEvent.KEYCODE_VOLUME_DOWN] while
     * capture is active so Android's system volume HUD never appears over the
     * book. Key repeats and rapid bounces are throttled to at least
     * [VOLUME_KEY_THROTTLE_MS] ms while still consuming the event.
     */
    fun handleKeyEvent(event: KeyEvent): Boolean {
        if (disposed) return false
        val keyCode = event.keyCode
        val isVolumeKey = keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
            keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
        if (!isVolumeKey) return false

        return when (event.action) {
            KeyEvent.ACTION_DOWN -> {
                if (!volumeKeyCaptureEnabled) return false
                capturedDownKeyCodes.add(keyCode)
                val now = SystemClock.uptimeMillis()
                val withinThrottle = hasDispatchedVolumeKey &&
                    (now - lastVolumeDispatchMs) < VOLUME_KEY_THROTTLE_MS
                if (!withinThrottle) {
                    hasDispatchedVolumeKey = true
                    lastVolumeDispatchMs = now
                    val direction = if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down"
                    emitVolumeKey(direction)
                }
                true
            }
            KeyEvent.ACTION_UP -> {
                val wasCaptured = capturedDownKeyCodes.remove(keyCode)
                volumeKeyCaptureEnabled || wasCaptured
            }
            else -> volumeKeyCaptureEnabled
        }
    }

    private fun setVolumeKeyCapture(enabled: Boolean) {
        volumeKeyCaptureEnabled = enabled
        if (!enabled) {
            hasDispatchedVolumeKey = false
        }
    }

    private fun emitVolumeKey(direction: String) {
        if (disposed) return
        val dispatch = Runnable {
            if (disposed) return@Runnable
            try {
                channel.invokeMethod("onVolumeKey", direction)
            } catch (_: Throwable) {
                // Ignore if the Flutter engine detached mid-key-event.
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            dispatch.run()
        } else {
            activity.runOnUiThread(dispatch)
        }
    }

    private fun setWindowBrightness(value: Double?) {
        if (activity.isDestroyed) return
        val window = activity.window ?: return
        val attrs = window.attributes
        if (value == null || !value.isFinite() || value < 0.0) {
            attrs.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            brightnessOverridden = false
        } else {
            attrs.screenBrightness = value.toFloat().coerceIn(MIN_BRIGHTNESS, MAX_BRIGHTNESS)
            brightnessOverridden = true
        }
        window.attributes = attrs
    }

    private fun getEffectiveBrightness(): Double {
        val windowBrightness = activity.window?.attributes?.screenBrightness
            ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        if (windowBrightness >= 0f && windowBrightness.isFinite()) {
            return windowBrightness.toDouble().coerceIn(0.0, 1.0)
        }
        return readSystemBrightness()
    }

    private fun readSystemBrightness(): Double {
        return try {
            val raw = Settings.System.getInt(
                activity.contentResolver,
                Settings.System.SCREEN_BRIGHTNESS,
            )
            if (raw < 0) return -1.0
            val maxValue = systemBrightnessMax().coerceAtLeast(DEFAULT_SYSTEM_BRIGHTNESS_MAX)
            (raw.toDouble() / maxValue.toDouble()).coerceIn(0.0, 1.0)
        } catch (_: Throwable) {
            -1.0
        }
    }

    private fun systemBrightnessMax(): Int {
        return try {
            val res = Resources.getSystem()
            val id = res.getIdentifier(
                "config_screenBrightnessSettingMaximum",
                "integer",
                "android",
            )
            if (id != 0) res.getInteger(id) else DEFAULT_SYSTEM_BRIGHTNESS_MAX
        } catch (_: Throwable) {
            DEFAULT_SYSTEM_BRIGHTNESS_MAX
        }
    }

    private fun readBatteryStatus(): Map<String, Any> {
        val appContext = activity.applicationContext
        val sticky: Intent? = try {
            appContext.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        } catch (_: Throwable) {
            null
        }
        val batteryManager = appContext.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val propertyCapacity = try {
            batteryManager?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: Int.MIN_VALUE
        } catch (_: Throwable) {
            Int.MIN_VALUE
        }
        val intentCapacity = if (sticky != null) {
            val rawLevel = sticky.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val scale = sticky.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
            if (rawLevel >= 0 && scale > 0) {
                ((rawLevel * 100.0) / scale.toDouble()).toInt().coerceIn(0, 100)
            } else {
                -1
            }
        } else {
            -1
        }
        val level = when {
            propertyCapacity in 1..100 -> propertyCapacity
            intentCapacity in 0..100 -> intentCapacity
            propertyCapacity == 0 -> 0
            else -> 100
        }

        val status = sticky?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val plugged = sticky?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            (status == BatteryManager.BATTERY_STATUS_FULL && plugged != 0) ||
            (status == -1 && (plugged != 0 || batteryManager?.isCharging == true))

        return mapOf(
            "level" to level,
            "charging" to charging,
        )
    }

    private fun extractBrightnessArg(arguments: Any?): Double? {
        return when (arguments) {
            null -> null
            is Number -> arguments.toDouble()
            is Map<*, *> -> (arguments["value"] as? Number)?.toDouble()
            else -> null
        }
    }

    private fun extractBooleanArg(arguments: Any?, key: String): Boolean {
        return when (arguments) {
            is Boolean -> arguments
            is Map<*, *> -> arguments[key] == true
            else -> false
        }
    }

    fun dispose() {
        if (disposed) return
        volumeKeyCaptureEnabled = false
        hasDispatchedVolumeKey = false
        capturedDownKeyCodes.clear()
        if (brightnessOverridden) {
            try {
                setWindowBrightness(null)
            } catch (_: Throwable) {
                // Activity window may already be torn down.
            }
        }
        disposed = true
        channel.setMethodCallHandler(null)
    }
}
