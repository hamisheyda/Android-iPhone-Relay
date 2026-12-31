import SwiftUI

/// Root container: a native TabView hosting the relay connection screen
/// and the SMS messages inbox, with an unread badge on the Messages tab.
struct ContentView: View {

    @EnvironmentObject private var webSocketClient: WebSocketClient

    @State private var selectedTab: Tab = .relay

    /// Number of relayed SMS messages not yet seen on the Messages tab.
    @State private var unreadMessageCount = 0

    /// Message count baseline at the moment the Messages tab was last visible.
    @State private var lastSeenMessageCount = 0

    private enum Tab: Hashable {
        case relay
        case messages
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeScreen()
                .tabItem {
                    Label("Relay", systemImage: "antenna.radiowaves.left.and.right")
                }
                .tag(Tab.relay)

            MessagesView()
                .tabItem {
                    Label("Messages", systemImage: "message.fill")
                }
                .badge(unreadMessageCount > 0 ? unreadMessageCount : nil)
                .tag(Tab.messages)
        }
        .onAppear {
            // Ask early so banners are ready before the first SMS arrives.
            NotificationManager.shared.requestAuthorization()
        }
        .onChange(of: selectedTab) { tab in
            if tab == .messages {
                markMessagesSeen()
            }
        }
        .onChange(of: webSocketClient.receivedMessages.count) { newCount in
            updateUnreadState(newCount: newCount)
        }
    }

    // MARK: - Unread tracking

    private func markMessagesSeen() {
        lastSeenMessageCount = webSocketClient.receivedMessages.count
        unreadMessageCount = 0
    }

    private func updateUnreadState(newCount: Int) {
        // History was cleared — reset the badge baseline.
        guard newCount >= lastSeenMessageCount else {
            lastSeenMessageCount = newCount
            unreadMessageCount = 0
            return
        }

        if selectedTab == .messages {
            markMessagesSeen()
        } else {
            unreadMessageCount = max(0, newCount - lastSeenMessageCount)
        }
    }
}