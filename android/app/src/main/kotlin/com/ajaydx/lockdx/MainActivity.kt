package com.ajaydx.lockdx

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.biometric.BiometricManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    private val securityChannel = "com.ajaydx.lockdx/security"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Apply FLAG_SECURE before the first Flutter frame renders (ON by default).
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val blockScreenshots = prefs.getBoolean("flutter.screenshot_block_enabled", true)
        applyFlagSecure(blockScreenshots)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setFlagSecure" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        applyFlagSecure(enabled)
                        result.success(enabled)
                    }
                    "getFaceAuthCapabilities" -> {
                        result.success(queryFaceAuthCapabilities())
                    }
                    "getAndroidSdkInt" -> {
                        result.success(Build.VERSION.SDK_INT)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun applyFlagSecure(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.setFlags(
                    WindowManager.LayoutParams.FLAG_SECURE,
                    WindowManager.LayoutParams.FLAG_SECURE
                )
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    private fun queryFaceAuthCapabilities(): Map<String, Any> {
        val hasFaceFeature = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            packageManager.hasSystemFeature(PackageManager.FEATURE_FACE)
        } else {
            false
        }
        val hasIrisFeature = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            packageManager.hasSystemFeature(PackageManager.FEATURE_IRIS)
        } else {
            false
        }
        val hasFingerprintFeature =
            packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)

        val biometricManager = BiometricManager.from(this)
        val weakStatus = biometricManager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
        val strongStatus = biometricManager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)

        val canAuthWeak = weakStatus == BiometricManager.BIOMETRIC_SUCCESS
        val canAuthStrong = strongStatus == BiometricManager.BIOMETRIC_SUCCESS

        return mapOf(
            "hasFaceFeature" to hasFaceFeature,
            "hasIrisFeature" to hasIrisFeature,
            "hasFingerprintFeature" to hasFingerprintFeature,
            "canAuthenticateWeak" to canAuthWeak,
            "canAuthenticateStrong" to canAuthStrong,
            "weakStatus" to statusLabel(weakStatus),
            "strongStatus" to statusLabel(strongStatus),
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "model" to (Build.MODEL ?: ""),
            "sdkInt" to Build.VERSION.SDK_INT
        )
    }

    private fun statusLabel(code: Int): String {
        return when (code) {
            BiometricManager.BIOMETRIC_SUCCESS -> "success"
            BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE -> "no_hardware"
            BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE -> "hw_unavailable"
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "none_enrolled"
            BiometricManager.BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED -> "security_update_required"
            BiometricManager.BIOMETRIC_ERROR_UNSUPPORTED -> "unsupported"
            BiometricManager.BIOMETRIC_STATUS_UNKNOWN -> "unknown"
            else -> "error_$code"
        }
    }
}
