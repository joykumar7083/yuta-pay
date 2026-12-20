package com.yuta.yuta_pay

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yuta_pay/native")
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(SmsStore.PREFS, MODE_PRIVATE)
                when (call.method) {
                    "getConfig" -> result.success(mapOf(
                        "endpoint" to prefs.getString("endpoint", "").orEmpty(),
                        "token" to prefs.getString("token", "").orEmpty(),
                        "monitoring" to prefs.getBoolean("monitoring", false)
                    ))
                    "setConfig" -> {
                        val monitoring = call.argument<Boolean>("monitoring") ?: false
                        prefs.edit()
                            .putString("endpoint", call.argument<String>("endpoint").orEmpty())
                            .putString("token", call.argument<String>("token").orEmpty())
                            .putBoolean("monitoring", monitoring)
                            .apply()
                        if (monitoring) { SmsSync.scheduleRetry(this); SmsSync.syncAsync(this) }
                        else SmsSync.cancelRetry(this)
                        result.success(true)
                    }
                    "requestSmsPermission" -> {
                        val perms = mutableListOf(Manifest.permission.RECEIVE_SMS, Manifest.permission.READ_SMS)
                        if (Build.VERSION.SDK_INT >= 33) perms.add(Manifest.permission.POST_NOTIFICATIONS)
                        val missing = perms.filter {
                            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
                        }
                        if (missing.isEmpty()) result.success(true)
                        else {
                            pendingResult = result
                            ActivityCompat.requestPermissions(this, missing.toTypedArray(), 7412)
                        }
                    }
                    "syncNow" -> { SmsSync.syncAsync(this); result.success(true) }
                    "records" -> result.success(SmsStore(this).records())
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7412) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingResult?.success(granted)
            pendingResult = null
        }
    }
}
