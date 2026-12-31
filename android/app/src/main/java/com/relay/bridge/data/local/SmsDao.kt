package com.relay.bridge.data.local

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import kotlinx.coroutines.flow.Flow

/**
 * Data access layer for the SMS store of Relay Bridge.
 * All mutating operations are suspend-safe (Room offloads them
 * to a background executor automatically).
 */
@Dao
interface SmsDao {

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insert(sms: SmsEntity): Long

    @Query("SELECT * FROM sms_messages ORDER BY timestamp DESC")
    fun getAllSmsFlow(): Flow<List<SmsEntity>>

    @Query("SELECT * FROM sms_messages ORDER BY timestamp DESC LIMIT :limit")
    suspend fun getRecentSms(limit: Int = 50): List<SmsEntity>

    @Query("UPDATE sms_messages SET isRead = 1 WHERE id = :id")
    suspend fun markAsRead(id: Long)

    @Query("DELETE FROM sms_messages")
    suspend fun deleteAll()
}