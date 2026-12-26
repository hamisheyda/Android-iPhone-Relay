import Foundation
import Combine

/// Native URLSessionWebSocketTask-based client for the Relay Bridge server
/// running on the Android hotspot. All UI-facing state is published from the
/// MainActor.
///
/// Protocol flow handled automatically:
///   connect → WELCOME (authRequired) → authenticate(pin:) → AUTH_OK →
///   heartbeat PING/PONG with latency measurement.
@MainActor
public class WebSocketClient: ObservableObject {

    // MARK: - Published state

    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var isAuthenticated: Bool = false
    @Published public private(set) var serverInfo: String?
    @Published public private(set) var latencyMs: Int?
    @Published public private(set) var lastError: String?

    // MARK: - Constants

    private enum Constants {
        static let requestTimeout: TimeInterval = 15
        static let resourceTimeout: TimeInterval = 60
        static let heartbeatInterval: TimeInterval = 15
        static let maxReconnectAttempts = 5
        static let baseReconnectDelay: TimeInterval = 2
        static let maxReconnectDelay: TimeInterval = 10
        static let authFailedCloseCode: UInt16 = 4001
    }

    // MARK: - Private state

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var pendingPings: [String: Int64] = [:]
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var shouldReconnect = false
    private var currentUrl: String?
    private var reconnectAttempts = 0
    private var sessionToken: String?

    // MARK: - Connection lifecycle

    /// Opens the WebSocket connection to the relay server.
    /// Safe to call repeatedly — an existing connection is torn down first.
    public func connect(to urlString: String) {
        reconnectAttempts = 0
        openConnection(urlString: urlString)
    }

    /// Disconnects cleanly and resets all session state. Disables
    /// automatic reconnection.
    public func disconnect() {
        shouldReconnect = false
        tearDown()
        log("CONN", "Disconnected")
    }

    private func openConnection(urlString: String) {
        tearDown()

        guard let url = URL(string: urlString) else {
            lastError = "Invalid URL: \(urlString)"
            log("ERROR", "Invalid URL: \(urlString)")
            return
        }

        currentUrl = urlString
        shouldReconnect = true
        lastError = nil

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = Constants.requestTimeout
        configuration.timeoutIntervalForResource = Constants.resourceTimeout
        configuration.waitsForConnectivity = false

        let session = URLSession(configuration: configuration)
        urlSession = session

        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        log("CONN", "Connecting to \(urlString)")
        startReceiveLoop()
        startHeartbeatLoop()
    }

    /// Cancels tasks, invalidates the session and resets session-scoped
    /// state. Does not touch `lastError` (survives until next connect)
    /// and does not modify `shouldReconnect`.
    private func tearDown() {
        receiveTask?.cancel()
        receiveTask = nil

        heartbeatTask?.cancel()
        heartbeatTask = nil

        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil

        urlSession?.invalidateAndCancel()
        urlSession = nil

        isConnected = false
        isAuthenticated = false
        serverInfo = nil
        sessionToken = nil
        pendingPings.removeAll()
        latencyMs = nil
    }

    // MARK: - Protocol actions

    /// Sends an AUTH_REQUEST carrying the 6-digit pairing PIN shown in the
    /// Android app. Must be called while connected.
    public func authenticate(pin: String) {
        guard isConnected else {
            lastError = "Not connected to a relay server"
            log("AUTH", "Cannot authenticate — not connected")
            return
        }

        let message = RelayMessage(
            type: .AUTH_REQUEST,
            id: "auth-\(UUID().uuidString.prefix(8))",
            payload: ["pin": .string(pin)]
        )

        guard send(message) else {
            lastError = "Failed to send AUTH_REQUEST"
            return
        }

        log("AUTH", "AUTH_REQUEST sent (id: \(message.id))")
    }

    /// Sends a PING and records the send time so the matching PONG can be
    /// used to compute round-trip latency.
    public func sendPing() {
        guard isConnected else {
            log("PING", "Cannot ping — not connected")
            return
        }
        guard isAuthenticated else {
            log("PING", "Cannot ping — not authenticated yet")
            return
        }

        let id = "ping-\(UUID().uuidString.prefix(8))"
        let sentAt = Int64(Date().timeIntervalSince1970 * 1000)
        pendingPings[id] = sentAt

        let message = RelayMessage(type: .PING, id: id)

        guard send(message) else {
            pendingPings.removeValue(forKey: id)
            return
        }

        log("PING", "PING sent (id: \(id))")
    }

    // MARK: - Sending

    @discardableResult
    private func send(_ message: RelayMessage) -> Bool {
        guard let json = message.encodeToJson() else {
            log("SEND", "Failed to encode \(message.type.rawValue) message")
            return false
        }

        guard let task = webSocketTask else {
            log("SEND", "No active WebSocket task")
            return false
        }

        task.send(.string(json)) { [weak self] error in
            guard let error = error else { return }
            let description = error.localizedDescription
            Task { @MainActor [weak self] in
                self?.log("SEND", "Send failed: \(description)")
            }
        }

        log("OUT", json)
        return true
    }

    // MARK: - Receive loop

    private func startReceiveLoop() {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self, let task = self.webSocketTask else { break }

                do {
                    let message = try await task.receive()
                    await self.handleReceived(message)
                } catch {
                    if !Task.isCancelled {
                        await self.handleDisconnect(error: error)
                    }
                    break
                }
            }
        }
    }

    private func handleReceived(_ message: URLSessionWebSocketTask.Message) async {
        switch message {
        case .string(let text):
            log("IN", text)
            guard let relayMessage = RelayMessage.decodeFromJson(text) else {
                log("PROTO", "Failed to decode incoming JSON message")
                return
            }
            handleProtocolMessage(relayMessage)

        case .data(let data):
            log("IN", "[binary frame: \(data.count) bytes — ignored in current sprint]")

        @unknown default:
            log("PROTO", "Unknown WebSocket frame type received")
        }
    }

    private func handleProtocolMessage(_ message: RelayMessage) {
        switch message.type {

        case .WELCOME:
            let device = message.payload["device"]?.stringValue ?? "Unknown Device"
            let authRequired = message.payload["authRequired"]?.boolValue ?? false
            serverInfo = device
            isConnected = true
            reconnectAttempts = 0

            log("WELCOME", "Server: \(device) — auth required: \(authRequired)")

            if !authRequired {
                isAuthenticated = true
                log("WELCOME", "Server does not require a PIN — auto-authenticated")
            }

        case .AUTH_OK:
            let token = message.payload["token"]?.stringValue
            sessionToken = token
            isAuthenticated = true
            reconnectAttempts = 0

            log("AUTH", "AUTH_OK — session authenticated (token: \(token?.prefix(8) ?? "none")…)")

        case .AUTH_FAILED:
            let reason = message.payload["reason"]?.stringValue ?? "unknown"
            log("AUTH", "AUTH_FAILED — reason: \(reason)")
            lastError = "Invalid PIN"
            disconnect()

        case .PONG:
            let sentAt = pendingPings.removeValue(forKey: message.id) ?? message.timestamp
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let rtt = max(0, now - sentAt)
            latencyMs = Int(rtt)
            log("PONG", "Round-trip latency: \(rtt) ms (id: \(message.id))")

        case .ERROR:
            let reason = message.payload["reason"]?.stringValue ?? "unknown"
            log("ERROR", "Server error: \(reason)")
            lastError = "Server: \(reason)"

        default:
            log("PROTO", "Unhandled message type: \(message.type.rawValue)")
        }
    }

    // MARK: - Disconnect handling & reconnection

    private func handleDisconnect(error: Error) async {
        // Server-initiated authentication failure (close code 4001):
        // never auto-retry — the user must re-enter the PIN.
        let closeCode = webSocketTask?.closeCode.rawValue ?? 0
        if closeCode == Constants.authFailedCloseCode {
            lastError = "Authentication failed — connection closed by server"
            log("CONN", "Server closed connection with auth failure code 4001")
            shouldReconnect = false
            tearDown()
            return
        }

        let description = error.localizedDescription
        log("CONN", "Connection lost: \(description)")

        tearDown()
        lastError = description

        guard shouldReconnect, currentUrl != nil else { return }

        guard reconnectAttempts < Constants.maxReconnectAttempts else {
            lastError = "Connection lost — gave up after \(Constants.maxReconnectAttempts) attempts"
            log("CONN", "Max reconnect attempts reached — giving up")
            return
        }

        reconnectAttempts += 1
        let delay = min(
            Constants.baseReconnectDelay * Double(reconnectAttempts),
            Constants.maxReconnectDelay
        )

        log("CONN", "Reconnecting in \(Int(delay)) s (attempt \(reconnectAttempts)/\(Constants.maxReconnectAttempts))")

        do {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        } catch {
            return // Sleep cancelled (e.g. the user disconnected meanwhile).
        }

        guard shouldReconnect, let url = currentUrl else { return }

        log("CONN", "Reconnecting to \(url)")
        openConnection(urlString: url)
    }

    // MARK: - Heartbeat

    private func startHeartbeatLoop() {
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Constants.heartbeatInterval * 1_000_000_000))
                guard !Task.isCancelled, let self = self else { break }
                if self.isConnected && self.isAuthenticated {
                    self.sendPing()
                }
            }
        }
    }

    // MARK: - Logging

    private func log(_ tag: String, _ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        print("[\(timestamp)] [RelayWS/\(tag)] \(message)")
    }

    // MARK: - Deinit

    deinit {
        receiveTask?.cancel()
        heartbeatTask?.cancel()
        webSocketTask?.cancel(with: .abnormalClosure, reason: nil)
        urlSession?.invalidateAndCancel()
    }
}