package com.relay.bridge.core.network

import android.os.Build
import com.relay.bridge.core.util.LogBus
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.CopyOnWriteArraySet

/**
 * Owns the pairing secrets for Sprint 2:
 *  - a secure random 6-digit PIN, regenerated on demand,
 *  - the QR payload contract (`ws` / `pin` / `device`),
 *  - a thread-safe registry of currently authenticated session tokens.
 */
object PairingManager {

    private const val TAG = "PairingManager"
    private const val PIN_FORMAT = "%06d"

    private val secureRandom = SecureRandom()
    private val authenticatedSessions = CopyOnWriteArraySet<String>()

    /** Current 6-digit pairing PIN (e.g. "849201"). Securely generated on first access. */
    val currentPin: MutableStateFlow<String> = MutableStateFlow(generateSecurePin())

    /** Generates and publishes a fresh 6-digit PIN. */
    fun regeneratePin(): String {
        val newPin = generateSecurePin()
        currentPin.value = newPin
        LogBus.d(TAG, "Pairing PIN regenerated")
        return newPin
    }

    /**
     * Validates a PIN submitted by a client.
     * Uses a constant-time comparison to avoid timing side channels.
     */
    fun validatePin(inputPin: String): Boolean {
        if (inputPin.isBlank()) return false
        val expected = currentPin.value.toByteArray(Charsets.UTF_8)
        val provided = inputPin.trim().toByteArray(Charsets.UTF_8)
        return MessageDigest.isEqual(expected, provided)
    }

    /**
     * QR payload contract:
     * {"ws":"<serverAddress>","pin":"<pin>","device":"<manufacturer> <model>"}
     */
    fun getQrPayload(serverAddress: String): String = buildJsonObject {
        put("ws", serverAddress)
        put("pin", currentPin.value)
        put("device", "${Build.MANUFACTURER} ${Build.MODEL}")
    }.toString()

    // ---------- Authenticated session tracking (thread-safe) ----------

    fun markSessionAuthenticated(sessionToken: String) {
        if (authenticatedSessions.add(sessionToken)) {
            LogBus.d(TAG, "Session authenticated — total authenticated sessions: ${authenticatedSessions.size}")
        }
    }

    fun isSessionAuthenticated(sessionToken: String): Boolean =
        authenticatedSessions.contains(sessionToken)

    fun revokeSession(sessionToken: String) {
        if (authenticatedSessions.remove(sessionToken)) {
            LogBus.d(TAG, "Session revoked — total authenticated sessions: ${authenticatedSessions.size}")
        }
    }

    fun authenticatedSessionCount(): Int = authenticatedSessions.size

    fun clearAuthenticatedSessions() {
        authenticatedSessions.clear()
        LogBus.d(TAG, "All authenticated sessions cleared")
    }

    private fun generateSecurePin(): String = PIN_FORMAT.format(secureRandom.nextInt(1_000_000))
}