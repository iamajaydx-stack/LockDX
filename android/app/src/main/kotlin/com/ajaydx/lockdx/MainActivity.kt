package com.ajaydx.lockdx

import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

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
                    "getAndroidSdkInt" -> {
                        result.success(Build.VERSION.SDK_INT)
                    }
                    "getSigningSha1" -> {
                        result.success(querySigningSha1())
                    }
                    "saveToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "sourcePath and fileName are required", null)
                            return@setMethodCallHandler
                        }
                        saveToPublicDownloadsAsync(sourcePath, fileName, mimeType, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun saveToPublicDownloadsAsync(
        sourcePath: String,
        requestedName: String,
        mimeType: String,
        result: MethodChannel.Result
    ) {
        Thread {
            try {
                val srcFile = File(sourcePath)
                if (!srcFile.exists() || !srcFile.isFile) {
                    runOnUiThread {
                        result.error("NOT_FOUND", "Source file not found.", null)
                    }
                    return@Thread
                }

                val safeName = requestedName.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim()
                    .ifEmpty { srcFile.name }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val resolver = contentResolver
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                        put(MediaStore.Downloads.MIME_TYPE, mimeType)
                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                        put(MediaStore.Downloads.IS_PENDING, 1)
                    }
                    val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("MediaStore returned null URI")
                    try {
                        resolver.openOutputStream(uri)?.use { out ->
                            FileInputStream(srcFile).use { input ->
                                input.copyTo(out, bufferSize = 64 * 1024)
                            }
                        } ?: throw IllegalStateException("Could not open Downloads output stream")
                        val finalizeValues = ContentValues().apply {
                            put(MediaStore.Downloads.IS_PENDING, 0)
                        }
                        resolver.update(uri, finalizeValues, null, null)
                        runOnUiThread {
                            result.success(
                                mapOf(
                                    "uri" to uri.toString(),
                                    "path" to "",
                                    "displayName" to safeName
                                )
                            )
                        }
                    } catch (e: Exception) {
                        resolver.delete(uri, null, null)
                        throw e
                    }
                } else {
                    @Suppress("DEPRECATION")
                    val downloadsDir = Environment.getExternalStoragePublicDirectory(
                        Environment.DIRECTORY_DOWNLOADS
                    )
                    if (!downloadsDir.exists()) downloadsDir.mkdirs()
                    var target = File(downloadsDir, safeName)
                    if (target.exists()) {
                        val dot = safeName.lastIndexOf('.')
                        val base = if (dot > 0) safeName.substring(0, dot) else safeName
                        val ext = if (dot > 0) safeName.substring(dot) else ""
                        var idx = 1
                        while (target.exists()) {
                            target = File(downloadsDir, "$base ($idx)$ext")
                            idx++
                        }
                    }
                    FileInputStream(srcFile).use { input ->
                        FileOutputStream(target).use { out ->
                            input.copyTo(out, bufferSize = 64 * 1024)
                        }
                    }
                    MediaScannerConnection.scanFile(
                        applicationContext,
                        arrayOf(target.absolutePath),
                        arrayOf(mimeType),
                        null
                    )
                    runOnUiThread {
                        result.success(
                            mapOf(
                                "uri" to target.toURI().toString(),
                                "path" to target.absolutePath,
                                "displayName" to target.name
                            )
                        )
                    }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("SAVE_FAILED", e.message ?: "Failed to save to Downloads", null)
                }
            }
        }.start()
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
}
