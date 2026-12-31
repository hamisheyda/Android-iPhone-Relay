import Foundation

public enum MessageType: String, Codable, CaseIterable {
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
    case SEND_SMS
    case SMS_SENT_STATUS
    case ANSWER_CALL
    case REJECT_CALL
    case END_CALL
    case START_CALL
    case CALL_OUTGOING_STARTED
}