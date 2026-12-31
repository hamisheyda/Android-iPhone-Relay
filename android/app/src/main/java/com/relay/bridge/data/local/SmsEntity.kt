package com.relay.bridge.data.local

import androidx.room.Entity
import androidx.room.PrimaryKey

@Entity(tableName = "sms_messages")
data class SmsEntity(
    @PrimaryKey(autoGenerate = true)
    val id: Long = 0L,
    val sender: String,
    val body: String,
    val timestamp: Long,
    val isIncoming: Boolean = true,
    val isOutgoing: Boolean = false,
    val isRead: Boolean = false,
    val relayedSuccessfully: Boolean = false
)