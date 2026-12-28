package com.doctorponsl.simulasi_gps

import android.content.Intent
import android.os.Build
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channel = "simulasi_gps/mock"

    companion object {
        // Deteksi HP root (untuk jalur tanpa Opsi Pengembang)
        fun isRooted(): Boolean {
            val suPaths = listOf(
                "/system/bin/su", "/system/xbin/su",
                "/sbin/su", "/system/su"
            )
            if (suPaths.any { File(it).exists() }) return true
            return try {
                val p = Runtime.getRuntime().exec(arrayOf("su", "-c", "id"))
                val out = p.inputStream.bufferedReader().readText()
                p.waitFor()
                out.contains("uid=")
            } catch (e: Exception) {
                false
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startMock" -> {
                        val lat = call.argument<Double>("lat") ?: 0.0
                        val lng = call.argument<Double>("lng") ?: 0.0
                        val intent = Intent(this, MockLocationService::class.java).apply {
                            action = MockLocationService.ACTION_START
                            putExtra("lat", lat)
                            putExtra("lng", lng)
                            putExtra("fused", call.argument<Boolean>("fused") ?: true)
                            putExtra("accuracy", (call.argument<Double>("accuracy") ?: 3.0).toFloat())
                            putExtra("altitude", call.argument<Double>("altitude") ?: 0.0)
                            putExtra("speed", (call.argument<Double>("speed") ?: 0.0).toFloat())
                            putExtra("bearing", (call.argument<Double>("bearing") ?: 0.0).toFloat())
                            putExtra("jitter", call.argument<Double>("jitter") ?: 0.0)
                            putExtra("rooted", isRooted())
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    }
                    "stopMock" -> {
                        val intent = Intent(this, MockLocationService::class.java).apply {
                            action = MockLocationService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "showFloating" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                            !Settings.canDrawOverlays(this)) {
                            result.success(false)
                        } else {
                            startService(Intent(this, FloatingWindowService::class.java))
                            result.success(true)
                        }
                    }
                    "hideFloating" -> {
                        stopService(Intent(this, FloatingWindowService::class.java))
                        result.success(true)
                    }
                    "openOverlaySettings" -> {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "launchApp" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        val launch = packageManager.getLaunchIntentForPackage(pkg)
                        if (launch != null) {
                            startActivity(launch)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text") ?: ""
                        val subject = call.argument<String>("subject") ?: "Simulasi GPS"
                        try {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, text)
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                            }
                            startActivity(Intent.createChooser(send, "Bagikan GPX"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "getAndroidId" -> {
                        val id = Settings.Secure.getString(
                            contentResolver, Settings.Secure.ANDROID_ID
                        ) ?: ""
                        result.success(id)
                    }
                    "openDeveloperOptions" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "isRooted" -> result.success(isRooted())
                    else -> result.notImplemented()
                }
            }
    }
}
