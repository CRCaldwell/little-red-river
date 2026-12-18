package com.crcaldwell.tailwater.ui.tabs

import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.ScheduleDay
import com.crcaldwell.tailwater.data.ago
import com.crcaldwell.tailwater.data.dayLabel
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.hourLabel
import com.crcaldwell.tailwater.data.hours
import com.crcaldwell.tailwater.data.localDate
import com.crcaldwell.tailwater.data.meta
import com.crcaldwell.tailwater.data.outlookLine
import com.crcaldwell.tailwater.data.pct
import com.crcaldwell.tailwater.data.rain
import com.crcaldwell.tailwater.data.timeLabel
import com.crcaldwell.tailwater.data.usace
import com.crcaldwell.tailwater.ui.StatTile
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.theme.LocalGenColors
import com.crcaldwell.tailwater.ui.theme.riskColor
import androidx.compose.material.icons.filled.Waves
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.Height
import androidx.compose.material.icons.filled.History
import java.time.LocalDate

@Composable
fun Note(text: String) = Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))

@Composable
private fun HourAxis() {
    Row(Modifier.fillMaxWidth().padding(top = 2.dp)) {
        listOf(0, 6, 12, 18).forEach { Text(hourLabel(it), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f)) }
    }
}

// ---------- Schedule ----------
@Composable
fun ScheduleTab(f: DamFeed) {
    val today = Clock.today()
    val days = f.schedule.sortedByDescending { it.date }
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionCard("SWPA generation schedule", "Southwestern Power Administration posts the next day's schedule each afternoon (weekend and Monday on Friday).") {
            if (days.isEmpty()) Text("No schedules yet.", color = MaterialTheme.colorScheme.onSurfaceVariant)
            days.forEachIndexed { i, d ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 10.dp), color = MaterialTheme.colorScheme.outlineVariant)
                val date = LocalDate.parse(d.date)
                val sched = d.scheduledMwh ?: d.scheduledMw?.sum() ?: 0.0
                val actual = d.actualMwh?.filterNotNull() ?: emptyList()
                Text(dayLabel(date, true), style = MaterialTheme.typography.titleSmall, color = if (date == today) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface)
                Text(buildString {
                    append("${fmt(sched)} MWh planned")
                    if (actual.isNotEmpty()) append(" · ${fmt(actual.sum())} MWh actual${if (date == today) " so far" else ""}")
                    if ((d.versions ?: 1) > 1) append(" · revised ${d.versions!! - 1}×")
                }, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                DayStrip(f, d, if (date == today) Clock.hour() else null)
                if (date == today) HourAxis()
            }
        }
        Note("Solid bars: scheduled MW. Lines: metered MWh. Revisions are archived hourly by our server.")
    }
}

@Composable
private fun DayStrip(f: DamFeed, d: ScheduleDay, nowHour: Int?) {
    val g = LocalGenColors.current
    val off = MaterialTheme.colorScheme.outlineVariant
    val line = MaterialTheme.colorScheme.onSurface
    val cap = f.dam.units * f.dam.unitMw
    Canvas(Modifier.fillMaxWidth().height(40.dp).padding(top = 6.dp)) {
        val gap = 1.5.dp.toPx()
        val bw = (size.width - gap * 23) / 24
        for (h in 0 until 24) {
            val x = h * (bw + gap)
            val mw = d.scheduledMw?.getOrNull(h)
            val a = d.actualMwh?.getOrNull(h)
            if (mw != null) {
                val col = when { mw >= f.dam.unitMw / 2 -> g.gen; mw > 0 -> g.gen.copy(alpha = 0.45f); else -> off }
                val hh = if (mw > 0) maxOf(size.height * 0.12f, (size.height * (mw / cap)).toFloat().coerceAtMost(size.height)) else 2.dp.toPx()
                drawRoundRect(col, Offset(x, size.height - hh), Size(bw, hh), CornerRadius(2.dp.toPx()))
            }
            if (a != null && a > 0) {
                val y = size.height - (size.height * (a / cap)).toFloat().coerceAtMost(size.height)
                drawLine(line, Offset(x, y), Offset(x + bw, y), 2.dp.toPx())
            }
            if (nowHour == h) drawRect(line, Offset(x - 1, 0f), Size(bw + 2, size.height), style = Stroke(1.dp.toPx()))
        }
    }
}

// ---------- Generation (our outlook) ----------
@Composable
fun GenerationTab(f: DamFeed) {
    val meta = f.meta()
    val bt = meta.backtest
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionCard("Generation outlook, next 7 days") {
            f.forecast.forEachIndexed { i, d ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 10.dp), color = MaterialTheme.colorScheme.outlineVariant)
                Text(dayLabel(d.localDate(), true), style = MaterialTheme.typography.titleSmall)
                Text("${pct(d.pGenerate)} chance · ${d.outlookLine()}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                OutlookStrip(d.hourlyP ?: emptyList(), d.likelyUnits ?: emptyList())
            }
            HourAxis()
            Note("Bar height and colour: chance of generation each hour. Numbers: the most likely unit count. Once SWPA posts a schedule, trust the Schedule tab over this.")
        }
        val usace = f.usace()
        if (usace.isNotEmpty()) SectionCard("Corps release forecast", "Daily average release published by the Corps") {
            usace.forEach { r -> ListRow(dayLabel(LocalDate.parse(r.date)), "${fmt(r.releaseCfs)} cfs average release", "≈ ${fmt(r.approxUnitHours, 1)} unit-hours") }
        }
        val rain = f.rain()
        if (rain.isNotEmpty()) SectionCard("Rain forecast", "National Weather Service, at the lake") {
            rain.forEach { r -> ListRow(dayLabel(LocalDate.parse(r.date)), "${fmt(r.rainIn, 2)} in", "${r.pop ?: "–"}%") }
        }
        if (bt?.dayAccuracy != null) SectionCard("How good is the outlook?", "Model trained through ${meta.trainedThrough ?: "–"}") {
            Text("Tested on ${fmt(bt.daysScored)} past days (${bt.testPeriod ?: ""}): it called generate / no-generate correctly ${pct(bt.dayAccuracy)} of the time, versus ${pct(bt.dayAccuracyAlwaysYes)} for always guessing \"yes\".",
                style = MaterialTheme.typography.bodyMedium)
        }
    }
}

@Composable
fun ListRow(a: String, b: String, c: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(a, style = MaterialTheme.typography.titleSmall, modifier = Modifier.width(92.dp))
        Text(b, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
        Text(c, style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.End)
    }
}

@Composable
private fun OutlookStrip(p: List<Double>, units: List<Int>) {
    val colors = p.map { riskColor(it) }
    val numColor = MaterialTheme.colorScheme.onSurface
    Column {
        Canvas(Modifier.fillMaxWidth().height(36.dp).padding(top = 6.dp)) {
            if (p.isEmpty()) return@Canvas
            val gap = 1.5.dp.toPx()
            val bw = (size.width - gap * 23) / 24
            p.forEachIndexed { h, v ->
                val hh = maxOf(size.height * 0.06f, (size.height * v).toFloat())
                drawRoundRect(colors[h], Offset(h * (bw + gap), size.height - hh), Size(bw, hh), CornerRadius(2.dp.toPx()))
            }
        }
        if (units.any { it > 0 }) Row(Modifier.fillMaxWidth()) {
            units.forEach { u -> Text(if (u > 0) "$u" else "", fontSize = 9.sp, color = numColor, textAlign = TextAlign.Center, modifier = Modifier.weight(1f)) }
        }
    }
}

// ---------- Lake ----------
@Composable
fun LakeTab(f: DamFeed) {
    val rows = f.hours().filter { it.lake != null }
    if (rows.isEmpty()) { Text("No lake readings.", Modifier.padding(top = 14.dp), color = MaterialTheme.colorScheme.onSurfaceVariant); return }
    val vals = rows.map { it.lake!! }
    val top = f.dam.topConservationFt ?: vals.max()
    val first = vals.first(); val last = vals.last()
    fun signed(v: Double, d: Int = 2) = (if (v >= 0) "+" else "") + fmt(v, d)
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatTile(Icons.Filled.Waves, "Lake level", fmt(last, 2), "ft", timeLabel(rows.last().start.toString()), Modifier.weight(1f))
            StatTile(Icons.Filled.Flag, "Full pool", fmt(top, 2), "ft", "Top of conservation pool", Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatTile(Icons.Filled.Height, "vs. full pool", signed(last - top), "ft", if (last < top) "Below full" else "Above full", Modifier.weight(1f))
            StatTile(Icons.Filled.History, "30-day change", signed(last - first), "ft", "Since ${timeLabel(rows.first().start.toString()).substringBefore(",")}", Modifier.weight(1f))
        }
        SectionCard("Last 30 days", "Dashed line: top of the conservation (full) pool. Flood pool tops out at ${fmt(f.dam.topFloodFt, 1)} ft.") {
            val lo = minOf(vals.min(), top) - 0.5
            val hi = maxOf(vals.max(), top) + 0.5
            val lineCol = MaterialTheme.colorScheme.primary
            val refCol = MaterialTheme.colorScheme.outline
            Canvas(Modifier.fillMaxWidth().height(180.dp)) {
                fun y(v: Double) = (size.height * (1 - (v - lo) / (hi - lo))).toFloat()
                drawLine(refCol, Offset(0f, y(top)), Offset(size.width, y(top)), 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 8f)))
                val path = Path()
                vals.forEachIndexed { i, v -> val x = size.width * i / (vals.size - 1).coerceAtLeast(1); if (i == 0) path.moveTo(x, y(v)) else path.lineTo(x, y(v)) }
                drawPath(path, lineCol, style = Stroke(2.dp.toPx()))
            }
            Row(Modifier.fillMaxWidth()) {
                Text("${fmt(lo, 1)}–${fmt(hi, 1)} ft", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

// ---------- Data ----------
@Composable
fun DataTab(f: DamFeed) {
    val rows = f.hours().reversed()
    val ctx = LocalContext.current
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionCard("Hourly data", "Last ${rows.size} hours · newest first · Central time") {
            FilledTonalButton(onClick = {
                val csv = (listOf("hour_start,gen_mwh,turbine_cfs,spill_cfs,release_cfs,lake_ft,tailwater_ft") +
                    f.hours().map { r -> listOf(r.start, r.gen, r.turbine, r.spill, r.release, r.lake, r.tail).joinToString(",") { it?.toString() ?: "" } }).joinToString("\n")
                ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/csv")
                    .putExtra(Intent.EXTRA_SUBJECT, "${f.dam.name} hourly data").putExtra(Intent.EXTRA_TEXT, csv), "Share CSV"))
            }) { Icon(Icons.Outlined.Share, null); Text("  Share as CSV") }
            Row(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp)) {
                listOf("Hour" to 1.6f, "MWh" to 1f, "Turb cfs" to 1.1f, "Spill" to 0.8f, "Lake ft" to 1.1f, "TW ft" to 1f).forEach { (h, w) ->
                    Text(h, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(w))
                }
            }
            rows.take(7 * 24).forEach { r ->
                Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                    val cell = MaterialTheme.typography.bodySmall
                    Text(r.start.atZoneSameInstant(com.crcaldwell.tailwater.data.CENTRAL).format(java.time.format.DateTimeFormatter.ofPattern("M/d ha", java.util.Locale.US)), style = cell, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1.6f))
                    Text(fmt(r.gen), style = cell, modifier = Modifier.weight(1f))
                    Text(fmt(r.turbine), style = cell, modifier = Modifier.weight(1.1f))
                    Text(fmt(r.spill), style = cell, modifier = Modifier.weight(0.8f))
                    Text(fmt(r.lake, 2), style = cell, modifier = Modifier.weight(1.1f))
                    Text(fmt(r.tail, 2), style = cell, modifier = Modifier.weight(1f))
                }
            }
            if (rows.size > 7 * 24) Note("Showing the last 7 days here; the CSV has all ${rows.size} hours.")
        }
        SectionCard("Data sources") {
            Text("• Generation, releases, lake and tailwater: U.S. Army Corps of Engineers (CWMS), hour ending, Central time", style = MaterialTheme.typography.bodyMedium)
            Text("• Schedules: Southwestern Power Administration", style = MaterialTheme.typography.bodyMedium)
            Note("Feed updated ${ago(f.generatedAt)}")
        }
    }
}
