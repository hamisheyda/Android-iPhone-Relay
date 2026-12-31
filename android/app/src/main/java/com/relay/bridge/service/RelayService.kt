package com.relay.bridge.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.telephony.SmsManager
import android.util.Log
import androidx.core.app.NotificationCompat
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import com.relay.bridge.MainActivity
import com.relay.bridge.R
import com.relay.bridge.data.local.RelayDatabase
import com.relay.bridge.data.local.SmsEntity
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.routing.routing
import io.ktor.server.websocket.WebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.CloseReason
import io.ktor.websocket.Frame
import io.ktor.websocket.WebSocketSession
import io.ktor.websocket.close
import io.ktor.websocket.readText
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.net.Inet4Address
import java.net.NetworkInterface
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

data class ServerUiState(
    val isRunning: Boolean = false,
    val ipAddress: String? = null,
    val port: Int = 8080,
    val pinCode: String? = null,
    val qrBitmap: Bitmap? = null
)

class RelayService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null
    private var server: EmbeddedServer<*, *>? = null
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    companion object {
        private const val TAG = "RelayService"
        const val ACTION_START = "com.relay.bridge.action.START"
        const val ACTION_STOP = "com.relay.bridge.action.STOP"
        const val NOTIFICATION_ID = 1001
        const val CHANNEL_ID = "relay_channel"
        private const val WAKELOCK_TAG = "relay:server_lock"
        private const val AUTH_TIMEOUT_MS = 15_000L

        val serverUiState = MutableStateFlow(ServerUiState())

        private val activeSessions = ConcurrentHashMap<String, WebSocketSession>()
        private val broadcastScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        fun broadcastSms(sms: SmsEntity) {
            broadcastScope.launch {
                if (!serverUiState.value.isRunning) {
                    Log.d(TAG, "Skipping SMS broadcast: server is not running")
                    return@launch
                }

                val message = buildJsonObject {
                    put("type", "SMS_RECEIVED")
                    put("id", UUID.randomUUID().toString())
                    put("timestamp", System.currentTimeMillis())
                    put("payload", buildJsonObject {
                        put("id", sms.id)
                        put("sender", sms.sender)
                        put("body", sms.body)
                        put("timestamp", sms.timestamp)
                    })
                }

                val jsonText = message.toString()
                Log.i(TAG, "Broadcasting SMS_RECEIVED to ${activeSessions.size} client(s): ${sms.sender}")

                for ((sessionId, session) in activeSessions) {
                    try {
                        session.send(Frame.Text(jsonText))
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to send SMS to session $sessionId: ${e.message}")
                    }
                }
            }
        }

        fun broadcastCallIncoming(callId: String, callerNumber: String, callerName: String = "Unknown Caller") {
            broadcastScope.launch {
                if (!serverUiState.value.isRunning) {
                    Log.d(TAG, "Skipping CALL_INCOMING broadcast: server is not running")
                    return@launch
                }

                val message = buildJsonObject {
                    put("type", "CALL_INCOMING")
                    put("id", UUID.randomUUID().toString())
                    put("timestamp", System.currentTimeMillis())
                    put("payload", buildJsonObject {
                        put("callId", callId)
                        put("callerNumber", callerNumber)
                        put("callerName", callerName)
                    })
                }

                val jsonText = message.toString()
                Log.i(TAG, "Broadcasting CALL_INCOMING to ${activeSessions.size} client(s): $callerNumber")

                for ((sessionId, session) in activeSessions) {
                    try {
                        session.send(Frame.Text(jsonText))
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to send CALL_INCOMING to session $sessionId: ${e.message}")
                    }
                }
            }
        }

        fun broadcastCallOutgoingStarted(callId: String, recipient: String) {
            broadcastScope.launch {
                if (!serverUiState.value.isRunning) {
                    Log.d(TAG, "Skipping CALL_OUTGOING_STARTED broadcast: server is not running")
                    return@launch
                }

                val message = buildJsonObject {
                    put("type", "CALL_OUTGOING_STARTED")
                    put("id", UUID.randomUUID().toString())
                    put("timestamp", System.currentTimeMillis())
                    put("payload", buildJsonObject {
                        put("callId", callId)
                        put("recipient", recipient)
                    })
                }

                val jsonText = message.toString()
                Log.i(TAG, "Broadcasting CALL_OUTGOING_STARTED to ${activeSessions.size} client(s): $recipient")

                for ((sessionId, session) in activeSessions) {
                    try {
                        session.send(Frame.Text(jsonText))
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to send CALL_OUTGOING_STARTED to session $sessionId: ${e.message}")
                    }
                }
            }
        }

        fun broadcastCallEnded(callId: String, reason: String = "DISCONNECTED") {
            broadcastScope.launch {
                if (!serverUiState.value.isRunning) {
                    Log.d(TAG, "Skipping CALL_ENDED broadcast: server is not running")
                    return@launch
                }

                val message = buildJsonObject {
                    put("type", "CALL_ENDED")
                    put("id", UUID.randomUUID().toString())
                    put("timestamp", System.currentTimeMillis())
                    put("payload", buildJsonObject {
                        put("callId", callId)
                        put("reason", reason)
                    })
                }

                val jsonText = message.toString()
                Log.i(TAG, "Broadcasting CALL_ENDED to ${activeSessions.size} client(s): $callId")

                for ((sessionId, session) in activeSessions) {
                    try {
                        session.send(Frame.Text(jsonText))
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to send CALL_ENDED to session $sessionId: ${e.message}")
                    }
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        acquireWakeLock()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                Log.i(TAG, "Stopping RelayService via ACTION_STOP")
                stopForegroundService()
                return START_NOT_STICKY
            }

            ACTION_START, null -> {
                Log.i(TAG, "Starting RelayService foreground service")
                startInForeground()
                startServer()
            }
        }
        return START_STICKY
    }

    private fun startInForeground() {
        val notification = buildNotification("Relay Bridge server is running...")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun startServer() {
        if (server != null) {
            Log.w(TAG, "Server is already running")
            if (!serverUiState.value.isRunning) {
                val ip = getLocalIpv4()
                val pin = serverUiState.value.pinCode ?: String.format("%06d", SecureRandom().nextInt(1_000_000))
                val qr = generateQrBitmap(buildQrPayload(ip, 8080, pin))
                serverUiState.value = ServerUiState(
                    isRunning = true,
                    ipAddress = ip,
                    port = 8080,
                    pinCode = pin,
                    qrBitmap = qr
                )
            }
            return
        }

        val pin = String.format("%06d", SecureRandom().nextInt(1_000_000))
        val ip = getLocalIpv4()
        val port = 8080
        val address = "ws://$ip:$port/ws"
        val qrPayload = buildQrPayload(ip, port, pin)
        val qr = generateQrBitmap(qrPayload)

        try {
            server = embeddedServer(CIO, port = port, host = "0.0.0.0") {
                install(WebSockets) {
                    maxFrameSize = Long.MAX_VALUE
                }

                routing {
                    webSocket("/ws") {
                        val sessionScope = CoroutineScope(Dispatchers.IO + Job())
                        var isAuthenticated = false
                        var sessionId: String? = null

                        Log.i(TAG, "Incoming WebSocket connection (pending authentication)")

                        val welcomeMsg = buildJsonObject {
                            put("type", "WELCOME")
                            put("id", UUID.randomUUID().toString())
                            put("timestamp", System.currentTimeMillis())
                            put("payload", buildJsonObject {
                                put("serverVersion", "0.1.0")
                                put("device", "${Build.MANUFACTURER} ${Build.MODEL}")
                                put("authRequired", true)
                            })
                        }
                        send(Frame.Text(welcomeMsg.toString()))

                        val authTimeoutJob = sessionScope.launch {
                            delay(AUTH_TIMEOUT_MS)
                            if (!isAuthenticated && isActive) {
                                Log.w(TAG, "Auth timeout expired for session")
                                val timeoutMsg = buildJsonObject {
                                    put("type", "AUTH_FAILED")
                                    put("id", UUID.randomUUID().toString())
                                    put("timestamp", System.currentTimeMillis())
                                    put("payload", buildJsonObject {
                                        put("reason", "auth_timeout")
                                    })
                                }
                                send(Frame.Text(timeoutMsg.toString()))
                                close(CloseReason(4001, "Auth Failed"))
                            }
                        }

                        try {
                            for (frame in incoming) {
                                if (frame !is Frame.Text) continue
                                val text = frame.readText()
                                Log.d(TAG, "Received frame: $text")

                                val jsonElement = try {
                                    Json.parseToJsonElement(text).jsonObject
                                } catch (e: Exception) {
                                    Log.w(TAG, "Malformed JSON frame: $text")
                                    val err = buildJsonObject {
                                        put("type", "ERROR")
                                        put("id", UUID.randomUUID().toString())
                                        put("timestamp", System.currentTimeMillis())
                                        put("payload", buildJsonObject {
                                            put("reason", "invalid_json")
                                        })
                                    }
                                    send(Frame.Text(err.toString()))
                                    continue
                                }

                                val msgType = jsonElement["type"]?.jsonPrimitive?.contentOrNull
                                val msgId = jsonElement["id"]?.jsonPrimitive?.contentOrNull ?: UUID.randomUUID().toString()
                                val payload = jsonElement["payload"]?.let {
                                    runCatching { it.jsonObject }.getOrNull()
                                }

                                if (!isAuthenticated) {
                                    if (msgType == "AUTH_REQUEST") {
                                        val submittedPin = payload?.get("pin")?.jsonPrimitive?.contentOrNull
                                        val currentPin = serverUiState.value.pinCode

                                        if (submittedPin != null && currentPin != null && constantTimeEquals(submittedPin, currentPin)) {
                                            isAuthenticated = true
                                            authTimeoutJob.cancel()

                                            val assignedId = UUID.randomUUID().toString()
                                            sessionId = assignedId
                                            activeSessions[assignedId] = this

                                            val authOkMsg = buildJsonObject {
                                                put("type", "AUTH_OK")
                                                put("id", UUID.randomUUID().toString())
                                                put("timestamp", System.currentTimeMillis())
                                                put("payload", buildJsonObject {
                                                    put("sessionId", assignedId)
                                                    put("token", UUID.randomUUID().toString())
                                                })
                                            }
                                            send(Frame.Text(authOkMsg.toString()))
                                            Log.i(TAG, "Client authenticated: $assignedId")
                                        } else {
                                            Log.w(TAG, "Authentication failed: invalid PIN")
                                            val authFailedMsg = buildJsonObject {
                                                put("type", "AUTH_FAILED")
                                                put("id", UUID.randomUUID().toString())
                                                put("timestamp", System.currentTimeMillis())
                                                put("payload", buildJsonObject {
                                                    put("reason", "invalid_pin")
                                                })
                                            }
                                            send(Frame.Text(authFailedMsg.toString()))
                                            close(CloseReason(4001, "Auth Failed"))
                                            break
                                        }
                                    } else {
                                        Log.w(TAG, "Unauthorized message prior to auth: $msgType")
                                        val unauthorizedMsg = buildJsonObject {
                                            put("type", "ERROR")
                                            put("id", UUID.randomUUID().toString())
                                            put("timestamp", System.currentTimeMillis())
                                            put("payload", buildJsonObject {
                                                put("reason", "unauthorized")
                                            })
                                        }
                                        send(Frame.Text(unauthorizedMsg.toString()))
                                    }
                                    continue
                                }

                                when (msgType) {
                                    "PING" -> {
                                        val pongMsg = buildJsonObject {
                                            put("type", "PONG")
                                            put("id", UUID.randomUUID().toString())
                                            put("timestamp", System.currentTimeMillis())
                                            put("payload", buildJsonObject {
                                                put("replyTo", msgId)
                                            })
                                        }
                                        send(Frame.Text(pongMsg.toString()))
                                    }

                                    "SEND_SMS" -> {
                                        handleSendSms(msgId, payload, this)
                                    }

                                    "START_CALL" -> {
                                        val recipient = payload?.get("recipient")?.jsonPrimitive?.contentOrNull?.trim()
                                        if (!recipient.isNullOrBlank()) {
                                            try {
                                                val callIntent = Intent(Intent.ACTION_CALL).apply {
                                                    data = Uri.parse("tel:${Uri.encode(recipient)}")
                                                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                                }
                                                applicationContext.startActivity(callIntent)
                                                Log.i(TAG, "Initiated outgoing call to: $recipient")
                                            } catch (e: Exception) {
                                                Log.e(TAG, "Failed to start call to $recipient: ${e.message}", e)
                                                val err = buildJsonObject {
                                                    put("type", "ERROR")
                                                    put("id", UUID.randomUUID().toString())
                                                    put("timestamp", System.currentTimeMillis())
                                                    put("payload", buildJsonObject {
                                                        put("reason", "call_failed")
                                                        put("error", e.message ?: "Permission or intent error")
                                                    })
                                                }
                                                send(Frame.Text(err.toString()))
                                            }
                                        } else {
                                            Log.w(TAG, "START_CALL rejected: recipient is blank")
                                            val err = buildJsonObject {
                                                put("type", "ERROR")
                                                put("id", UUID.randomUUID().toString())
                                                put("timestamp", System.currentTimeMillis())
                                                put("payload", buildJsonObject {
                                                    put("reason", "invalid_recipient")
                                                })
                                            }
                                            send(Frame.Text(err.toString()))
                                        }
                                    }

                                    "ANSWER_CALL" -> {
                                        Log.i(TAG, "Handling ANSWER_CALL command")
                                        RelayInCallService.answerActiveCall()
                                    }

                                    "REJECT_CALL", "END_CALL" -> {
                                        Log.i(TAG, "Handling $msgType command")
                                        RelayInCallService.rejectActiveCall()
                                    }

                                    else -> {
                                        Log.i(TAG, "Unhandled message type: $msgType")
                                        val unsupportedMsg = buildJsonObject {
                                            put("type", "ERROR")
                                            put("id", UUID.randomUUID().toString())
                                            put("timestamp", System.currentTimeMillis())
                                            put("payload", buildJsonObject {
                                                put("reason", "unsupported_message_type")
                                                put("type", msgType ?: "")
                                            })
                                        }
                                        send(Frame.Text(unsupportedMsg.toString()))
                                    }
                                }
                            }
                        } catch (e: Exception) {
                            Log.e(TAG, "Session exception: ${e.message}", e)
                        } finally {
                            authTimeoutJob.cancel()
                            sessionId?.let {
                                activeSessions.remove(it)
                                Log.i(TAG, "Session closed: $it")
                            }
                        }
                    }
                }
            }.start(wait = false)

            serverUiState.value = ServerUiState(
                isRunning = true,
                ipAddress = ip,
                port = port,
                pinCode = pin,
                qrBitmap = qr
            )
            Log.i(TAG, "RelayServer listening on $address")
        } catch (e: Exception) {
            serverUiState.value = ServerUiState(isRunning = false)
            Log.e(TAG, "Failed to start RelayServer: ${e.message}", e)
        }
    }

    private suspend fun handleSendSms(
        clientMessageId: String,
        payload: kotlinx.serialization.json.JsonObject?,
        session: WebSocketSession
    ) {
        val recipient = payload?.get("recipient")?.jsonPrimitive?.contentOrNull?.trim()
        val body = payload?.get("body")?.jsonPrimitive?.contentOrNull

        if (recipient.isNullOrBlank() || body.isNullOrBlank()) {
            Log.w(TAG, "SEND_SMS failed: recipient or body is blank")
            val statusResponse = buildJsonObject {
                put("type", "SMS_SENT_STATUS")
                put("id", UUID.randomUUID().toString())
                put("timestamp", System.currentTimeMillis())
                put("payload", buildJsonObject {
                    put("clientMessageId", clientMessageId)
                    put("success", false)
                    put("recipient", recipient ?: "")
                    put("error", "Recipient and body cannot be blank")
                })
            }
            session.send(Frame.Text(statusResponse.toString()))
            return
        }

        withContext(Dispatchers.IO) {
            var isSuccess = false
            var errorMessage: String? = null

            try {
                val smsManager: SmsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    this@RelayService.getSystemService(SmsManager::class.java)
                        ?: throw IllegalStateException("SmsManager system service unavailable")
                } else {
                    @Suppress("DEPRECATION")
                    SmsManager.getDefault()
                        ?: throw IllegalStateException("Default SmsManager unavailable")
                }

                val parts = smsManager.divideMessage(body)
                if (parts.size > 1) {
                    smsManager.sendMultipartTextMessage(recipient, null, parts, null, null)
                    Log.i(TAG, "Dispatched multipart SMS (${parts.size} parts) to $recipient")
                } else {
                    smsManager.sendTextMessage(recipient, null, body, null, null)
                    Log.i(TAG, "Dispatched single SMS to $recipient")
                }
                isSuccess = true
            } catch (e: Exception) {
                Log.e(TAG, "Failed to send SMS to $recipient: ${e.message}", e)
                isSuccess = false
                errorMessage = e.message ?: "Failed to send SMS"
            }

            try {
                val outgoingEntity = SmsEntity(
                    sender = recipient,
                    body = body,
                    timestamp = System.currentTimeMillis(),
                    isIncoming = false,
                    isOutgoing = true,
                    isRead = true,
                    relayedSuccessfully = isSuccess
                )
                val rowId = RelayDatabase.getInstance(this@RelayService).smsDao().insert(outgoingEntity)
                Log.i(TAG, "Outgoing SMS stored in DB (id=$rowId, success=$isSuccess)")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to save outgoing SMS to database: ${e.message}", e)
            }

            val statusResponse = buildJsonObject {
                put("type", "SMS_SENT_STATUS")
                put("id", UUID.randomUUID().toString())
                put("timestamp", System.currentTimeMillis())
                put("payload", buildJsonObject {
                    put("clientMessageId", clientMessageId)
                    put("success", isSuccess)
                    put("recipient", recipient)
                    if (errorMessage != null) {
                        put("error", errorMessage)
                    } else {
                        put("error", JsonNull)
                    }
                })
            }
            session.send(Frame.Text(statusResponse.toString()))
        }
    }

    private fun constantTimeEquals(a: String, b: String): Boolean {
        return MessageDigest.isEqual(a.toByteArray(Charsets.UTF_8), b.toByteArray(Charsets.UTF_8))
    }

    private fun buildQrPayload(ip: String, port: Int, pin: String): String {
        return buildJsonObject {
            put("ws", "ws://$ip:$port/ws")
            put("pin", pin)
            put("device", "${Build.MANUFACTURER} ${Build.MODEL}")
        }.toString()
    }

    private fun generateQrBitmap(content: String, size: Int = 512): Bitmap? {
        return try {
            val bitMatrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, size, size)
            val width = bitMatrix.width
            val height = bitMatrix.height
            val pixels = IntArray(width * height)
            for (y in 0 until height) {
                val offset = y * width
                for (x in 0 until width) {
                    pixels[offset + x] = if (bitMatrix.get(x, y)) Color.BLACK else Color.WHITE
                }
            }
            Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply {
                setPixels(pixels, 0, width, 0, 0, width, height)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error generating QR code bitmap: ${e.message}", e)
            null
        }
    }

    private fun getLocalIpv4(): String {
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return "127.0.0.1"
            val candidates = mutableListOf<String>()

            for (networkInterface in interfaces.toList()) {
                if (!networkInterface.isUp || networkInterface.isLoopback) continue
                for (inetAddress in networkInterface.inetAddresses.toList()) {
                    if (inetAddress is Inet4Address && !inetAddress.isLoopbackAddress) {
                        val host = inetAddress.hostAddress ?: continue
                        if (host.startsWith("192.168.")) {
                            return host
                        }
                        candidates.add(host)
                    }
                }
            }
            return candidates.firstOrNull() ?: "127.0.0.1"
        } catch (e: Exception) {
            Log.e(TAG, "Error obtaining local IPv4 address: ${e.message}", e)
            return "127.0.0.1"
        }
    }

    private fun stopForegroundService() {
        try {
            server?.stop(1000, 2000)
            server = null
            serverUiState.value = ServerUiState(isRunning = false)
            activeSessions.clear()
            Log.i(TAG, "RelayServer stopped")
        } catch (e: Exception) {
            Log.e(TAG, "Error stopping server: ${e.message}", e)
        }

        releaseWakeLock()
        serviceScope.cancel()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Relay Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps the Relay Bridge WebSocket server running in the background"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(contentText: String): Notification {
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, RelayService::class.java).apply { action = ACTION_STOP },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Relay Bridge Active")
            .setContentText(contentText)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setContentIntent(pendingIntent)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun acquireWakeLock() {
        if (wakeLock == null) {
            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = powerManager.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                WAKELOCK_TAG
            ).apply {
                setReferenceCounted(false)
                acquire(24 * 60 * 60 * 1000L)
            }
            Log.i(TAG, "WakeLock acquired")
        }
    }

    private fun releaseWakeLock() {
        wakeLock?.let {
            if (it.isHeld) {
                it.release()
                Log.i(TAG, "WakeLock released")
            }
        }
        wakeLock = null
    }

    override fun onDestroy() {
        super.onDestroy()
        stopForegroundService()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}