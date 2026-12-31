package com.relay.bridge

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import com.relay.bridge.core.util.LogBus
import com.relay.bridge.data.local.RelayDatabase
import com.relay.bridge.data.local.SmsDao

/**
 * Application-wide initializer for Relay Bridge.
 *
 * Responsibilities:
 *  - Registers the "relay_channel" notification channel (Android 8.0+).
 *  - Eagerly initializes the singleton [RelayDatabase] so every component
 *    (activities, services, broadcast receivers) can access the SMS store
 *    for the entire application lifecycle.
 */
class RelayApplication : Application() {

    /** Application-scoped Room database (SMS store). Initialized in [onCreate]. */
    lateinit var database: RelayDatabase
        private set

    /** Convenience accessor for the SMS DAO. */
    val smsDao: SmsDao
        get() = database.smsDao()

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        database = RelayDatabase.getDatabase(this)
        LogBus.d(TAG, "RelayDatabase initialized — SMS store available for the app lifecycle")
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Notification channel for the background Relay Bridge WebSocket server."
            }
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }

    companion object {
        private const val TAG = "RelayApplication"
        const val CHANNEL_ID = "relay_channel"
        private const val CHANNEL_NAME = "Relay Service"

        /**
         * Resolves the application-scoped [SmsDao] from any context.
         * Broadcast receivers receive the application context here, so this
         * is the canonical access path for system callbacks.
         */
        fun smsDao(context: Context): SmsDao =
            (context.applicationContext as RelayApplication).smsDao
    }
}