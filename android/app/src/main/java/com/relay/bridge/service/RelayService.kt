package com.relay.bridge.service

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.annotation.SuppressLint
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import com.relay.bridge.MainActivity
import com.relay.bridge.core.network.ClientSessionManager
import com.relay.bridge.core.network.RelayServer
import com.relay.bridge.core.network.ServerState
import com.relay.bridge.core.protocol.MessageType
import com.relay.bridge.core.protocol.RelayMessage
import com.relay.bridge.core.util.LogBus
import com.relay.bridge.data.local.SmsEntity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Foreground service (dataSync type) that owns the embedded [RelayServer],
 * a partial WakeLock and the ongoing status notification.
 *
 * Additionally exposes the static [broadcastSms] entry point so system
 * components (e.g. [com.relay.bridge.receiver.SmsReceiver]) can push
 * relay messages to all authenticated WebSocket clients without holding
 * a reference to a running service instance.
 */
class RelayService : Service() {

    private var relayServer: RelayServer? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                LogBus.d(TAG, "Received ACTION_START")
                startInForeground()
                acquireWakeLock()
                if (relayServer == null) {
                    relayServer = RelayServer(port = SERVER_PORT).also { server ->
                        server.start()
                    }
                } else {
                    LogBus.d(TAG, "RelayServer already instantiated — skipping re-creation")
                }
                return START_STICKY
            }

            ACTION_STOP -> {
                LogBus.d(TAG, "Received ACTION_STOP")
                shutdownServer()
                stopSelf()
                return START_NOT_STICKY
            }

            else -> {
                LogBus.e(TAG, "Unknown or null action '${intent?.action}' — ignoring")
                return START_NOT_STICKY
            }
        }
    }

    override fun onDestroy() {
        LogBus.d(TAG, "onDestroy — releasing resources")
        shutdownServer()
        super.onDestroy()
    }

    /**
     * Promotes the service to foreground with the dataSync type.
     * ServiceCompat maps the call correctly across API levels
     * (the type flag is ignored below Android 10).
     */
    private fun startInForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, 0)
        }
    }

    private fun buildNotification(): Notification {
        val contentText = ServerState.serverAddress.value ?: "Running on local hotspot"

        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentTitle("Relay Bridge Server")
            .setContentText(contentText)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    @SuppressLint("WakelockTimeout")
    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) {
            LogBus.d(TAG, "WakeLock already held")
            return
        }
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKELOCK_TAG).apply {
            setReferenceCounted(false)
            acquire()
        }
        LogBus.d(TAG, "Partial WakeLock acquired")
    }

    private fun releaseWakeLock() {
        wakeLock?.let { lock ->
            if (lock.isHeld) {
                lock.release()
                LogBus.d(TAG, "WakeLock released")
            }
        }
        wakeLock = null
    }

    /** Idempotent teardown: server, WakeLock and foreground notification. */
    private fun shutdownServer() {
        relayServer?.stop()
        relayServer = null
        releaseWakeLock()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
    }

    companion object {
        private const val TAG = "RelayService"
        private const val NOTIFICATION_ID = 1001
        private const val SERVER_PORT = 8080
        private const val WAKELOCK_TAG = "relay:server_lock"
        private const val CHANNEL_ID = "relay_channel"

        const val ACTION_START = "com.relay.bridge.action.START"
        const val ACTION_STOP = "com.relay.bridge.action.STOP"

        /** Process-lifetime scope used by the static broadcast entry point. */
        private val broadcastScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        /**
         * Broadcasts [sms] to every AUTHENTICATED WebSocket client as an
         * SMS_RECEIVED wire message:
         *
         * {"type":"SMS_RECEIVED","payload":{"id":1,"sender":"+989123456789","body":"...","timestamp":1735650000000}}
         *
         * Safe to call from any thread (e.g. BroadcastReceiver coroutines).
         * When the server is offline the message stays stored in Room and a
         * diagnostic entry is logged instead.
         */
        fun broadcastSms(sms: SmsEntity) {
            broadcastScope.launch {
                if (!ServerState.isRunning.value) {
                    LogBus.d(TAG, "Relay server offline — SMS id=${sms.id} from ${sms.sender} stored but not relayed")
                    return@launch
                }
                try {
                    val relayMessage = RelayMessage(
                        type = MessageType.SMS_RECEIVED,
                        payload = buildJsonObject {
                            put("id", sms.id)
                            put("sender", sms.sender)
                            put("body", sms.body)
                            put("timestamp", sms.timestamp)
                        }
                    )
                    ClientSessionManager.broadcastJson(relayMessage.toJson())
                    LogBus.d(TAG, "SMS_RECEIVED broadcast to authenticated clients (id=${sms.id}, sender=${sms.sender})")
                } catch (e: Exception) {
                    LogBus.e(TAG, "Failed to broadcast SMS id=${sms.id}: ${e::class.java.simpleName}: ${e.message}")
                }
            }
        }
    }
}