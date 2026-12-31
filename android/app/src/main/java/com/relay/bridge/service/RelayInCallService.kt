package com.relay.bridge.service

import android.telecom.Call
import android.telecom.InCallService
import android.util.Log
import java.util.UUID

class RelayInCallService : InCallService() {

    companion object {
        private const val TAG = "RelayInCallService"

        @Volatile
        var activeCall: Call? = null
            private set

        @Volatile
        var activeCallId: String? = null
            private set

        fun answerActiveCall() {
            val call = activeCall
            if (call != null) {
                try {
                    call.answer(0)
                    Log.i(TAG, "Answered active call: $activeCallId")
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to answer call $activeCallId: ${e.message}", e)
                }
            } else {
                Log.w(TAG, "Cannot answer: activeCall is null")
            }
        }

        fun rejectActiveCall() {
            val call = activeCall
            if (call != null) {
                try {
                    if (call.state == Call.STATE_RINGING) {
                        call.reject(false, null)
                        Log.i(TAG, "Rejected ringing call: $activeCallId")
                    } else {
                        call.disconnect()
                        Log.i(TAG, "Disconnected call: $activeCallId")
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to reject/disconnect call $activeCallId: ${e.message}", e)
                }
            } else {
                Log.w(TAG, "Cannot reject: activeCall is null")
            }
        }
    }

    private val callCallback = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) {
            super.onStateChanged(call, state)
            Log.d(TAG, "Call state changed: $state for callId=$activeCallId")

            when (state) {
                Call.STATE_RINGING -> {
                    val number = call.details?.handle?.schemeSpecificPart ?: "Unknown"
                    val name = call.details?.callerDisplayName ?: "Unknown Caller"
                    val callId = activeCallId ?: UUID.randomUUID().toString().also { activeCallId = it }
                    RelayService.broadcastCallIncoming(callId, number, name)
                }

                Call.STATE_DIALING, Call.STATE_CONNECTING -> {
                    val number = call.details?.handle?.schemeSpecificPart ?: "Unknown"
                    val callId = activeCallId ?: UUID.randomUUID().toString().also { activeCallId = it }
                    RelayService.broadcastCallOutgoingStarted(callId, number)
                }

                Call.STATE_DISCONNECTED -> {
                    val callId = activeCallId ?: "unknown"
                    RelayService.broadcastCallEnded(callId, "DISCONNECTED")
                }
            }
        }
    }

    override fun onCallAdded(call: Call) {
        super.onCallAdded(call)
        val callId = UUID.randomUUID().toString()
        activeCall = call
        activeCallId = callId

        call.registerCallback(callCallback)
        Log.i(TAG, "Call added with id=$callId, state=${call.state}")

        val number = call.details?.handle?.schemeSpecificPart ?: "Unknown"
        when (call.state) {
            Call.STATE_RINGING -> {
                val name = call.details?.callerDisplayName ?: "Unknown Caller"
                RelayService.broadcastCallIncoming(callId, number, name)
            }

            Call.STATE_CONNECTING, Call.STATE_DIALING -> {
                RelayService.broadcastCallOutgoingStarted(callId, number)
            }
        }
    }

    override fun onCallRemoved(call: Call) {
        super.onCallRemoved(call)
        val callId = activeCallId ?: "unknown"
        Log.i(TAG, "Call removed: id=$callId")

        call.unregisterCallback(callCallback)
        RelayService.broadcastCallEnded(callId, "DISCONNECTED")

        if (activeCall == call) {
            activeCall = null
            activeCallId = null
        }
    }
}