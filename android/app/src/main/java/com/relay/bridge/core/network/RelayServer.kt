package com.relay.bridge.core.network

import android.os.Build
import com.relay.bridge.core.protocol.MessageType
import com.relay.bridge.core.protocol.RelayMessage
import com.relay.bridge.core.util.LogBus
import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.routing.routing
import io.ktor.server.websocket.DefaultWebSocketServerSession
import io.ktor.server.websocket.WebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.CloseReason
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import io.ktor.websocket.readText
import io.ktor.websocket.send
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import java.net.BindException
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference

/**
 * Embedded Ktor 3 CIO WebSocket server bound to all interfaces (0.0.0.0)
 * so iPhone clients on the phone's hotspot LAN can connect.
 *
 * Sprint 2 adds the PIN-based authentication handshake:
 *  1. On connect the server registers the session as UNAUTHENTICATED and
 *     sends WELCOME with `authRequired = true`.
 *  2. The client must send AUTH_REQUEST with a matching PIN within 15 s.
 *  3. Valid PIN  -> AUTH_OK with a session token; the session is served.
 *     Invalid    -> AUTH_FAILED, connection closed with code 4001.
 *     Timeout    -> AUTH_FAILED (reason "auth_timeout"), closed with 4001.
 *  4. Any other message before AUTH_OK gets ERROR `unauthorized` and is
 *     discarded (the connection stays open until the timeout fires).
 */
class RelayServer(private val port: Int = DEFAULT_PORT) {

    /** Lifecycle phases of a single client connection's auth handshake. */
    private enum class AuthPhase { PENDING, AUTHENTICATED, REJECTED }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    @Volatile
    private var server: EmbeddedServer<*, *>? = null

    fun start() {
        if (ServerState.isRunning.value) {
            LogBus.d(TAG, "start() ignored — server already running")
            return
        }
        scope.launch {
            val ip = HotspotHelper.getLocalIpv4()
            if (ip == null) {
                val message = "No local IPv4 address available — enable the WiFi hotspot and try again."
                LogBus.e(TAG, message)
                ServerState.lastError.value = message
                return@launch
            }

            // Pre-flight: make sure the port is bindable so failures surface
            // here instead of dying silently inside the CIO engine coroutine.
            try {
                ServerSocket().use { probe ->
                    probe.reuseAddress = true
                    probe.bind(InetSocketAddress(port))
                }
            } catch (e: BindException) {
                val message = "Port $port is already in use."
                LogBus.e(TAG, message)
                ServerState.lastError.value = message
                return@launch
            }

            LogBus.d(TAG, "Launching embedded CIO server on 0.0.0.0:$port (advertised as $ip)")
            try {
                val engine = embeddedServer(CIO, host = "0.0.0.0", port = port) {
                    configureServer()
                }
                engine.start(wait = false)
                server = engine
                ServerState.isRunning.value = true
                ServerState.serverAddress.value = "ws://$ip:$port/ws"
                ServerState.lastError.value = null
                LogBus.d(TAG, "Relay server online: ws://$ip:$port/ws")
            } catch (e: BindException) {
                val message = "Bind failed on port $port: ${e.message ?: "address already in use"}"
                LogBus.e(TAG, message)
                ServerState.lastError.value = message
                server = null
            } catch (e: Exception) {
                val message = "Failed to start server: ${e::class.java.simpleName}: ${e.message}"
                LogBus.e(TAG, message)
                ServerState.lastError.value = message
                server = null
            }
        }
    }

    fun stop() {
        scope.launch {
            val engine = server
            if (!ServerState.isRunning.value && engine == null) {
                LogBus.d(TAG, "stop() ignored — server is not running")
                return@launch
            }
            LogBus.d(TAG, "Stopping relay server…")

            try {
                engine?.stop(STOP_GRACE_MILLIS, STOP_TIMEOUT_MILLIS)
            } catch (e: Exception) {
                LogBus.e(TAG, "Error while stopping engine: ${e.message}")
            }
            server = null

            ClientSessionManager.clear()
            PairingManager.clearAuthenticatedSessions()

            // Cancel any stray children of this server's scope
            // (everything except the current stop() coroutine itself).
            val currentJob = coroutineContext[Job]
            scope.coroutineContext[Job]?.children?.forEach { child ->
                if (child != currentJob) child.cancel()
            }

            ServerState.isRunning.value = false
            ServerState.serverAddress.value = null
            LogBus.d(TAG, "Relay server stopped")
        }
    }

    private fun Application.configureServer() {
        install(WebSockets) {
            maxFrameSize = MAX_FRAME_SIZE_BYTES
        }
        routing {
            webSocket("/ws") {
                handleClient()
            }
        }
    }

    private suspend fun DefaultWebSocketServerSession.handleClient() {
        // 1. Register the session (initially UNAUTHENTICATED).
        ClientSessionManager.registerSession(this)

        val phase = AtomicReference(AuthPhase.PENDING)
        var issuedToken: String? = null

        // Watchdog: the client must authenticate within AUTH_TIMEOUT_MILLIS.
        // The CAS on `phase` makes this race-free against the receive loop:
        // exactly one side wins and decides the outcome.
        val authWatchdog = launch {
            delay(AUTH_TIMEOUT_MILLIS)
            if (phase.compareAndSet(AuthPhase.PENDING, AuthPhase.REJECTED)) {
                LogBus.e(TAG, "Client did not authenticate within 15 s — closing connection")
                try {
                    sendAuthFailed(reason = "auth_timeout", replyTo = null)
                    close(CloseReason(AUTH_FAILED_CLOSE_CODE, AUTH_FAILED_CLOSE_MESSAGE))
                } catch (e: Exception) {
                    LogBus.e(TAG, "Failed to deliver auth timeout notice: ${e.message}")
                }
            }
        }

        try {
            // 2. Greet the client and announce that authentication is required.
            sendWelcome()

            // 3. Authentication phase.
            for (frame in incoming) {
                if (frame !is Frame.Text) continue // Ignore binary / control frames.

                val message = RelayMessage.fromJson(frame.readText())
                if (message == null) {
                    sendError(reason = "invalid_json", replyTo = null)
                    continue
                }

                when (message.type) {
                    MessageType.AUTH_REQUEST -> {
                        val pin = (message.payload["pin"] as? JsonPrimitive)?.contentOrNull
                        if (pin != null && PairingManager.validatePin(pin)) {
                            if (phase.compareAndSet(AuthPhase.PENDING, AuthPhase.AUTHENTICATED)) {
                                val sessionToken = UUID.randomUUID().toString()
                                issuedToken = sessionToken
                                ClientSessionManager.authenticateSession(this, sessionToken)
                                PairingManager.markSessionAuthenticated(sessionToken)
                                sendAuthOk(token = sessionToken, replyTo = message.id)
                                LogBus.d(TAG, "Client authenticated successfully")
                            } else {
                                LogBus.e(TAG, "Auth race lost — watchdog already closed the session")
                            }
                            break
                        } else {
                            if (phase.compareAndSet(AuthPhase.PENDING, AuthPhase.REJECTED)) {
                                LogBus.e(TAG, "AUTH_REQUEST rejected — invalid PIN")
                                sendAuthFailed(reason = "invalid_pin", replyTo = message.id)
                                close(CloseReason(AUTH_FAILED_CLOSE_CODE, AUTH_FAILED_CLOSE_MESSAGE))
                            }
                            return
                        }
                    }

                    else -> {
                        // 4. Any other pre-auth message: notify and discard.
                        LogBus.d(TAG, "Discarding unauthorized ${message.type} message")
                        sendError(reason = "unauthorized", replyTo = message.id)
                    }
                }
            }

            authWatchdog.cancel()

            // 5. Serve the authenticated client until it disconnects.
            if (phase.get() == AuthPhase.AUTHENTICATED) {
                serveAuthenticated()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            LogBus.e(TAG, "WebSocket session error: ${e::class.java.simpleName}: ${e.message}")
        } finally {
            // 6. Always unregister, revoke the token and clean up.
            authWatchdog.cancel()
            issuedToken?.let { PairingManager.revokeSession(it) }
            ClientSessionManager.remove(this)
            try {
                close(CloseReason(CloseReason.Codes.NORMAL, "Relay Bridge session closed"))
            } catch (ignored: Exception) {
                // Peer already closed the connection.
            }
            LogBus.d(TAG, "Client session cleaned up")
        }
    }

    /** Post-authentication message loop (Sprint 2: PING/PONG only). */
    private suspend fun DefaultWebSocketServerSession.serveAuthenticated() {
        LogBus.d(TAG, "Serving authenticated client")
        for (frame in incoming) {
            if (frame !is Frame.Text) continue

            val message = RelayMessage.fromJson(frame.readText())
            if (message == null) {
                sendError(reason = "invalid_json", replyTo = null)
                continue
            }

            when (message.type) {
                MessageType.PING -> {
                    val pong = RelayMessage(
                        type = MessageType.PONG,
                        id = message.id,
                        payload = message.payload
                    )
                    send(Frame.Text(pong.toJson()))
                }

                MessageType.AUTH_REQUEST -> sendError(reason = "already_authenticated", replyTo = message.id)

                else -> sendError(reason = "unsupported_in_sprint_2", replyTo = message.id)
            }
        }
    }

    private suspend fun DefaultWebSocketServerSession.sendWelcome() {
        val welcome = RelayMessage(
            type = MessageType.WELCOME,
            payload = buildJsonObject {
                put("authRequired", true)
                put("device", "${Build.MANUFACTURER} ${Build.MODEL}")
                put("manufacturer", Build.MANUFACTURER)
                put("model", Build.MODEL)
                put("androidVersion", Build.VERSION.RELEASE)
                put("sdkInt", Build.VERSION.SDK_INT)
                put("serverTime", System.currentTimeMillis())
            }
        )
        send(Frame.Text(welcome.toJson()))
        LogBus.d(TAG, "WELCOME sent — awaiting AUTH_REQUEST (15 s window)")
    }

    private suspend fun DefaultWebSocketServerSession.sendAuthOk(token: String, replyTo: String?) {
        val authOk = RelayMessage(
            type = MessageType.AUTH_OK,
            id = replyTo ?: UUID.randomUUID().toString(),
            payload = buildJsonObject {
                put("token", token)
            }
        )
        send(Frame.Text(authOk.toJson()))
    }

    private suspend fun DefaultWebSocketServerSession.sendAuthFailed(reason: String, replyTo: String?) {
        val authFailed = RelayMessage(
            type = MessageType.AUTH_FAILED,
            id = replyTo ?: UUID.randomUUID().toString(),
            payload = buildJsonObject {
                put("reason", reason)
            }
        )
        send(Frame.Text(authFailed.toJson()))
    }

    private suspend fun DefaultWebSocketServerSession.sendError(reason: String, replyTo: String?) {
        val error = RelayMessage(
            type = MessageType.ERROR,
            id = replyTo ?: UUID.randomUUID().toString(),
            payload = buildJsonObject {
                put("reason", reason)
            }
        )
        send(Frame.Text(error.toJson()))
    }

    companion object {
        private const val TAG = "RelayServer"
        private const val DEFAULT_PORT = 8080
        private const val MAX_FRAME_SIZE_BYTES = 2L * 1024L * 1024L
        private const val STOP_GRACE_MILLIS = 1_000L
        private const val STOP_TIMEOUT_MILLIS = 5_000L
        private const val AUTH_TIMEOUT_MILLIS = 15_000L
        private const val AUTH_FAILED_CLOSE_CODE: Short = 4001
        private const val AUTH_FAILED_CLOSE_MESSAGE = "Auth Failed"
    }
}