package dev.flowkit.android.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Monochrome brand (black + white, like the app icon); colour is reserved for status.
private val Light = lightColorScheme(
    primary = Color(0xFF111111),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFE8E8EA),
    onPrimaryContainer = Color(0xFF111111),
    secondary = Color(0xFF4A4A50),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFE6E6EA),
    onSecondaryContainer = Color(0xFF1A1A1E),
    background = Color(0xFFF6F6F8),
    onBackground = Color(0xFF111114),
    surface = Color(0xFFF6F6F8),
    onSurface = Color(0xFF111114),
    surfaceVariant = Color(0xFFE4E4E8),
    onSurfaceVariant = Color(0xFF5E5E66),
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = Color(0xFFFFFFFF),
    surfaceContainer = Color(0xFFEFEFF2),
    surfaceContainerHigh = Color(0xFFE9E9ED),
    surfaceContainerHighest = Color(0xFFE3E3E8),
    outline = Color(0xFF8E8E96),
    outlineVariant = Color(0xFFD6D6DC),
)

private val Dark = darkColorScheme(
    primary = Color(0xFFF2F2F2),
    onPrimary = Color(0xFF111111),
    primaryContainer = Color(0xFF2C2C30),
    onPrimaryContainer = Color(0xFFF2F2F2),
    secondary = Color(0xFFC4C4CC),
    onSecondary = Color(0xFF1A1A1E),
    secondaryContainer = Color(0xFF2E2E33),
    onSecondaryContainer = Color(0xFFE6E6EA),
    background = Color(0xFF000000),
    onBackground = Color(0xFFEDEDF0),
    surface = Color(0xFF000000),
    onSurface = Color(0xFFEDEDF0),
    surfaceVariant = Color(0xFF2A2A2E),
    onSurfaceVariant = Color(0xFFA0A0AA),
    surfaceContainerLowest = Color(0xFF0B0B0C),
    surfaceContainerLow = Color(0xFF141416),
    surfaceContainer = Color(0xFF1A1A1D),
    surfaceContainerHigh = Color(0xFF222225),
    surfaceContainerHighest = Color(0xFF2B2B2F),
    outline = Color(0xFF75757E),
    outlineVariant = Color(0xFF34343A),
)

@Composable
fun FlowkitTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) Dark else Light, content = content)
}

object StatusColors {
    val green = Color(0xFF22A45D)
    val blue = Color(0xFF2F7BF6)
    val orange = Color(0xFFF08C1A)
    val red = Color(0xFFE5484D)
    val yellow = Color(0xFFE2B200)
    val purple = Color(0xFF8E5CF7)
    val teal = Color(0xFF14A3A3)
    val indigo = Color(0xFF5B5BD6)
}
