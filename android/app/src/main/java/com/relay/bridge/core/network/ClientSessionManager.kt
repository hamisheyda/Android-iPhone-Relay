package com.relay.bridge.core.network

import com.relay.bridge.core.util.LogBus
import io.ktor.server.websocket.DefaultWebSocketServerSession
import io.ktor.websocket.Frame
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.IdentityHashMap

/**
 * Thread-safe registry of connected WebSocket client sessions, including
 * their Sprint-2 authentication state. Keeps [ServerState.clientCount] in
 * sync (total connected clients) and restricts broadcasts to authenticated
 * sessions only.
 */
object ClientSessionManager {

    private const val TAG = "ClientSessionManager"

    /** Per-connection auth bookkeeping. All access is guarded by [mutex]. */
    private class SessionRecord(
        var token: String? = null,
        var authenticated: Boolean = false
    )

    private val mutex = Mutex()

    /** Identity-based map: each webSocket handler uses one session instance. */
    private val sessions = IdentityHashMap<DefaultWebSocketServerSession, SessionRecord>()

    /** Registers a freshly connected session — initially UNAUTHENTICATED. */
    suspend fun registerSession(session: DefaultWebSocketServerSession) {
        val count = mutex.withLock {
            if (!sessions.containsKey(session)) {
                sessions[session] = SessionRecord()
            }
            sessions.size
        }
        ServerState.clientCount.value = count
        LogBus.d(TAG, "Client registered (unauthenticated) — active sessions: $count")
    }

    /** Marks a session as authenticated after a successful PIN handshake. */
    suspend fun authenticateSession(session: DefaultWebSocketServerSession, token: String) {
        mutex.withLock {
            val record = sessions[session]
            if (record != null) {
                record.token = token
                record.authenticated = true
                LogBus.d(TAG, "Session authenticated (token ${token.take(8)}…)")
            } else {
                LogBus.e(TAG, "authenticateSession called for an unknown session")
            }
        }
    }

    suspend fun isAuthenticated(session: DefaultWebSocketServerSession): Boolean =
        mutex.withLock { sessions[session]?.authenticated == true }

    suspend fun remove(session: DefaultWebSocketServerSession) {
        val count = mutex.withLock {
            sessions.remove(session)
            sessions.size
        }
        ServerState.clientCount.value = count
        LogBus.d(TAG, "Client removed — active sessions: $count")
    }

    suspend fun clear() {
        mutex.withLock {
            sessions.clear()
        }
        ServerState.clientCount.value = 0
        LogBus.d(TAG, "All client sessions cleared")
    }

    /**
     * Sends a pre-serialized JSON text frame to every AUTHENTICATED client.
     * Dead/unreachable sessions are dropped from the registry silently —
     * the broadcast itself never throws.
     */
    suspend fun broadcastJson(text: String) {
        val targets = mutex.withLock {
            sessions.entries
                .filter { it.value.authenticated }
                .map { it.key }
        }
        for (session in targets) {
            try {
                session.send(Frame.Text(text))
            } catch (e: Exception) {
                LogBus.e(TAG, "Broadcast failed (${e::class.java.simpleName}: ${e.message}) — dropping dead session")
                remove(session)
            }
        }
    }
}