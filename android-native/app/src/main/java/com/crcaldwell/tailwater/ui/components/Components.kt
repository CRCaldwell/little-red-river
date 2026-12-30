package com.crcaldwell.tailwater.ui.components

import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.crcaldwell.tailwater.data.dayWords
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Waves
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.stripNotes
import com.crcaldwell.tailwater.data.twoDayCells
import com.crcaldwell.tailwater.ui.LocalTick
import com.crcaldwell.tailwater.ui.UnknownText
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import com.crcaldwell.tailwater.ui.theme.statusColor
import kotlin.math.cos
import kotlin.math.min

fun statusIcon(st: GenStatus): ImageVector = when (st) {
    GenStatus.ON -> Icons.Filled.Bolt
    GenStatus.LOW -> Icons.Filled.Bolt
    GenStatus.RELEASE -> Icons.Filled.Waves
    GenStatus.DUE, GenStatus.RAN, GenStatus.SOON -> Icons.Filled.Schedule
    GenStatus.OFF -> Icons.Filled.Speed
    GenStatus.DELAYED, GenStatus.UNKNOWN -> Icons.Filled.Warning
}

/** Capsule with icon, as on the Apple apps (web: .pill). */
@Composable
fun Pill(text: String, color: Color, icon: ImageVector?, modifier: Modifier = Modifier) {
    Row(
        modifier.clip(CircleShape).background(color.copy(alpha = 0.2f)).border(0.8.dp, color.copy(alpha = 0.45f), CircleShape)
            .padding(horizontal = 12.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) { Icon(icon, null, tint = color, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(7.dp)) }
        Text(text, color = color, fontSize = 13.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
fun StatusChip(st: GenStatus, modifier: Modifier = Modifier) = Pill(st.text, statusColor(st), statusIcon(st), modifier)

/** "20 cfs" style number with a small grey unit. */
@Composable
fun ValueText(value: String, unit: String, big: Int = 26, weight: FontWeight = FontWeight.SemiBold) {
    Text(buildAnnotatedString {
        append(value)
        if (unit.isNotEmpty()) withStyle(SpanStyle(fontSize = (big * 0.46f).coerceAtLeast(12f).sp, fontWeight = FontWeight.Normal, color = Tw.mut)) { append(" $unit") }
    }, fontSize = big.sp, fontWeight = weight, color = Tw.ink, maxLines = 1)
}

/** Small grey caps label (web: .bs small / .kicker). */
@Composable
fun Overline(text: String, color: Color = Tw.mut, modifier: Modifier = Modifier) {
    Text(text.uppercase(), fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = color, letterSpacing = 0.3.sp, modifier = modifier)
}

/**
 * Today and tomorrow, hour by hour (the Apple apps' TwoDayStrip). Solid orange = SWPA schedule, faded = our likely
 * units, bar height = units, past hours dimmed, white line = now, thin divider between the days.
 */
@Composable
fun GenStrip(f: DamFeed, height: Dp, modifier: Modifier = Modifier) {
    LocalTick.current
    val big = height > 40.dp
    val cells = f.twoDayCells()
    val nowHour = Clock.hour()
    val top = maxOf(1.0, f.dam.units ?: 0.0, cells.maxOf { it.units ?: 0 }.toDouble())
    val words = "Today: ${dayWords(cells.take(24))}. Tomorrow: ${dayWords(cells.drop(24))}."
    Canvas(modifier.fillMaxWidth().height(height).semantics { contentDescription = words }) {
        val gap = 1.5.dp.toPx()
        val sepW = 1.dp.toPx() + 2 * gap
        val n = cells.size
        val bw = (size.width - sepW - gap * (n - 1)) / n
        val bh = size.height - 8.dp.toPx()
        var x = 0f
        var nowX = -1f
        cells.forEachIndexed { i, c ->
            // Unknown hours are a full-height grey block and hours only our forecast covers a grey bar as high as the odds: neither looks like "off".
            val h = when {
                c.unknown -> bh
                c.chance -> 3.dp.toPx() + (bh - 3.dp.toPx()) * (c.p ?: 0.0).toFloat()
                c.on -> 6.dp.toPx() + (bh - 6.dp.toPx()) * min(1f, (c.units ?: 1) / top.toFloat())
                else -> 3.dp.toPx()
            }
            var col = when { c.unknown || c.chance -> Tw.unknown.copy(alpha = 0.22f); !c.on -> Color.White.copy(alpha = 0.10f); c.scheduled -> Tw.gen; else -> Tw.gen.copy(alpha = 0.5f) }
            if (i < nowHour) col = col.copy(alpha = col.alpha * 0.45f)
            drawRoundRect(col, Offset(x, size.height - h), Size(bw, h), CornerRadius(1.5.dp.toPx()))
            if (i == nowHour) nowX = x + bw / 2
            x += bw + gap
            if (i == 23) {
                val dh = if (big) 58.dp.toPx() else 26.dp.toPx()
                drawLine(Color.White.copy(alpha = 0.25f), Offset(x, size.height - min(dh, size.height)), Offset(x, size.height), 1.dp.toPx())
                x += sepW - gap
            }
        }
        if (nowX >= 0) {
            val lh = if (big) 62.dp.toPx() else 30.dp.toPx()
            drawLine(Color.White, Offset(nowX, size.height + 2.dp.toPx() - min(lh, size.height + 2.dp.toPx())), Offset(nowX, size.height + 2.dp.toPx()), 2.dp.toPx())
        }
    }
}

/** What the strip's bars can't say: missing hours, days without a confirmed schedule, and an old schedule. */
@Composable
fun StripNotes(f: DamFeed) {
    LocalTick.current
    f.stripNotes().forEach { UnknownText(it, Modifier.padding(top = 6.dp)) }
}

/** Under the small strip on home cards: "Today … Tomorrow  solid = SWPA schedule · faded = likely". */
@Composable
fun SmallStripLabels() {
    Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
        Text("Today", fontSize = 10.sp, color = Tw.mut, modifier = Modifier.weight(1f))
        Text("Tomorrow  ", fontSize = 10.sp, color = Tw.mut)
        Text("faded = likely", fontSize = 10.sp, color = Tw.mut, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(0.82f))
    }
}

/** Hour labels under the big strip: Today, 6am, noon, 6pm, Tomorrow, … */
@Composable
fun BigStripLabels() {
    BoxWithConstraints(Modifier.padding(top = 4.dp).fillMaxWidth().height(16.dp)) {
        val w = maxWidth
        listOf(0 to "Today", 6 to "6am", 12 to "noon", 18 to "6pm", 24 to "Tomorrow", 30 to "6am", 36 to "noon", 42 to "6pm").forEach { (i, l) ->
            val day = i % 24 == 0
            if (!day && w < 360.dp && i % 12 != 0) return@forEach
            Text(l, fontSize = 10.sp, lineHeight = 14.sp, color = if (day) Color.White else Tw.mut, fontWeight = if (day) FontWeight.SemiBold else FontWeight.Normal,
                modifier = Modifier.offset(x = w * (i / 48f)))
        }
    }
}

@Composable
fun StripLabels(labels: List<String>) {
    Row(Modifier.fillMaxWidth().padding(top = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
        labels.forEach { Text(it, fontSize = 11.sp, color = Tw.mut) }
    }
}

/** Legend row: small swatches with labels (web: .legend). */
@Composable
fun LegendRow(items: List<Pair<Color?, String>>, modifier: Modifier = Modifier, square: Boolean = true) {
    @OptIn(ExperimentalLayoutApi::class)
    FlowRow(modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        items.forEach { (c, l) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (c != null) {
                    Box(Modifier.size(10.dp).background(c, if (square) RoundedCornerShape(3.dp) else CircleShape))
                    Spacer(Modifier.width(5.dp))
                }
                Text(l, fontSize = 11.sp, color = Tw.mut)
            }
        }
    }
}

/** The river's lake-and-river outline with a soft glow, as on every app's cards. */
@Composable
fun RiverOutline(m: RiverMap?, modifier: Modifier = Modifier, riverWidth: Dp = 1.6.dp) {
    if (m == null || m.bbox.size < 4) { Box(modifier); return }
    Canvas(modifier) {
        val (w0, s0, e0, n0) = m.bbox
        val k = cos(Math.toRadians((s0 + n0) / 2))
        val pad = 4.dp.toPx()
        val sx = (size.width - 2 * pad) / ((e0 - w0) * k)
        val sy = (size.height - 2 * pad) / (n0 - s0)
        val sc = min(sx, sy)
        val ox = (size.width - (e0 - w0) * k * sc) / 2
        val oy = (size.height - (n0 - s0) * sc) / 2
        fun pt(p: List<Double>) = Offset((ox + (p[0] - w0) * k * sc).toFloat(), (oy + (n0 - p[1]) * sc).toFloat())
        val lakes = m.lakeOutline.filter { it.isNotEmpty() }.map { poly ->
            Path().apply { val p0 = pt(poly[0]); moveTo(p0.x, p0.y); poly.drop(1).forEach { val p = pt(it); lineTo(p.x, p.y) }; close() }
        }
        val river = if (m.riverLine.isNotEmpty()) Path().apply { val p0 = pt(m.riverLine[0]); moveTo(p0.x, p0.y); m.riverLine.drop(1).forEach { val p = pt(it); lineTo(p.x, p.y) } } else null
        val glow = Tw.lakeEdge.copy(alpha = 0.12f)
        lakes.forEach { drawPath(it, glow, style = Stroke(8.dp.toPx(), join = StrokeJoin.Round)) }
        river?.let { drawPath(it, glow, style = Stroke(7.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)) }
        lakes.forEach { drawPath(it, Tw.lake); drawPath(it, Tw.lakeEdge, style = Stroke(0.8.dp.toPx(), join = StrokeJoin.Round)) }
        river?.let { drawPath(it, Tw.river, style = Stroke(riverWidth.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)) }
        m.dam?.let { drawCircle(Tw.gen, 3.5.dp.toPx(), pt(it)) }
    }
}

/** Panel fill used for every card: gradient, hairline edge, 16dp corners (web: .panel). */
fun Modifier.panel(radius: Dp = 16.dp, edge: Color = Tw.panelEdge): Modifier =
    this.clip(RoundedCornerShape(radius)).background(Tw.panel).border(1.dp, edge, RoundedCornerShape(radius))

/** Titled card used for every section, as on the Apple apps: serif title with its icon, subtitle on the right. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SectionCard(
    title: String? = null,
    subtitle: String? = null,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    iconTint: Color = Tw.lakeEdge,
    edge: Color = Tw.panelEdge,
    content: @Composable () -> Unit,
) {
    Column(modifier.fillMaxWidth().panel(edge = edge).padding(16.dp)) {
        if (title != null || subtitle != null) {
            FlowRow(Modifier.fillMaxWidth().padding(bottom = 10.dp), horizontalArrangement = Arrangement.SpaceBetween, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                if (title != null) Row(verticalAlignment = Alignment.CenterVertically) {
                    if (icon != null) { Icon(icon, null, tint = iconTint, modifier = Modifier.size(19.dp)); Spacer(Modifier.width(8.dp)) }
                    Text(title, fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 18.sp, color = Tw.ink)
                }
                if (subtitle != null) Text(subtitle, fontSize = 13.sp, color = Tw.mut, modifier = Modifier.align(Alignment.CenterVertically))
            }
        }
        content()
    }
}

/** Grey footnote (web: .note). */
@Composable
fun NoteText(text: String, modifier: Modifier = Modifier) = Text(text, fontSize = 13.sp, color = Tw.mut, modifier = modifier.padding(top = 8.dp))
