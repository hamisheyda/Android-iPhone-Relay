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
                RequestNotificationPermission()
                HomeScreen()
            }
        }
    }
}

/**
 * POST_NOTIFICATIONS is a runtime permission on Android 13+ (API 33+).
 * Without it the RelayService foreground notification is silently hidden.
 */
@Composable
private fun RequestNotificationPermission() {
    val context = LocalContext.current

    val launcher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            LogBus.d("MainActivity", "POST_NOTIFICATIONS permission granted")
        } else {
            LogBus.e("MainActivity", "POST_NOTIFICATIONS permission denied — service notifications will be hidden")
        }
    }

    LaunchedEffect(Unit) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val alreadyGranted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED

            if (!alreadyGranted) {
                LogBus.d("MainActivity", "Requesting POST_NOTIFICATIONS runtime permission")
                launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
    }
}