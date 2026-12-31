import SwiftUI

@main
struct RelayBridgeApp: App {

    @StateObject private var webSocketClient = WebSocketClient()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(webSocketClient)
        }
    }
}