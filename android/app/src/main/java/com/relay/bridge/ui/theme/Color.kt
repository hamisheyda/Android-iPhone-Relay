package com.relay.bridge.ui.theme

import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color

/**
 * "Relay Bridge" 2026 Material 3 palette.
 *
 * - Primary: deep indigo/violet
 * - Custom accents: emerald (success) and amber (warning)
 */
data class RelayStatusColors(
    val success: Color,
    val onSuccess: Color,
    val successContainer: Color,
    val onSuccessContainer: Color,
    val warning: Color,
    val onWarning: Color,
    val warningContainer: Color,
    val onWarningContainer: Color
)

val RelayLightColors = lightColorScheme(
    primary = Color(0xFF4A44D4),
    onPrimary = Color(0xFFFFFFFF),
    primaryContainer = Color(0xFFE4DFFF),
    onPrimaryContainer = Color(0xFF0F0866),
    secondary = Color(0xFF5C5B72),
    onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFE1E0F9),
    onSecondaryContainer = Color(0xFF191A2C),
    tertiary = Color(0xFF7C4FBB),
    onTertiary = Color(0xFFFFFFFF),
    tertiaryContainer = Color(0xFFF0DDFF),
    onTertiaryContainer = Color(0xFF2B0A52),
    error = Color(0xFFBA1A1A),
    onError = Color(0xFFFFFFFF),
    errorContainer = Color(0xFFFFDAD6),
    onErrorContainer = Color(0xFF410002),
    surface = Color(0xFFFDF8FF),
    onSurface = Color(0xFF1B1B21),
    surfaceVariant = Color(0xFFE5E1EC),
    onSurfaceVariant = Color(0xFF47454F),
    outline = Color(0xFF77747F),
    outlineVariant = Color(0xFFC8C4D0),
    scrim = Color(0xFF000000),
    inverseSurface = Color(0xFF303036),
    inverseOnSurface = Color(0xFFF2EFF7),
    inversePrimary = Color(0xFFC5C0FF),
    surfaceDim = Color(0xFFDCD9E4),
    surfaceBright = Color(0xFFFDF8FF),
    surfaceContainerLowest = Color(0xFFFFFFFF),
    surfaceContainerLow = Color(0xFFF7F3FD),
    surfaceContainer = Color(0xFFF1ECF9),
    surfaceContainerHigh = Color(0xFFECE7F4),
    surfaceContainerHighest = Color(0xFFE6E1EF)
)

val RelayDarkColors = darkColorScheme(
    primary = Color(0xFFC5C0FF),
    onPrimary = Color(0xFF251E80),
    primaryContainer = Color(0xFF3F3A9C),
    onPrimaryContainer = Color(0xFFE4DFFF),
    secondary = Color(0xFFC5C4DC),
    onSecondary = Color(0xFF2E2F42),
    secondaryContainer = Color(0xFF454559),
    onSecondaryContainer = Color(0xFFE1E0F9),
    tertiary = Color(0xFFE3BBFF),
    onTertiary = Color(0xFF44196B),
    tertiaryContainer = Color(0xFF5D3384),
    onTertiaryContainer = Color(0xFFF0DDFF),
    error = Color(0xFFFFB4AB),
    onError = Color(0xFF690005),
    errorContainer = Color(0xFF93000A),
    onErrorContainer = Color(0xFFFFDAD6),
    surface = Color(0xFF121218),
    onSurface = Color(0xFFE4E1E9),
    surfaceVariant = Color(0xFF47454F),
    onSurfaceVariant = Color(0xFFC8C4D0),
    outline = Color(0xFF928F9A),
    outlineVariant = Color(0xFF47454F),
    scrim = Color(0xFF000000),
    inverseSurface = Color(0xFFE4E1E9),
    inverseOnSurface = Color(0xFF303036),
    inversePrimary = Color(0xFF4A44D4),
    surfaceDim = Color(0xFF0C0C12),
    surfaceBright = Color(0xFF3A3A41),
    surfaceContainerLowest = Color(0xFF07070A),
    surfaceContainerLow = Color(0xFF1A1A21),
    surfaceContainer = Color(0xFF1F1F26),
    surfaceContainerHigh = Color(0xFF292930),
    surfaceContainerHighest = Color(0xFF34343B)
)

val RelayLightStatusColors = RelayStatusColors(
    success = Color(0xFF006E4C),
    onSuccess = Color(0xFFFFFFFF),
    successContainer = Color(0xFFA5F2C9),
    onSuccessContainer = Color(0xFF002114),
    warning = Color(0xFF7C5900),
    onWarning = Color(0xFFFFFFFF),
    warningContainer = Color(0xFFFFDEA1),
    onWarningContainer = Color(0xFF261A00)
)

val RelayDarkStatusColors = RelayStatusColors(
    success = Color(0xFF8ADDB6),
    onSuccess = Color(0xFF003826),
    successContainer = Color(0xFF00513A),
    onSuccessContainer = Color(0xFFA5F2C9),
    warning = Color(0xFFFBD19B),
    onWarning = Color(0xFF452E00),
    warningContainer = Color(0xFF644B00),
    onWarningContainer = Color(0xFFFFDEA1)
)