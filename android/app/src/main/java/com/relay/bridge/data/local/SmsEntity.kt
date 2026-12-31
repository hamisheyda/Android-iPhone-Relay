package com.relay.bridge.data.local

import androidx.room.Entity
import androidx.room.PrimaryKey

/**
 * A single SMS message stored locally by Relay Bridge.
 * Incoming messages are persisted here before being relayed to
 * authenticated WebSocket clients.
 */
@Entity(tableName = "sms_messages")
data class SmsEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val sender: String,
    val body: String,
    val timestamp: Long = System.currentTimeMillis(),
    val isIncoming: Boolean = true,
    val isRead: Boolean = false,
    val relayedSuccessfully: Boolean = false
)