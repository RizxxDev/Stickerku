package com.stikerku.stikerku

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import wabridge.Wabridge
import java.util.concurrent.Executors

/**
 * Temporary Foreground Service active ONLY during WhatsApp 8-digit code pairing
 * so Android does not freeze the background socket while the user switches to WhatsApp.
 * Automatically stops itself once paired, failed, or after 180 seconds.
 */
class WaPairingService : Service() {
    companion object {
        const val CHANNEL_ID = "stikerku_wa_pairing"
        const val NOTIF_ID = 4012
        const val ACTION_START = "com.stikerku.stikerku.WA_PAIR_START"
        const val ACTION_UPDATE_CODE = "com.stikerku.stikerku.WA_PAIR_UPDATE_CODE"
        const val ACTION_STOP = "com.stikerku.stikerku.WA_PAIR_STOP"
        const val EXTRA_CODE = "pairing_code"
        private const val MAX_PAIR_DURATION_MS = 180_000L
        private const val POLL_INTERVAL_MS = 2_000L

        fun startPairing(context: Context, code: String? = null) {
            try {
                val intent = Intent(context, WaPairingService::class.java).apply {
                    action = if (code.isNullOrEmpty()) ACTION_START else ACTION_UPDATE_CODE
                    if (!code.isNullOrEmpty()) putExtra(EXTRA_CODE, code)
                }
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Exception) {
                // Ignore if OS blocks background FGS start on restricted OEMs
            }
        }

        fun updateCode(context: Context, code: String) {
            try {
                val intent = Intent(context, WaPairingService::class.java).apply {
                    action = ACTION_UPDATE_CODE
                    putExtra(EXTRA_CODE, code)
                }
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Exception) {
            }
        }

        fun stopPairing(context: Context) {
            try {
                val intent = Intent(context, WaPairingService::class.java).apply {
                    action = ACTION_STOP
                }
                context.startService(intent)
            } catch (_: Exception) {
                try {
                    context.stopService(Intent(context, WaPairingService::class.java))
                } catch (_: Exception) {
                }
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val pollExecutor = Executors.newSingleThreadExecutor()
    private var wakeLock: PowerManager.WakeLock? = null
    private var currentCode: String? = null
    private var startedAtMs: Long = 0L
    private var connectedSinceMs: Long = 0L
    private var updatedSyncNotif = false
    private var polling = false

    private val pollRunnable = object : Runnable {
        override fun run() {
            if (!polling) return
            if (System.currentTimeMillis() - startedAtMs > MAX_PAIR_DURATION_MS) {
                stopPairingSelf()
                return
            }
            pollExecutor.execute {
                var shouldStop = false
                var showSyncUpdate = false
                try {
                    val jsonStr = Wabridge.getStatusJSON()
                    if (jsonStr.isNotEmpty()) {
                        val obj = JSONObject(jsonStr)
                        val paired = obj.optBoolean("paired", false)
                        val connected = obj.optBoolean("connected", false)
                        val authenticated = obj.optBoolean("authenticated", false)
                        val status = obj.optString("status", "")
                        val lastErr = obj.optString("lastError", "")

                        if (status == "unpaired" && lastErr.isNotEmpty()) {
                            shouldStop = true
                        } else if (paired && (connected || authenticated)) {
                            if (connectedSinceMs == 0L) {
                                connectedSinceMs = System.currentTimeMillis()
                            } else if (System.currentTimeMillis() - connectedSinceMs >= 6_000L) {
                                shouldStop = true
                            }
                        } else if (paired && !connected && !updatedSyncNotif) {
                            updatedSyncNotif = true
                            showSyncUpdate = true
                        }
                    }
                } catch (_: Exception) {
                }
                if (shouldStop) {
                    handler.post { stopPairingSelf() }
                } else {
                    if (showSyncUpdate) {
                        handler.post { refreshNotificationText("Kode diterima! Menyelesaikan sinkronisasi WA...") }
                    }
                    handler.postDelayed(this, POLL_INTERVAL_MS)
                }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopPairingSelf()
                return START_NOT_STICKY
            }
            ACTION_START, ACTION_UPDATE_CODE, null -> {
                val code = intent?.getStringExtra(EXTRA_CODE)
                if (!code.isNullOrEmpty()) {
                    currentCode = code
                }
                ensureChannel()
                val notif = buildNotification(currentCode)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        NOTIF_ID,
                        notif,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                    )
                } else {
                    startForeground(NOTIF_ID, notif)
                }
                acquireWakeLockIfNeeded()
                if (!polling) {
                    startedAtMs = System.currentTimeMillis()
                    connectedSinceMs = 0L
                    updatedSyncNotif = false
                    polling = true
                    handler.removeCallbacks(pollRunnable)
                    handler.postDelayed(pollRunnable, POLL_INTERVAL_MS)
                }
                return START_NOT_STICKY
            }
            else -> return START_NOT_STICKY
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(NotificationManager::class.java) ?: return
            if (mgr.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Tautkan WhatsApp",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Menjaga koneksi saat memasukkan kode pairing 8-digit di WhatsApp"
                    setShowBadge(false)
                }
                mgr.createNotificationChannel(channel)
            }
        }
    }

    private fun refreshNotificationText(customText: String) {
        try {
            val mgr = getSystemService(NotificationManager::class.java) ?: return
            mgr.notify(NOTIF_ID, buildNotification(currentCode, customText))
        } catch (_: Exception) {
        }
    }

    private fun buildNotification(code: String?, overrideText: String? = null): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)

        val text = overrideText ?: if (!code.isNullOrEmpty()) {
            "Kode: $code • Masukkan di WA → Perangkat Tertaut"
        } else {
            "Menghubungkan ke server WhatsApp..."
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("StikerKu — Menautkan WhatsApp")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun acquireWakeLockIfNeeded() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "stikerku:wa_pairing")
            wl.setReferenceCounted(false)
            wl.acquire(185_000L)
            wakeLock = wl
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            wakeLock?.let {
                if (it.isHeld) it.release()
            }
            wakeLock = null
        } catch (_: Exception) {
        }
    }

    private fun stopPairingSelf() {
        polling = false
        handler.removeCallbacks(pollRunnable)
        releaseWakeLock()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        stopSelf()
    }

    override fun onDestroy() {
        polling = false
        handler.removeCallbacks(pollRunnable)
        releaseWakeLock()
        pollExecutor.shutdownNow()
        super.onDestroy()
    }
}
