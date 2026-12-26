import Foundation

/// Wire protocol message types for the Relay Bridge connection between
/// the Android host and this iOS client.
///
/// The raw values are part of the wire contract (serialized as exact
/// strings). Do NOT rename existing cases — only append new ones at the end.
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
}