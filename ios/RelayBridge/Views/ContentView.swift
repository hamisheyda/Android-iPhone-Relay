import SwiftUI

struct ContentView: View {

    @StateObject private var client = WebSocketClient.shared
    @State private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeScreen()
                .environmentObject(client)
                .tabItem {
                    Label("Relay", systemImage: "antenna.radiowaves.left.and.right")
                }
                .tag(0)

            MessagesView()
                .environmentObject(client)
                .tabItem {
                    Label("Messages", systemImage: "message.fill")
                }
                .badge(selectedTab == 1 ? 0 : client.receivedMessages.count)
                .tag(1)

            KeypadView()
                .environmentObject(client)
                .tabItem {
                    Label("Keypad", systemImage: "circle.grid.3x3.fill")
                }
                .tag(2)
        }
        .onAppear {
            NotificationManager.shared.requestAuthorization()
        }
    }
}