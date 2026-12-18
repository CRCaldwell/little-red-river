package com.crcaldwell.tailwater.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.data.HourCell
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.ui.theme.LocalGenColors
import com.crcaldwell.tailwater.ui.theme.statusColors
import kotlin.math.cos
import kotlin.math.min

fun statusIcon(st: GenStatus): ImageVector = when (st) {
    GenStatus.ON -> Icons.Filled.Bolt
    GenStatus.MINIMUM -> Icons.Filled.WaterDrop
    GenStatus.SOON -> Icons.Filled.Schedule
    GenStatus.OFF -> Icons.Filled.CheckCircle
}

@Composable
fun StatusChip(st: GenStatus, modifier: Modifier = Modifier) {
    val (bg, fg) = statusColors(st)
    Row(
        modifier.background(bg, RoundedCornerShape(8.dp)).height(32.dp).padding(start = 8.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(statusIcon(st), null, tint = fg, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text(st.text, color = fg, style = MaterialTheme.typography.labelLarge)
    }
}

/** "20 cfs" style number with a small unit. */
@Composable
fun ValueText(value: String, unit: String, big: Int = 24) {
    Text(buildAnnotatedString {
        append(value)
        withStyle(SpanStyle(fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)) { append(" $unit") }
    }, fontSize = big.sp, fontWeight = FontWeight.Normal, color = MaterialTheme.colorScheme.onSurface)
}

@Composable
fun Overline(text: String, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Text(text.uppercase(), style = MaterialTheme.typography.labelMedium, color = color, letterSpacing = 0.5.sp)
}

/** Two-day strip: today then tomorrow, bar height = units; solid = SWPA schedule, faded = our forecast. */
@Composable
fun GenStrip(cells: List<HourCell>, maxUnits: Int, height: Dp, modifier: Modifier = Modifier, nowLine: Boolean = false) {
    val g = LocalGenColors.current
    val off = MaterialTheme.colorScheme.outlineVariant
    val divider = MaterialTheme.colorScheme.outline
    val nowColor = MaterialTheme.colorScheme.onSurface
    Canvas(modifier.fillMaxWidth().height(height)) {
        val gap = 1.5.dp.toPx()
        val sepW = 5.dp.toPx()
        val n = cells.size
        val bw = (size.width - sepW - gap * (n - 1)) / n
        val top = maxOf(1, maxUnits)
        var x = 0f
        cells.forEachIndexed { i, c ->
            val h = if (c.units > 0) 5.dp.toPx() + (size.height - 6.dp.toPx()) * min(1f, c.units.toFloat() / top) else 3.dp.toPx()
            var col = if (c.units > 0) g.gen else off
            var a = if (c.units > 0 && !c.scheduled) 0.42f else 1f
            if (c.past) a *= 0.35f
            col = col.copy(alpha = col.alpha * a)
            drawRoundRect(col, Offset(x, size.height - h), Size(bw, h), CornerRadius(2.dp.toPx(), 2.dp.toPx()))
            if (c.now) {
                if (nowLine) drawLine(nowColor, Offset(x + bw / 2, 0f), Offset(x + bw / 2, size.height), 2.dp.toPx())
                else drawRoundRect(nowColor, Offset(x, size.height - h), Size(bw, h), CornerRadius(2.dp.toPx()), style = Stroke(1.5.dp.toPx()))
            }
            x += bw + gap
            if (i == 23) {
                drawLine(divider, Offset(x + sepW / 2 - gap, 0f), Offset(x + sepW / 2 - gap, size.height), 1.dp.toPx())
                x += sepW
            }
        }
    }
}

@Composable
fun StripLabels(labels: List<String>) {
    Row(Modifier.fillMaxWidth().padding(top = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
        labels.forEach { Text(it, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
    }
}

/** Little lake-and-river outline, as on the other apps' home cards. */
@Composable
fun RiverOutline(m: RiverMap?, modifier: Modifier = Modifier) {
    if (m == null || m.bbox.size < 4) { Box(modifier); return }
    val pri = MaterialTheme.colorScheme.primary
    val dam = LocalGenColors.current.gen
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
        m.lakeOutline.forEach { poly ->
            if (poly.isEmpty()) return@forEach
            val path = Path().apply { val p0 = pt(poly[0]); moveTo(p0.x, p0.y); poly.drop(1).forEach { val p = pt(it); lineTo(p.x, p.y) }; close() }
            drawPath(path, pri.copy(alpha = 0.75f))
        }
        if (m.riverLine.isNotEmpty()) {
            val path = Path().apply { val p0 = pt(m.riverLine[0]); moveTo(p0.x, p0.y); m.riverLine.drop(1).forEach { val p = pt(it); lineTo(p.x, p.y) } }
            drawPath(path, pri, style = Stroke(1.3.dp.toPx()))
        }
        m.dam?.let { drawCircle(dam, 3.5.dp.toPx(), pt(it)) }
    }
}

@Composable
fun SectionCard(title: String? = null, subtitle: String? = null, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Card(
        modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
    ) {
        Column(Modifier.padding(16.dp)) {
            if (title != null) Text(title, style = MaterialTheme.typography.titleMedium)
            if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (title != null || subtitle != null) Spacer(Modifier.height(10.dp))
            content()
        }
    }
}
