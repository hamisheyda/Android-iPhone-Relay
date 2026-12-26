package com.relay.bridge.core.protocol

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.util.UUID

/**
 * Envelope for every message exchanged over the Relay Bridge WebSocket.
 *
 * All message-specific data lives inside [payload] as a free-form JsonObject;
 * [type] tells the peer how to interpret it.
 */
@Serializable
data class RelayMessage(
    val type: MessageType,
    val id: String = UUID.randomUUID().toString(),
    val timestamp: Long = System.currentTimeMillis(),
    val payload: JsonObject = JsonObject(emptyMap())
) {

    fun toJson(): String = json.encodeToString(serializer(), this)

    companion object {

        /** Shared, protocol-wide Json configuration. */
        val json: Json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
        }

        /**
         * Parses an incoming wire frame into a [RelayMessage].
         * Returns null on any parse/serialization failure (bad JSON,
         * missing fields, unknown message type enum value, ...).
         */
        fun fromJson(text: String): RelayMessage? = try {
            json.decodeFromString(serializer(), text)
        } catch (e: Exception) {
            null
        }
    }
}