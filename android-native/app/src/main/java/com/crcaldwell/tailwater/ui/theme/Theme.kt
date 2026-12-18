package com.crcaldwell.tailwater.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import com.crcaldwell.tailwater.data.GenStatus

/** Material 3 dark scheme from seed #2E7DB8, matching the approved design mock. */
val TailwatersScheme: ColorScheme = darkColorScheme(
    primary = Color(0xFF9CCBFB), onPrimary = Color(0xFF003354),
    primaryContainer = Color(0xFF0F4A75), onPrimaryContainer = Color(0xFFD0E4FF),
    secondary = Color(0xFFB9C8DA), onSecondary = Color(0xFF243240),
    secondaryContainer = Color(0xFF394857), onSecondaryContainer = Color(0xFFD5E4F7),
    tertiary = Color(0xFFD3BFE6), onTertiary = Color(0xFF382A49),
    background = Color(0xFF101418), onBackground = Color(0xFFE0E2E8),
    surface = Color(0xFF101418), onSurface = Color(0xFFE0E2E8),
    surfaceVariant = Color(0xFF42474E), onSurfaceVariant = Color(0xFFC2C7CF),
    surfaceContainerLowest = Color(0xFF0B0F12), surfaceContainerLow = Color(0xFF181C20),
    surfaceContainer = Color(0xFF1C2024), surfaceContainerHigh = Color(0xFF262A2F),
    surfaceContainerHighest = Color(0xFF31353A),
    outline = Color(0xFF8C9199), outlineVariant = Color(0xFF42474E),
    error = Color(0xFFFFB4AB), errorContainer = Color(0xFF93000A),
)

/** Status colours used throughout (chip, hero card, chart bars). */
@Immutable
data class GenColors(
    val gen: Color = Color(0xFFFFB4A9), val genContainer: Color = Color(0xFF73332A), val onGenContainer: Color = Color(0xFFFFDAD5),
    val ok: Color = Color(0xFF9DD59B), val okContainer: Color = Color(0xFF1F4F25), val onOkContainer: Color = Color(0xFFB8F1B4),
    val warn: Color = Color(0xFFE8C26A),
)

val LocalGenColors = staticCompositionLocalOf { GenColors() }

@Composable
fun TailwatersTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = TailwatersScheme, content = content)
}

/** Container / content colours for a status. */
@Composable
fun statusColors(st: GenStatus): Pair<Color, Color> {
    val g = LocalGenColors.current
    val s = MaterialTheme.colorScheme
    return when (st) {
        GenStatus.ON -> g.genContainer to g.onGenContainer
        GenStatus.OFF -> g.okContainer to g.onOkContainer
        else -> s.secondaryContainer to s.onSecondaryContainer
    }
}

/** Dot colour for a chance of generation (web: risk()). */
@Composable
fun riskColor(p: Double): Color {
    val g = LocalGenColors.current
    return when { p >= 0.7 -> g.gen; p >= 0.3 -> g.warn; else -> g.ok }
}
