package com.relay.bridge.core.util

import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.time.LocalTime
import java.time.format.DateTimeFormatter

/**
 * Reactive, UI-observable in-app log bus.
 * Every entry is mirrored to logcat and kept in a newest-first,
 * capped [StateFlow] so Compose screens can render live logs.
 */
object LogBus {

    data class LogEntry(
        val time: String,
        val tag: String,
        val message: String,
        val isError: Boolean = false
    )

    private const val MAX_ENTRIES = 300

    private val timeFormatter = DateTimeFormatter.ofPattern("HH:mm:ss")
    private val lock = Any()

    private val _logs = MutableStateFlow<List<LogEntry>>(emptyList())
    val logs: StateFlow<List<LogEntry>> = _logs.asStateFlow()

    fun d(tag: String, message: String) {
        Log.d(tag, message)
        append(LogEntry(time = now(), tag = tag, message = message, isError = false))
    }

    fun e(tag: String, message: String) {
        Log.e(tag, message)
        append(LogEntry(time = now(), tag = tag, message = message, isError = true))
    }

    fun clear() {
        synchronized(lock) {
            _logs.value = emptyList()
        }
    }

    private fun append(entry: LogEntry) {
        synchronized(lock) {
            val current = _logs.value
            _logs.value = listOf(entry) + current.take(MAX_ENTRIES - 1)
        }
    }

    private fun now(): String = LocalTime.now().format(timeFormatter)
}