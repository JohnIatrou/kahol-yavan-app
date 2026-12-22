package com.chagil.kahol_yavan_radio_app

import android.content.pm.PackageManager
import android.os.Bundle
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // On a TV the player is the screen: keep it on instead of letting the screensaver take over.
        if (packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The app's private folder for downloaded episodes, without going through another plugin.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kahol/storage").setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(applicationContext.filesDir.absolutePath)
                else -> result.notImplemented()
            }
        }
    }
}
