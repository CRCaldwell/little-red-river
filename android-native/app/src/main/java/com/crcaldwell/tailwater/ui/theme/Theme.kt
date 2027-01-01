package com.crcaldwell.tailwater.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.GenStatus

/**
 * The Apple apps' palette, the same values the web app uses (docs/app/app.css :root).
 * Keep these three in step: iPhone, web, Android.
 */
object Tw {
    val bg = Color(0xFF12141C)
    val card = Color(0xFF1E2029)
    val card2 = Color(0xFF262935)
    val ink = Color(0xFFEEF2F4)
    val mut = Color(0xFF8D98A3)
    val line = Color(0x14FFFFFF)
    val water = Color(0xFF4D9EDB)
    val lake = Color(0xFF296B9E)
    val lakeEdge = Color(0xFF73BDEE)
    val river = Color(0xFF7DC7F5)
    val gen = Color(0xFFF58C33)
    val calm = Color(0xFF59BF80)
    val soon = Color(0xFFFABD40)
    val on = Color(0xFFF25C5C)
    val min = Color(0xFF66B8F2)
    val pin = Color(0xFFB873FA)
    /** No generation observed: a plain grey-blue. Never green, because it does not mean the river is safe. */
    val off = Color(0xFFB9CBE0)
    val unknown = Color(0xFFDFE5EE)
    /** An hour without a reading. Solid, so it still shows when drawn over an orange scheduled bar. */
    val missing = Color(0xFF545B68)
    /** Text for a warning or something we don't know. */
    val warnInk = Color(0xFFFFE2A0)

    /** Panel and stat-tile fill: a soft top-to-bottom gradient. */
    val panel = Brush.verticalGradient(listOf(Color(0xFF1C232F), Color(0xFF171A24)))
    val panelEdge = Color(0x0FFFFFFF)
    /** Selected tab / day: light blue to water blue. */
    val selected = Brush.verticalGradient(listOf(lakeEdge, water))
}

/** iPhone uses New York for titles; Android's serif (Noto Serif) is the web app's fallback too. */
val Serif = FontFamily.Serif

val TailwatersScheme: ColorScheme = darkColorScheme(
    primary = Tw.lakeEdge, onPrimary = Color.Black,
    primaryContainer = Tw.water, onPrimaryContainer = Color.Black,
    secondary = Tw.water, onSecondary = Color.Black,
    secondaryContainer = Tw.card2, onSecondaryContainer = Tw.ink,
    tertiary = Tw.gen, onTertiary = Color.Black,
    background = Tw.bg, onBackground = Tw.ink,
    surface = Tw.bg, onSurface = Tw.ink,
    surfaceVariant = Tw.card2, onSurfaceVariant = Tw.mut,
    surfaceContainerLowest = Color(0xFF0D1219), surfaceContainerLow = Color(0xFF171A24),
    surfaceContainer = Tw.card, surfaceContainerHigh = Tw.card2,
    surfaceContainerHighest = Color(0xFF2E3240),
    outline = Color(0x40FFFFFF), outlineVariant = Color(0x1AFFFFFF),
    error = Tw.on, errorContainer = Color(0x33F25C5C), onErrorContainer = Color(0xFFFFC9C9),
)

private val base = Typography()
val TailwatersType = Typography(
    displaySmall = base.displaySmall.copy(fontFamily = Serif, fontWeight = FontWeight.Bold),
    headlineLarge = base.headlineLarge.copy(fontFamily = Serif, fontWeight = FontWeight.Bold),
    headlineMedium = base.headlineMedium.copy(fontFamily = Serif, fontWeight = FontWeight.Bold),
    headlineSmall = base.headlineSmall.copy(fontFamily = Serif, fontWeight = FontWeight.Bold),
    titleLarge = base.titleLarge.copy(fontFamily = Serif, fontWeight = FontWeight.Bold),
    titleMedium = TextStyle(fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 18.sp, lineHeight = 24.sp),
    titleSmall = base.titleSmall.copy(fontWeight = FontWeight.SemiBold),
    bodyLarge = base.bodyLarge.copy(fontSize = 16.sp),
    bodyMedium = base.bodyMedium.copy(fontSize = 15.sp, lineHeight = 21.sp),
    bodySmall = base.bodySmall.copy(fontSize = 13.sp, lineHeight = 18.sp),
)

/** Kept for older call sites; maps onto the Apple palette. */
@Immutable
data class GenColors(
    val gen: Color = Tw.gen, val ok: Color = Tw.calm, val warn: Color = Tw.soon,
)

val LocalGenColors = staticCompositionLocalOf { GenColors() }

@Composable
fun TailwatersTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = TailwatersScheme, typography = TailwatersType, content = content)
}

/** The status colour (pill text, card tint, legend dot), as on the Apple apps. */
fun statusColor(st: GenStatus): Color = when (st) {
    GenStatus.ON, GenStatus.RELEASE -> Tw.on
    GenStatus.LOW -> Tw.gen
    GenStatus.DUE, GenStatus.RAN, GenStatus.SOON -> Tw.soon
    GenStatus.OFF -> Tw.off
    GenStatus.DELAYED, GenStatus.UNKNOWN -> Tw.unknown
}

/** Container / content colours for a status: 20% tint behind the status colour. */
@Composable
fun statusColors(st: GenStatus): Pair<Color, Color> = statusColor(st).let { it.copy(alpha = 0.2f) to it }

/** Blue-grey to orange for a probability (web: risk()). Never green: low odds don't make a river safe. */
fun riskColor(p: Double?): Color {
    if (p == null) return Tw.unknown.copy(alpha = 0.4f)
    val x = p.coerceIn(0.0, 1.0).toFloat()
    return Color((125 + 120 * x) / 255, (150 - 10 * x) / 255, (180 - 129 * x) / 255)
}
