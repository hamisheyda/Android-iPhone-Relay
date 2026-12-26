package com.relay.bridge.ui.theme

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext

/**
 * Extra, brand-specific accent colors (emerald success / amber warning)
 * that are not part of the standard Material 3 color scheme slots.
 */
val LocalRelayStatusColors = staticCompositionLocalOf { RelayLightStatusColors }

@Composable
fun relayStatusColors(): RelayStatusColors = LocalRelayStatusColors.current

@Composable
fun RelayTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    dynamicColor: Boolean = true,
    content: @Composable () -> Unit
) {
    val colorScheme = when {
        dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
            val context = LocalContext.current
            if (darkTheme) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        }

        darkTheme -> RelayDarkColors
        else -> RelayLightColors
    }

    // Brand accents stay static even with dynamic color enabled.
    val statusColors = if (darkTheme) RelayDarkStatusColors else RelayLightStatusColors

    CompositionLocalProvider(LocalRelayStatusColors provides statusColors) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = RelayTypography,
            content = content
        )
    }
}