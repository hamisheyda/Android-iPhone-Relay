package com.relay.bridge.ui.home

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import androidx.lifecycle.ViewModel
import com.relay.bridge.core.network.ServerState
import com.relay.bridge.core.util.LogBus
import com.relay.bridge.service.RelayService
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Thin ViewModel that re-exposes the global [ServerState] / [LogBus]
 * flows to the UI and delegates server control to [RelayService].
 */
class HomeViewModel : ViewModel() {

    val isRunning: StateFlow<Boolean> = ServerState.isRunning.asStateFlow()

    val clientCount: StateFlow<Int> = ServerState.clientCount.asStateFlow()

    val serverAddress: StateFlow<String?> = ServerState.serverAddress.asStateFlow()

    val lastError: StateFlow<String?> = ServerState.lastError.asStateFlow()

    val logs: StateFlow<List<LogBus.LogEntry>> = LogBus.logs

    fun startServer(context: Context) {
        val intent = Intent(context, RelayService::class.java).apply {
            action = RelayService.ACTION_START
        }
        ContextCompat.startForegroundService(context, intent)
    }

    fun stopServer(context: Context) {
        val intent = Intent(context, RelayService::class.java).apply {
            action = RelayService.ACTION_STOP
        }
        context.startService(intent)
    }

    fun clearLogs() {
        LogBus.clear()
    }
}