package com.relay.bridge.core.network

import kotlinx.coroutines.flow.MutableStateFlow

/**
 * Singleton observable state of the Relay Bridge server.
 * Written by [RelayServer] / [ClientSessionManager], collected by the UI.
 */
object ServerState {

    /** True while the embedded Ktor server is accepting connections. */
    val isRunning: MutableStateFlow<Boolean> = MutableStateFlow(false)

    /** Number of currently connected WebSocket clients. */
    val clientCount: MutableStateFlow<Int> = MutableStateFlow(0)

    /** Advertised WebSocket endpoint, e.g. "ws://192.168.43.1:8080/ws", or null when stopped. */
    val serverAddress: MutableStateFlow<String?> = MutableStateFlow(null)

    /** Last fatal error message, or null. Cleared on successful (re)start. */
    val lastError: MutableStateFlow<String?> = MutableStateFlow(null)
}