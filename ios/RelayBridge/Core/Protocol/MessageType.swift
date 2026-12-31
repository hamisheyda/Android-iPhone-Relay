import Foundation

/// Wire protocol message types for the Relay Bridge connection between
/// the Android host and this iOS client.
///
/// The raw values are part of the wire contract (serialized as exact
/// strings). Do NOT rename or remove existing cases — only append new
/// ones at the end.
///
/// Sprint 4.2/4.3 appended [SMS_RECEIVED]: an incoming SMS intercepted on
/// the Android host and relayed to all authenticated clients.
public enum MessageType: String, Codable {
    case PING
    case PONG
    case WELCOME
    case ERROR
    case AUTH_REQUEST
    case AUTH_OK
    case AUTH_FAILED
    case SMS_NEW
    case SMS_SEND
    case SMS_SENT
    case SMS_FAILED
    case CALL_INCOMING
    case CALL_ACCEPTED
    case CALL_ENDED
    case CALL_STATE
    case AUDIO_FRAME
    case CONTACT_SYNC
    case STATUS_UPDATE
    case USSD_REQUEST
    case USSD_RESPONSE
    case DTMF_SEND
    case SMS_RECEIVED
}