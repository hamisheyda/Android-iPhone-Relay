package com.relay.bridge.core.protocol

/**
 * Wire protocol message types for the Relay Bridge connection between the
 * Android host (this app) and the iPhone client.
 *
 * The entry names are part of the wire contract (serialized by name via
 * kotlinx.serialization). Do NOT rename or reorder existing entries —
 * only append new ones at the end.
 */
enum class MessageType {
    PING,
    PONG,
    WELCOME,
    ERROR,
    AUTH_REQUEST,
    AUTH_OK,
    AUTH_FAILED,
    SMS_NEW,
    SMS_SEND,
    SMS_SENT,
    SMS_FAILED,
    CALL_INCOMING,
    CALL_ACCEPTED,
    CALL_ENDED,
    CALL_STATE,
    AUDIO_FRAME,
    CONTACT_SYNC,
    STATUS_UPDATE,
    USSD_REQUEST,
    USSD_RESPONSE,
    DTMF_SEND
}