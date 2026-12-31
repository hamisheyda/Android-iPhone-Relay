package com.relay.bridge.core.protocol

/**
 * Wire protocol message types for the Relay Bridge connection between the
 * Android host (this app) and paired clients (iPhone / test tools).
 *
 * The entry names are part of the wire contract (serialized by name via
 * kotlinx.serialization). Do NOT rename or remove existing entries —
 * only append new ones at the end.
 *
 * Sprint 4.2 appended [SMS_RECEIVED]: an incoming SMS intercepted on the
 * Android host and relayed to all authenticated clients.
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
    DTMF_SEND,
    SMS_RECEIVED
}