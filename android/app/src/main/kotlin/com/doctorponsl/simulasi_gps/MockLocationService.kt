package com.doctorponsl.simulasi_gps

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.location.provider.ProviderProperties
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock

/**
 * Layanan mock location standar Android (test provider).
 * Aplikasi ini harus dipilih sebagai "Aplikasi lokasi palsu"
 * di Opsi Pengembang agar berfungsi.
 */
class MockLocationService : Service() {

    companion object {
        const val ACTION_START = "START"
        const val ACTION_STOP = "STOP"
        private const val CHANNEL_ID = "simulasi_gps"
        private val ALL_PROVIDERS = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.FUSED_PROVIDER
        )
    }

    private val handler = Handler(Looper.getMainLooper())
    private var lat = 0.0
    private var lng = 0.0
    private var running = false
    private var useFused = true
    private var accuracy = 3f
    private var altitude = 0.0
    private var speed = 0f
    private var bearing = 0f
    private var jitterMeters = 0.0

    private val providers: List<String>
        get() = if (useFused) ALL_PROVIDERS
        else listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)

    private val ticker = object : Runnable {
        override fun run() {
            if (!running) return
            pushLocation()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                lat = intent.getDoubleExtra("lat", 0.0)
                lng = intent.getDoubleExtra("lng", 0.0)
                useFused = intent.getBooleanExtra("fused", true)
                accuracy = intent.getFloatExtra("accuracy", 3f)
                altitude = intent.getDoubleExtra("altitude", 0.0)
                speed = intent.getFloatExtra("speed", 0f)
                bearing = intent.getFloatExtra("bearing", 0f)
                jitterMeters = intent.getDoubleExtra("jitter", 0.0)
                startForeground(1, buildNotification())
                setupProviders()
                if (!running) {
                    running = true
                    handler.post(ticker)
                }
            }
            ACTION_STOP -> {
                running = false
                handler.removeCallbacks(ticker)
                removeProviders()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_STICKY
    }

    private fun setupProviders() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        for (provider in providers) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    lm.addTestProvider(
                        provider,
                        false, false, false, false, true, true, true,
                        ProviderProperties.POWER_USAGE_LOW,
                        ProviderProperties.ACCURACY_FINE
                    )
                } else {
                    @Suppress("DEPRECATION")
                    lm.addTestProvider(
                        provider, false, false, false, false, true, true, true, 0, 5
                    )
                }
            } catch (e: IllegalArgumentException) {
                // Provider sudah ada, lanjut.
            } catch (e: SecurityException) {
                // Belum dipilih sebagai aplikasi lokasi palsu.
            }
            try {
                lm.setTestProviderEnabled(provider, true)
            } catch (e: Exception) {
            }
        }
    }

    private fun pushLocation() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        for (provider in providers) {
            var jLat = lat
            var jLng = lng
            if (jitterMeters > 0) {
                val r = jitterMeters * Math.sqrt(Math.random())
                val theta = Math.random() * 2 * Math.PI
                jLat += (r * Math.cos(theta)) / 111320.0
                jLng += (r * Math.sin(theta)) /
                    (111320.0 * Math.cos(Math.toRadians(lat)))
            }
            val loc = Location(provider).apply {
                latitude = jLat
                longitude = jLng
                altitude = this@MockLocationService.altitude
                accuracy = this@MockLocationService.accuracy
                bearing = this@MockLocationService.bearing
                speed = this@MockLocationService.speed
                time = System.currentTimeMillis()
                elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
            }
            try {
                lm.setTestProviderLocation(provider, loc)
            } catch (e: Exception) {
            }
        }
    }

    private fun removeProviders() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        for (provider in ALL_PROVIDERS) {
            try {
                lm.setTestProviderEnabled(provider, false)
                lm.removeTestProvider(provider)
            } catch (e: Exception) {
            }
        }
    }

    private fun buildNotification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Simulasi GPS", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        return builder
            .setContentTitle("Simulasi GPS aktif")
            .setContentText("Lokasi simulasi sedang berjalan")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setOngoing(true)
            .build()
    }
}
