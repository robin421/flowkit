package dev.flowkit.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

// Quantumult X × Apple Native palette: pure neutral light (#F2F2F7/#FFFFFF) & neutral OLED dark (#0B0B0D/#1C1C1E),
// identical to the Mac `FlowColors` tokens and .stitch/DESIGN.md.
private val Light = lightColorScheme(
    primary = Color(0xFF007AFF),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFE5F1FF),
    onPrimaryContainer = Color(0xFF004B9E),
    secondary = Color(0xFF5856D6),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFECEBFF),
    onSecondaryContainer = Color(0xFF2D2B88),
    background = Color(0xFFF2F2F7),
    onBackground = Color(0xFF1C1C1E),
    surface = Color(0xFFF2F2F7),
    onSurface = Color(0xFF1C1C1E),
    surfaceVariant = Color(0xFFE5E5EA),
    onSurfaceVariant = Color(0xFF6E6E73),
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = Color(0xFFFFFFFF),
    surfaceContainer = Color(0xFFF2F2F7),
    surfaceContainerHigh = Color(0xFFEAEAEE),
    surfaceContainerHighest = Color(0xFFE2E2E7),
    outline = Color(0xFFAEAEB2),
    outlineVariant = Color(0xFFD1D1D6),
)

private val Dark = darkColorScheme(
    primary = Color(0xFF0A84FF),
    onPrimary = Color.White,
    primaryContainer = Color(0xFF122B47),
    onPrimaryContainer = Color(0xFF8CC5FF),
    secondary = Color(0xFF5E5CE6),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFF22214A),
    onSecondaryContainer = Color(0xFFC2C1FF),
    background = Color(0xFF0B0B0D),
    onBackground = Color(0xFFFFFFFF),
    surface = Color(0xFF0B0B0D),
    onSurface = Color(0xFFFFFFFF),
    surfaceVariant = Color(0xFF2C2C2E),
    onSurfaceVariant = Color(0xFF8E8E93),
    surfaceContainerLowest = Color(0xFF000000),
    surfaceContainerLow = Color(0xFF1C1C1E),
    surfaceContainer = Color(0xFF242426),
    surfaceContainerHigh = Color(0xFF2C2C2E),
    surfaceContainerHighest = Color(0xFF3A3A3C),
    outline = Color(0xFF636366),
    outlineVariant = Color(0xFF2C2C2E),
)

/** Apple system semantic colors, with the same light/dark pairs the Mac and iOS apps use. */
@Immutable
data class SemanticPalette(
    val green: Color,
    val blue: Color,
    val orange: Color,
    val red: Color,
    val yellow: Color,
    val purple: Color,
    val teal: Color,
    val indigo: Color,
    val gray: Color,
)

private val LightSemantic = SemanticPalette(
    green = Color(0xFF34C759),
    blue = Color(0xFF007AFF),
    orange = Color(0xFFFF9500),
    red = Color(0xFFFF3B30),
    yellow = Color(0xFFFFCC00),
    purple = Color(0xFFAF52DE),
    teal = Color(0xFF30B0C7),
    indigo = Color(0xFF5856D6),
    gray = Color(0xFF8E8E93),
)

private val DarkSemantic = SemanticPalette(
    green = Color(0xFF30D158),
    blue = Color(0xFF0A84FF),
    orange = Color(0xFFFF9F0A),
    red = Color(0xFFFF453A),
    yellow = Color(0xFFFFD60A),
    purple = Color(0xFFBF5AF2),
    teal = Color(0xFF40C8E0),
    indigo = Color(0xFF5E5CE6),
    gray = Color(0xFF636366),
)

private val LocalSemanticPalette = staticCompositionLocalOf { LightSemantic }

@Composable
fun FlowkitTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    CompositionLocalProvider(LocalSemanticPalette provides if (dark) DarkSemantic else LightSemantic) {
        MaterialTheme(colorScheme = if (dark) Dark else Light, content = content)
    }
}

object StatusColors {
    val green: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.green
    val blue: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.blue
    val orange: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.orange
    val red: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.red
    val yellow: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.yellow
    val purple: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.purple
    val teal: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.teal
    val indigo: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.indigo
    val gray: Color @Composable @ReadOnlyComposable get() = LocalSemanticPalette.current.gray
}

@Composable
fun AppIconSquare(
    icon: ImageVector,
    color: Color,
    size: Dp = 30.dp,
    modifier: Modifier = Modifier,
) {
    val radius = size * 0.26f
    Box(
        modifier = modifier
            .size(size)
            .clip(RoundedCornerShape(radius))
            .background(Brush.verticalGradient(listOf(color.copy(alpha = 0.90f), color))),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = Color.White,
            modifier = Modifier.size(size * 0.56f),
        )
    }
}

@Composable
fun ControlTile(
    icon: ImageVector,
    color: Color,
    title: String,
    subtitle: String,
    active: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier = modifier.clip(RoundedCornerShape(16.dp)).clickable(onClick = onClick),
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AppIconSquare(icon = icon, color = if (active) color else StatusColors.gray, size = 32.dp)
                Box(
                    Modifier
                        .size(8.dp)
                        .background(
                            if (active) StatusColors.green else MaterialTheme.colorScheme.surfaceVariant,
                            CircleShape,
                        ),
                )
            }
            Column {
                Text(
                    title,
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
