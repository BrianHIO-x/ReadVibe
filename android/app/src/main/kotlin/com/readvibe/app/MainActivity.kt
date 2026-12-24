package com.readvibe.app

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var readerWindow: ReaderWindowHandler? = null
    private var ergonomicsHandler: ReaderErgonomicsHandler? = null
    private var biometricHandler: BiometricHandler? = null
    private var motionHandler: MotionHandler? = null
    private var updateHandler: AppUpdateHandler? = null
    private var bookExporter: BookExportHandler? = null
    private var pdfHandler: PdfChannelHandler? = null
    private var incomingFileHandler: IncomingFileHandler? = null
    private var bookPickerHandler: BookPickerHandler? = null
    private var docExtractorHandler: DocExtractorHandler? = null
    private var systemTextActionHandler: SystemTextActionHandler? = null
    private var storageVaultHandler: StorageVaultHandler? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        disposeHandlers()
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        readerWindow = ReaderWindowHandler(this, messenger)
        ergonomicsHandler = ReaderErgonomicsHandler(this, messenger)
        biometricHandler = BiometricHandler(this, messenger)
        motionHandler = MotionHandler(this, messenger)
        updateHandler = AppUpdateHandler(this, messenger)
        bookExporter = BookExportHandler(this, messenger)
        pdfHandler = PdfChannelHandler(applicationContext, messenger)
        incomingFileHandler = IncomingFileHandler(this, messenger, intent)
        bookPickerHandler = BookPickerHandler(this, messenger)
        docExtractorHandler = DocExtractorHandler(this, messenger)
        systemTextActionHandler = SystemTextActionHandler(this, messenger)
        storageVaultHandler = StorageVaultHandler(this, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        disposeHandlers()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (ergonomicsHandler?.handleKeyEvent(event) == true) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onPause() {
        bookPickerHandler?.onPause()
        bookExporter?.onPause()
        storageVaultHandler?.onPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        bookPickerHandler?.onResume()
        bookExporter?.onResume()
        storageVaultHandler?.onResume()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        incomingFileHandler?.onNewIntent(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (bookPickerHandler?.onActivityResult(requestCode, resultCode, data) == true) return
        if (bookExporter?.onActivityResult(requestCode, resultCode, data) == true) return
        if (storageVaultHandler?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun disposeHandlers() {
        readerWindow?.dispose()
        readerWindow = null
        ergonomicsHandler?.dispose()
        ergonomicsHandler = null
        biometricHandler?.dispose()
        biometricHandler = null
        motionHandler?.dispose()
        motionHandler = null
        updateHandler?.dispose()
        updateHandler = null
        bookExporter?.dispose()
        bookExporter = null
        pdfHandler?.dispose()
        pdfHandler = null
        incomingFileHandler?.dispose()
        incomingFileHandler = null
        bookPickerHandler?.dispose()
        bookPickerHandler = null
        docExtractorHandler?.dispose()
        docExtractorHandler = null
        systemTextActionHandler?.dispose()
        systemTextActionHandler = null
        storageVaultHandler?.dispose()
        storageVaultHandler = null
    }

    override fun onDestroy() {
        disposeHandlers()
        super.onDestroy()
    }
}
