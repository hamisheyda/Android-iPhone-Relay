import SwiftUI
import UIKit

// MARK: - Connection state

private enum ConnectionState {
    case offline
    case connecting
    case pairing
    case online

    var title: String {
        switch self {
        case .online: return "Connected"
        case .pairing: return "Pairing…"
        case .connecting: return "Connecting"
        case .offline: return "Offline"
        }
    }

    var color: Color {
        switch self {
        case .online: return .green
        case .pairing: return .orange
        case .connecting: return .orange
        case .offline: return .gray
        }
    }
}

// MARK: - Event log

@MainActor
private final class EventLog: ObservableObject {

    struct Event: Identifiable {
        let id = UUID()
        let time: Date
        let symbol: String
        let message: String
        let isError: Bool
    }

    private static let maxEvents = 150

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    @Published private(set) var events: [Event] = []

    func append(_ message: String, symbol: String = "circle.fill", isError: Bool = false) {
        events.insert(Event(time: Date(), symbol: symbol, message: message, isError: isError), at: 0)
        if events.count > Self.maxEvents {
            events.removeLast(events.count - Self.maxEvents)
        }
    }

    func clear() {
        events.removeAll()
    }

    static func formatTime(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
}

// MARK: - HomeScreen

struct HomeScreen: View {

    @EnvironmentObject private var webSocketClient: WebSocketClient
    @StateObject private var eventLog = EventLog()

    @State private var showScannerSheet = false
    @State private var showManualConnection = false
    @State private var serverIp = "192.168.43.1"
    @State private var serverPort = "8080"
    @State private var pairingPin = ""
    @State private var pendingPin: String?
    @State private var connectedUrl: String?
    @State private var isAttemptingConnection = false

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusHeroCard
                    quickConnectionCard
                    heartbeatCard
                    eventConsoleCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle("Relay Bridge")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    StatusPill(state: connectionState)
                }
            }
            .sheet(isPresented: $showScannerSheet) {
                scannerSheet
            }
            .onAppear(perform: handleAppear)
            .onChange(of: webSocketClient.isConnected, perform: handleConnectionChange)
            .onChange(of: webSocketClient.isAuthenticated, perform: handleAuthChange)
            .onChange(of: webSocketClient.serverInfo, perform: handleServerInfoChange)
            .onChange(of: webSocketClient.latencyMs, perform: handleLatencyChange)
            .onChange(of: webSocketClient.lastError, perform: handleLastErrorChange)
        }
    }

    // MARK: - Derived state

    private var connectionState: ConnectionState {
        if webSocketClient.isConnected {
            return webSocketClient.isAuthenticated ? .online : .pairing
        }
        if isAttemptingConnection {
            return .connecting
        }
        return .offline
    }

    private var isBroadcastActive: Bool {
        connectionState == .online || connectionState == .pairing || connectionState == .connecting
    }

    private var heroSymbolName: String {
        switch connectionState {
        case .online: return "wifi"
        case .pairing: return "lock.open"
        case .connecting: return "dot.radiowaves.left.and.right"
        case .offline: return "wifi.slash"
        }
    }

    private var heroTitle: String {
        switch connectionState {
        case .online: return "Connected"
        case .pairing: return "Pairing Required"
        case .connecting: return "Connecting…"
        case .offline: return "Disconnected"
        }
    }

    private var heroSubtitle: String {
        switch connectionState {
        case .online:
            return "Connected to \(webSocketClient.serverInfo ?? "Relay Server")"
        case .pairing:
            return pendingPin != nil
                ? "Verifying pairing PIN…"
                : "This server requires a pairing PIN"
        case .connecting:
            return connectedUrl.map { "Connecting to \($0)" } ?? "Searching for the relay server…"
        case .offline:
            return webSocketClient.lastError
                ?? "Scan the QR code on your Android phone to begin."
        }
    }

    // MARK: - Cards

    private var statusHeroCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(connectionState.color.opacity(0.12))
                    .frame(width: 120, height: 120)

                if isBroadcastActive {
                    PulsingRing(color: connectionState.color)
                }

                PulsingSymbol(
                    systemName: heroSymbolName,
                    color: connectionState.color,
                    isPulsing: isBroadcastActive
                )
            }
            .frame(height: 150)

            VStack(spacing: 6) {
                Text(heroTitle)
                    .font(.title2.weight(.bold))

                Text(heroSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let url = connectedUrl, webSocketClient.isConnected {
                Text(url)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 24)
            }

            if let latency = webSocketClient.latencyMs, connectionState == .online {
                BadgeChip(systemImage: "speedometer", text: "\(latency) ms", color: .green)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .background(cardBackground)
    }

    private var quickConnectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Quick Connection", systemImage: "qrcode.viewfinder")
                .font(.headline)
                .symbolRenderingMode(.hierarchical)

            Button {
                showScannerSheet = true
            } label: {
                Label("Scan QR Code", systemImage: "camera.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Scan pairing QR code")

            DisclosureGroup(isExpanded: $showManualConnection) {
                manualConnectionFields
            } label: {
                Label("Manual Connection", systemImage: "keyboard")
                    .font(.subheadline.weight(.semibold))
            }

            if webSocketClient.isConnected || isAttemptingConnection {
                Button(role: .destructive) {
                    disconnectFromServer()
                } label: {
                    Label("Disconnect", systemImage: "wifi.slash")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .accessibilityLabel("Disconnect from relay server")
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private var manualConnectionFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Server IP")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("192.168.43.1", text: $serverIp)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(fieldBackground)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Port")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("8080", text: $serverPort)
                        .keyboardType(.numberPad)
                        .padding(10)
                        .background(fieldBackground)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Pairing PIN")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("6-digit PIN", text: pinBinding)
                    .keyboardType(.numberPad)
                    .padding(10)
                    .background(fieldBackground)
            }

            Button {
                connectManual()
            } label: {
                Label("Connect & Pair", systemImage: "personalhotspot")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isManualInputValid)
            .accessibilityLabel("Connect and pair with the relay server")
        }
        .padding(.top, 10)
    }

    private var heartbeatCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Testing & Heartbeat", systemImage: "waveform.path.ecg")
                .font(.headline)
                .symbolRenderingMode(.hierarchical)

            HStack {
                Button {
                    webSocketClient.sendPing()
                    eventLog.append("PING sent manually", symbol: "bolt.horizontal")
                } label: {
                    Label("Send PING", systemImage: "bolt.horizontal")
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!webSocketClient.isAuthenticated)
                .accessibilityLabel("Send protocol ping")

                Spacer()

                if let latency = webSocketClient.latencyMs {
                    Text("\(latency) ms")
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Text("An automatic heartbeat runs every 15 seconds while paired.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(cardBackground)
    }

    private var eventConsoleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Activity", systemImage: "list.bullet.rectangle")
                    .font(.headline)
                    .symbolRenderingMode(.hierarchical)

                Spacer()

                Button {
                    eventLog.clear()
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Clear event console")
            }

            if eventLog.events.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("No events yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 110)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(eventLog.events) { event in
                            EventRow(event: event)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 300)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: - Sheet

    private var scannerSheet: some View {
        NavigationStack {
            QRScannerView { wsUrl, pin in
                showScannerSheet = false
                eventLog.append("Pairing QR code scanned", symbol: "qrcode")
                connectAndPair(urlString: wsUrl, pin: pin)
            }
            .navigationTitle("Scan QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        showScannerSheet = false
                    }
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    // MARK: - Field helpers

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(UIColor.tertiarySystemFill))
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color(UIColor.secondarySystemGroupedBackground))
    }

    private var pinBinding: Binding<String> {
        Binding<String>(
            get: { pairingPin },
            set: { newValue in
                pairingPin = String(newValue.filter { $0.isNumber }.prefix(6))
            }
        )
    }

    private var isManualInputValid: Bool {
        let ip = serverIp.trimmingCharacters(in: .whitespaces)
        guard !ip.isEmpty,
              let portValue = Int(serverPort),
              (1...65535).contains(portValue),
              pairingPin.count == 6
        else { return false }
        return true
    }

    // MARK: - Actions

    private func connectAndPair(urlString: String, pin: String) {
        pendingPin = pin
        connectedUrl = urlString
        isAttemptingConnection = true
        eventLog.append("Connecting to \(urlString)", symbol: "dot.radiowaves.left.and.right")
        webSocketClient.connect(to: urlString)
    }

    private func connectManual() {
        let ip = serverIp.trimmingCharacters(in: .whitespaces)
        let urlString = "ws://\(ip):\(serverPort)/ws"
        connectAndPair(urlString: urlString, pin: pairingPin)
    }

    private func disconnectFromServer() {
        isAttemptingConnection = false
        pendingPin = nil
        webSocketClient.disconnect()
    }

    // MARK: - Change handlers

    private func handleAppear() {
        if eventLog.events.isEmpty {
            eventLog.append("Relay Bridge started — scan the QR code to pair", symbol: "sparkles")
        }
    }

    private func handleConnectionChange(_ connected: Bool) {
        if connected {
            isAttemptingConnection = false
            eventLog.append("Connected to relay server", symbol: "checkmark.circle.fill")
            if let pin = pendingPin, !webSocketClient.isAuthenticated {
                eventLog.append("Sending pairing PIN…", symbol: "key.fill")
                webSocketClient.authenticate(pin: pin)
            }
        } else {
            pendingPin = nil
            eventLog.append(
                "Disconnected from relay server",
                symbol: "wifi.slash",
                isError: webSocketClient.lastError != nil
            )
        }
    }

    private func handleAuthChange(_ authenticated: Bool) {
        if authenticated {
            pendingPin = nil
            eventLog.append("Authenticated — pairing complete", symbol: "checkmark.seal.fill")
        }
    }

    private func handleServerInfoChange(_ info: String?) {
        if let info = info {
            eventLog.append("Server: \(info)", symbol: "iphone")
        }
    }

    private func handleLatencyChange(_ latency: Int?) {
        if let latency = latency {
            eventLog.append("Heartbeat PONG — \(latency) ms round trip", symbol: "speedometer")
        }
    }

    private func handleLastErrorChange(_ error: String?) {
        if let error = error {
            isAttemptingConnection = false
            eventLog.append(error, symbol: "exclamationmark.triangle.fill", isError: true)
        }
    }
}

// MARK: - Status pill

private struct StatusPill: View {

    let state: ConnectionState

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.color)
                .frame(width: 8, height: 8)

            Text(state.title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(state.color.opacity(0.15)))
        .accessibilityLabel("Connection status: \(state.title)")
    }
}

// MARK: - Hero card symbols

private struct PulsingSymbol: View {

    let systemName: String
    let color: Color
    let isPulsing: Bool

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 52, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(color)
            .scaleEffect(isPulsing ? 1.08 : 1.0)
            .animation(
                isPulsing
                    ? .easeInOut(duration: 1.0).repeatForever(autoreverses: true)
                    : .easeInOut(duration: 0.25),
                value: isPulsing
            )
    }
}

private struct PulsingRing: View {

    let color: Color
    @State private var animate = false

    var body: some View {
        Circle()
            .stroke(color.opacity(0.4), lineWidth: 1.5)
            .frame(width: 110, height: 110)
            .scaleEffect(animate ? 1.35 : 1.0)
            .opacity(animate ? 0.0 : 0.6)
            .onAppear { animate = true }
            .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false), value: animate)
    }
}

// MARK: - Badge chip

private struct BadgeChip: View {

    let systemImage: String
    let text: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(color.opacity(0.12)))
            .foregroundStyle(color)
    }
}

// MARK: - Event row

private struct EventRow: View {

    let event: EventLog.Event

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: event.symbol)
                .font(.subheadline)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(event.isError ? Color.red : Color.accentColor)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(EventLog.formatTime(event.time))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)

                Text(event.message)
                    .font(.footnote)
                    .foregroundStyle(event.isError ? Color.red : Color.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}