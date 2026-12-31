package com.relay.bridge.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SmsMessage
import com.relay.bridge.RelayApplication
import com.relay.bridge.core.util.LogBus
import com.relay.bridge.data.local.SmsDao
import com.relay.bridge.data.local.SmsEntity
import com.relay.bridge.service.RelayService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * BroadcastReceiver that captures incoming SMS broadcasts
 * (Telephony.Sms.Intents.SMS_RECEIVED_ACTION), reconstructs multi-part
 * messages, persists them in the Room database and immediately relays
 * them to all authenticated WebSocket clients via
 * [RelayService.broadcastSms].
 */
class SmsReceiver : BroadcastReceiver() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) {
            LogBus.d(TAG, "Ignoring unrelated broadcast action: ${intent.action}")
            return
        }

        // Extract the SMS PDUs from the intent.
        val rawMessages: List<SmsMessage> =
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
                ?.filterNotNull()
                .orEmpty()

        if (rawMessages.isEmpty()) {
            LogBus.e(TAG, "SMS_RECEIVED intent contained no parseable PDUs")
            return
        }

        // Keep the broadcast alive (within the ~10 s window) while the
        // coroutine writes to Room and fans the message out over WebSocket.
        val pendingResult = goAsync()

        scope.launch {
            try {
                val dao = RelayApplication.smsDao(context)

                // A single broadcast can carry chunks from different senders;
                // group per originating address to rebuild full bodies.
                rawMessages
                    .groupBy { it.originatingAddress ?: UNKNOWN_SENDER }
                    .forEach { (sender, parts) ->
                        persistAndRelay(dao, sender, parts)
                    }
            } catch (e: Exception) {
                LogBus.e(TAG, "Failed to process incoming SMS: ${e::class.java.simpleName}: ${e.message}")
            } finally {
                pendingResult.finish()
            }
        }
    }

    /**
     * Rebuilds the full body from multi-part chunks (messages longer than
     * 160 characters are split by the network and delivered together in a
     * single broadcast), stores the message, then relays it to the
     * authenticated clients.
     */
    private suspend fun persistAndRelay(dao: SmsDao, sender: String, parts: List<SmsMessage>) {
        val body = parts.joinToString(separator = "") { it.displayMessageBody ?: "" }
        if (body.isBlank()) {
            LogBus.d(TAG, "Skipping SMS from $sender with empty body")
            return
        }

        val timestamp = parts.firstOrNull()
            ?.timestampMillis
            ?.takeIf { it > 0L }
            ?: System.currentTimeMillis()

        val entity = SmsEntity(
            sender = sender,
            body = body,
            timestamp = timestamp,
            isIncoming = true,
            isRead = false,
            relayedSuccessfully = false
        )

        // Persist first — the Room-generated row id becomes part of the wire payload.
        val rowId = dao.insert(entity)
        val stored = entity.copy(id = rowId)

        LogBus.d(TAG, "Stored SMS from $sender (row id=$rowId, ${body.length} chars)")

        // Push to all authenticated WebSocket clients as SMS_RECEIVED.
        RelayService.broadcastSms(stored)

        LogBus.d(TAG, "Relayed incoming SMS from $sender")
    }

    companion object {
        private const val TAG = "SmsReceiver"
        private const val UNKNOWN_SENDER = "unknown"
    }
}