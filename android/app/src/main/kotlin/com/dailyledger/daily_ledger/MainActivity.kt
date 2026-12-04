package com.dailyledger.daily_ledger

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterFragmentActivity() {
    private var ocr: ChineseOcrHandler? = null
    private var shares: ImageShareHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ocr = ChineseOcrHandler(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wangwang_wallet/chinese_ocr")
            .setMethodCallHandler(ocr)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wangwang_wallet/cloud_session")
            .setMethodCallHandler(CloudSessionStore(this))
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val preferences = getSharedPreferences("wallet_preferences", MODE_PRIVATE)
        MethodChannel(messenger, "wangwang_wallet/preferences",
            StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readAccountBreakdown" ->
                        result.success(preferences.getBoolean("account_breakdown", false))
                    "writeAccountBreakdown" -> {
                        val enabled = call.arguments as? Boolean
                        if (enabled != null && preferences.edit().putBoolean("account_breakdown", enabled).commit()) {
                            result.success(null)
                        } else {
                            result.error("preferences", "设置未保存，请重试", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(messenger, "wangwang_wallet/recycle_biometrics")
            .setMethodCallHandler(RecycleBiometricHandler(this, preferences))
        MethodChannel(messenger, "wangwang_wallet/android_update",
            StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler(AndroidUpdateHandler(this))
        shares = ImageShareHandler(this, flutterEngine.dartExecutor.binaryMessenger)
        shares?.receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        shares?.receive(intent)
    }

    override fun onDestroy() {
        ocr?.close()
        ocr = null
        shares?.close()
        shares = null
        super.onDestroy()
    }
}
