import Foundation
import SwiftUI
import UIKit

@MainActor
final class WebSocketClient: ObservableObject {

    static let shared = WebSocketClient()

    @Published var isConnected: Bool = false
    @Published var isAuthenticated: Bool = false
    @Published var serverInfo: String? = nil
    @Published var latencyMs: Int? = nil
    @Published var lastError: String? = nil
    @Published var receivedMessages: [SMSMessage] = []
    @Published var lastSentStatus: (clientMessageId: String, success: Bool, error: String?)? = nil

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var pingTimer: Timer?
    private var pingSentTime: Date?
    private var currentUrl: URL?
    private var currentPin: String?
    private var reconnectAttempts = 0
    private var isManualDisconnect = false
    private let maxReconnectAttempts = 5

    init() {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        self.urlSession = URLSession(configuration: config)
    }

    func connect(to url: URL, pin: String? = nil) {
        disconnect()

        self.currentUrl = url
        self.currentPin = pin
        self.isManualDisconnect = false
        self.reconnectAttempts = 0
        self.lastError = nil

        let task = urlSession?.webSocketTask(with: url)
        self.webSocketTask = task
        task?.resume()

        listenForMessages()
    }

    func connect(to urlString: String, pin: String? = nil) {
        guard let url = URL(string: urlString) else {
            lastError = "Invalid server address: \(urlString)"
            return
        }
        connect(to: url, pin: pin)
    }

    func disconnect() {
        isManualDisconnect = true
        stopHeartbeat()
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        isConnected = false
        isAuthenticated = false
        serverInfo = nil
        latencyMs = nil
    }

    func authenticate(pin: String) {
        guard isConnected else {
            lastError = "Cannot authenticate: WebSocket is not connected"
            return
        }

        let payload: [String: Any] = ["pin": pin]
        let message: [String: Any] = [
            "type": "AUTH_REQUEST",
            "id": UUID().uuidString,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000),
            "payload": payload
        ]

        sendJson(message)
    }

    func sendPing() {
        guard isConnected, isAuthenticated else { return }

        let message: [String: Any] = [
            "type": "PING",
            "id": UUID().uuidString,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000),
            "payload": [:] as [String: Any]
        ]

        pingSentTime = Date()
        sendJson(message)
    }

    func sendSMS(recipient: String, body: String) {
        guard isConnected, isAuthenticated else {
            lastError = "Cannot send SMS: Server disconnected or not paired"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }

        let trimmedRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedRecipient.isEmpty, !trimmedBody.isEmpty else {
            lastError = "Recipient and message body cannot be blank"
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }

        let clientMessageId = UUID().uuidString
        let timestamp = Int64(Date().timeIntervalSince1970 * 1000)

        let frame: [String: Any] = [
            "type": "SEND_SMS",
            "id": clientMessageId,
            "timestamp": timestamp,
            "payload": [
                "recipient": trimmedRecipient,
                "body": trimmedBody
            ]
        ]

        sendJson(frame)

        let optimisticMessage = SMSMessage(
            id: Int(Date().timeIntervalSince1970),
            sender: trimmedRecipient,
            body: trimmedBody,
            timestamp: timestamp,
            isOutgoing: true
        )

        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            receivedMessages.append(optimisticMessage)
            if receivedMessages.count > 300 {
                receivedMessages.removeFirst()
            }
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func sendStartCall(recipient: String) {
        guard isConnected, isAuthenticated else {
            lastError = "Cannot start call: Server is disconnected or unauthorized"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }

        let frame: [String: Any] = [
            "type": "START_CALL",
            "id": UUID().uuidString,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000),
            "payload": [
                "recipient": recipient
            ]
        ]

        sendJson(frame)
        print("[WebSocketClient] Dispatched START_CALL for recipient: \(recipient)")
    }

    func sendAnswerCall(callId: String) {
        guard isConnected, isAuthenticated else {
            print("[WebSocketClient] Cannot answer call: Disconnected or unauthorized")
            return
        }

        let frame: [String: Any] = [
            "type": "ANSWER_CALL",
            "id": UUID().uuidString,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000),
            "payload": [
                "callId": callId
            ]
        ]

        sendJson(frame)
        print("[WebSocketClient] Dispatched ANSWER_CALL for callId: \(callId)")
    }

    func sendRejectCall(callId: String) {
        guard isConnected, isAuthenticated else {
            print("[WebSocketClient] Cannot reject call: Disconnected or unauthorized")
            return
        }

        let frame: [String: Any] = [
            "type": "REJECT_CALL",
            "id": UUID().uuidString,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000),
            "payload": [
                "callId": callId
            ]
        ]

        sendJson(frame)
        print("[WebSocketClient] Dispatched REJECT_CALL for callId: \(callId)")
    }

    func clearMessages() {
        withAnimation {
            receivedMessages.removeAll()
        }
    }

    private func sendJson(_ dictionary: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dictionary),
              let string = String(data: data, encoding: .utf8) else {
            lastError = "Failed to encode outgoing WebSocket JSON"
            return
        }

        webSocketTask?.send(.string(string)) { [weak self] error in
            if let error = error {
                Task { @MainActor in
                    self?.lastError = "WebSocket send error: \(error.localizedDescription)"
                }
            }
        }
    }

    private func listenForMessages() {
        webSocketTask?.receive { [weak self] result in
            Task { @MainActor in
                guard let self = self else { return }

                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        self.handleIncomingText(text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            self.handleIncomingText(text)
                        }
                    @unknown default:
                        break
                    }
                    self.listenForMessages()

                case .failure(let error):
                    if !self.isManualDisconnect {
                        self.handleConnectionFailure(error)
                    }
                }
            }
        }
    }

    private func handleIncomingText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else {
            return
        }

        switch type {
        case "WELCOME":
            isConnected = true
            reconnectAttempts = 0
            if let payload = json["payload"] as? [String: Any] {
                let device = payload["device"] as? String ?? "Android Device"
                let version = payload["serverVersion"] as? String ?? "0.1.0"
                serverInfo = "\(device) (v\(version))"

                let authRequired = payload["authRequired"] as? Bool ?? true
                if authRequired, let pin = currentPin, !pin.isEmpty {
                    authenticate(pin: pin)
                } else if !authRequired {
                    isAuthenticated = true
                    startHeartbeat()
                }
            }

        case "AUTH_OK":
            isAuthenticated = true
            lastError = nil
            startHeartbeat()
            sendPing()
            UINotificationFeedbackGenerator().notificationOccurred(.success)

        case "AUTH_FAILED":
            isAuthenticated = false
            let reason = (json["payload"] as? [String: Any])?["reason"] as? String ?? "Authentication failed"
            lastError = "Pairing failed: \(reason)"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            disconnect()

        case "PONG":
            if let sent = pingSentTime {
                latencyMs = Int(Date().timeIntervalSince(sent) * 1000)
            }

        case "SMS_RECEIVED":
            if let payload = json["payload"] as? [String: Any],
               let payloadData = try? JSONSerialization.data(withJSONObject: payload),
               let sms = try? JSONDecoder().decode(SMSMessage.self, from: payloadData) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    receivedMessages.append(sms)
                    if receivedMessages.count > 300 {
                        receivedMessages.removeFirst()
                    }
                }
                NotificationManager.shared.showSmsNotification(for: sms)
            }

        case "SMS_SENT_STATUS":
            if let payload = json["payload"] as? [String: Any] {
                let clientMsgId = payload["clientMessageId"] as? String ?? ""
                let success = payload["success"] as? Bool ?? false
                let error = payload["error"] as? String

                lastSentStatus = (clientMsgId, success, error)

                let feedback = UINotificationFeedbackGenerator()
                if success {
                    feedback.notificationOccurred(.success)
                } else {
                    feedback.notificationOccurred(.error)
                    lastError = error ?? "SMS sending failed on Android"
                }
            }

        case "CALL_INCOMING":
            if let payload = json["payload"] as? [String: Any] {
                let callId = payload["callId"] as? String ?? UUID().uuidString
                let callerNumber = payload["callerNumber"] as? String ?? "Unknown"
                let callerName = payload["callerName"] as? String

                CallKitManager.shared.reportIncomingCall(
                    callId: callId,
                    callerNumber: callerNumber,
                    callerName: callerName
                )
            }

        case "CALL_OUTGOING_STARTED":
            if let payload = json["payload"] as? [String: Any] {
                let callId = payload["callId"] as? String ?? ""
                let recipient = payload["recipient"] as? String ?? ""
                if !callId.isEmpty {
                    CallKitManager.shared.handleOutgoingCallStarted(callId: callId, recipient: recipient)
                }
            }

        case "CALL_ENDED":
            if let payload = json["payload"] as? [String: Any] {
                let callId = payload["callId"] as? String ?? ""
                if !callId.isEmpty {
                    CallKitManager.shared.reportCallEnded(callId: callId, reason: .remoteEnded)
                }
            }

        case "ERROR":
            if let payload = json["payload"] as? [String: Any] {
                let reason = payload["reason"] as? String ?? "Unknown error"
                lastError = "Server Error: \(reason)"
            }

        default:
            break
        }
    }

    private func handleConnectionFailure(_ error: Error) {
        isConnected = false
        isAuthenticated = false
        stopHeartbeat()

        if reconnectAttempts < maxReconnectAttempts, let url = currentUrl {
            reconnectAttempts += 1
            let delay = min(Double(reconnectAttempts) * 2.0, 10.0)
            lastError = "Reconnecting in \(Int(delay))s (Attempt \(reconnectAttempts)/\(maxReconnectAttempts))..."

            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, !self.isManualDisconnect else { return }
                self.connect(to: url, pin: self.currentPin)
            }
        } else {
            lastError = "Disconnected: \(error.localizedDescription)"
        }
    }

    private func startHeartbeat() {
        stopHeartbeat()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sendPing()
            }
        }
    }

    private func stopHeartbeat() {
        pingTimer?.invalidate()
        pingTimer = nil
    }
}