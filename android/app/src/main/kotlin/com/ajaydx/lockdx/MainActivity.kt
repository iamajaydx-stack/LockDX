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
    private val prefsName = "FlutterSharedPreferences"
    private val screenshotBlockKey = "flutter.screenshot_block_enabled"

    override fun onCreate(savedInstanceState: Bundle?) {
        // Screenshots, screen recording, and Recents previews are ALLOWED by default (false).
        applyFlagSecure(readScreenshotBlockEnabled())
        super.onCreate(savedInstanceState)
        applyFlagSecure(readScreenshotBlockEnabled())
    }

    override fun onResume() {
        super.onResume()
        // Keep FLAG_SECURE synced with user preference (default false = screenshots allowed).
        applyFlagSecure(readScreenshotBlockEnabled())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setScreenshotBlock", "setFlagSecure" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        persistScreenshotBlockEnabled(enabled)
                        applyFlagSecure(enabled)
                        result.success(enabled)
                    }
                    "getScreenshotBlock" -> {
                        result.success(readScreenshotBlockEnabled())
                    }
                    "getFaceAuthCapabilities" -> {
                        result.success(queryFaceAuthCapabilities())
                    }
                    "getAndroidSdkInt" -> {
                        result.success(Build.VERSION.SDK_INT)
                    }
                    "getSigningSha1" -> {
                        result.success(querySigningSha1())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun readScreenshotBlockEnabled(): Boolean {
        val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        return prefs.getBoolean(screenshotBlockKey, false)
    }

    private fun persistScreenshotBlockEnabled(enabled: Boolean) {
        val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(screenshotBlockKey, enabled).apply()
    }

    private fun applyFlagSecure(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun querySigningSha1(): String {
        return try {
            val sigBytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                )
                val signingInfo = info.signingInfo
                val sigs = if (signingInfo?.hasMultipleSigners() == true) {
                    signingInfo.apkContentsSigners
                } else {
                    signingInfo?.signingCertificateHistory
                }
                sigs?.firstOrNull()?.toByteArray()
            } else {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNATURES
                )
                info.signatures?.firstOrNull()?.toByteArray()
            }
            if (sigBytes == null) {
                ""
            } else {
                val md = java.security.MessageDigest.getInstance("SHA-1")
                val digest = md.digest(sigBytes)
                digest.joinToString(":") { b -> "%02X".format(b) }
            }
        } catch (_: Exception) {
            ""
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
