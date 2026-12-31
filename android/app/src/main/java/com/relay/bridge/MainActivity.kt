package com.relay.bridge

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.core.content.ContextCompat
import com.relay.bridge.ui.home.HomeScreen
import com.relay.bridge.ui.theme.RelayTheme

class MainActivity : ComponentActivity() {

    companion object {
        private const val TAG = "MainActivity"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        setContent {
            RelayTheme {
                val permissionLauncher = rememberLauncherForActivityResult(
                    contract = ActivityResultContracts.RequestMultiplePermissions()
                ) { permissions ->
                    val receiveSms = permissions[Manifest.permission.RECEIVE_SMS] ?: false
                    val readSms = permissions[Manifest.permission.READ_SMS] ?: false
                    val sendSms = permissions[Manifest.permission.SEND_SMS] ?: false
                    val phoneState = permissions[Manifest.permission.READ_PHONE_STATE] ?: false
                    val callPhone = permissions[Manifest.permission.CALL_PHONE] ?: false
                    val answerCalls = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        permissions[Manifest.permission.ANSWER_PHONE_CALLS] ?: false
                    } else {
                        true
                    }

                    if (receiveSms && readSms && sendSms && phoneState && callPhone && answerCalls) {
                        Log.i(TAG, "All telephony, calling, and SMS permissions granted")
                    } else {
                        Log.w(
                            TAG,
                            "Some permissions missing: RECEIVE_SMS=$receiveSms, READ_SMS=$readSms, SEND_SMS=$sendSms, PHONE_STATE=$phoneState, CALL_PHONE=$callPhone, ANSWER_CALLS=$answerCalls"
                        )
                    }
                }

                LaunchedEffect(Unit) {
                    val requiredPermissions = getRequiredPermissions()
                    val missingPermissions = requiredPermissions.filter {
                        ContextCompat.checkSelfPermission(this@MainActivity, it) != PackageManager.PERMISSION_GRANTED
                    }
                    if (missingPermissions.isNotEmpty()) {
                        Log.i(TAG, "Requesting missing permissions: $missingPermissions")
                        permissionLauncher.launch(missingPermissions.toTypedArray())
                    }
                }

                Surface(modifier = Modifier.fillMaxSize()) {
                    HomeScreen()
                }
            }
        }
    }

    private fun getRequiredPermissions(): Array<String> {
        val permissions = mutableListOf(
            Manifest.permission.RECEIVE_SMS,
            Manifest.permission.READ_SMS,
            Manifest.permission.SEND_SMS,
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.CALL_PHONE
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            permissions.add(Manifest.permission.ANSWER_PHONE_CALLS)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            permissions.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        return permissions.toTypedArray()
    }
}