package com.relay.bridge

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import com.relay.bridge.core.util.LogBus
import com.relay.bridge.ui.home.HomeScreen
import com.relay.bridge.ui.theme.RelayTheme

class MainActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            RelayTheme {
                RequestEssentialPermissions()
                HomeScreen()
            }
        }
    }
}

/**
 * Prompts for all runtime permissions required by the relay pipeline as
 * soon as the app starts (and before the service is launched):
 *  - RECEIVE_SMS + READ_SMS (Sprint 4.2 SMS interception)
 *  - POST_NOTIFICATIONS (Android 13+ foreground service notification)
 *
 * Already-granted permissions are never re-prompted.
 */
@Composable
private fun RequestEssentialPermissions() {
    val context = LocalContext.current

    val launcher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) { results ->
        val smsGranted = results[Manifest.permission.RECEIVE_SMS] == true &&
                results[Manifest.permission.READ_SMS] == true

        val notificationsGranted = results[Manifest.permission.POST_NOTIFICATIONS] != false

        if (smsGranted) {
            LogBus.d("MainActivity", "SMS permissions granted — incoming SMS interception enabled")
        } else {
            LogBus.e("MainActivity", "SMS permissions denied — incoming SMS cannot be intercepted")
        }

        if (notificationsGranted) {
            LogBus.d("MainActivity", "Notification permission granted")
        } else {
            LogBus.e("MainActivity", "Notification permission denied — service notifications will be hidden")
        }
    }

    LaunchedEffect(Unit) {
        val required = mutableListOf(
            Manifest.permission.RECEIVE_SMS,
            Manifest.permission.READ_SMS
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            required.add(Manifest.permission.POST_NOTIFICATIONS)
        }

        val toRequest = required.filter {
            ContextCompat.checkSelfPermission(context, it) != PackageManager.PERMISSION_GRANTED
        }

        if (toRequest.isNotEmpty()) {
            LogBus.d("MainActivity", "Requesting runtime permissions: $toRequest")
            launcher.launch(toRequest.toTypedArray())
        } else {
            LogBus.d("MainActivity", "All runtime permissions already granted")
        }
    }
}