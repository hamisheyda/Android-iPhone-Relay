package com.relay.bridge.data.local

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase

/**
 * Room database of Relay Bridge.
 * Currently holds the SMS store used by the Sprint 4 relay pipeline.
 */
@Database(entities = [SmsEntity::class], version = 1, exportSchema = false)
abstract class RelayDatabase : RoomDatabase() {

    abstract fun smsDao(): SmsDao

    companion object {
        @Volatile
        private var INSTANCE: RelayDatabase? = null

        fun getDatabase(context: Context): RelayDatabase {
            return INSTANCE ?: synchronized(this) {
                val instance = Room.databaseBuilder(
                    context.applicationContext,
                    RelayDatabase::class.java,
                    "relay_bridge.db"
                )
                    .fallbackToDestructiveMigration()
                    .build()
                INSTANCE = instance
                instance
            }
        }
    }
}