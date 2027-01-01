package com.crcaldwell.tailwater.ui.tabs

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Phishing
import androidx.compose.material.icons.outlined.Timeline
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.nextGeneration
import com.crcaldwell.tailwater.data.timeLabel
import com.crcaldwell.tailwater.data.windowSummary
import com.crcaldwell.tailwater.ui.NextLine
import com.crcaldwell.tailwater.ui.components.BigStripLabels
import com.crcaldwell.tailwater.ui.components.LegendRow
import com.crcaldwell.tailwater.ui.components.NoteText
import com.crcaldwell.tailwater.ui.components.Overline
import com.crcaldwell.tailwater.ui.theme.Tw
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.lowWater
import com.crcaldwell.tailwater.ui.CautionBanner
import com.crcaldwell.tailwater.ui.LocalTick
import com.crcaldwell.tailwater.ui.liveStatus
import com.crcaldwell.tailwater.ui.components.StripNotes
import com.crcaldwell.tailwater.data.dayLabel
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.last48
import com.crcaldwell.tailwater.data.localDate
import com.crcaldwell.tailwater.data.outlookDays
import com.crcaldwell.tailwater.data.outlookLine
import com.crcaldwell.tailwater.data.pct
import com.crcaldwell.tailwater.data.twoDayCells
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.crcaldwell.tailwater.ui.StatGrid
import com.crcaldwell.tailwater.ui.components.GenStrip
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.StripLabels
import com.crcaldwell.tailwater.ui.theme.LocalGenColors
import com.crcaldwell.tailwater.ui.theme.riskColor

@Composable
fun NowTab(f: DamFeed, onTab: (String) -> Unit = {}) {
    LocalTick.current // drawn again every minute, so "Next" and the day names move on while the page stays open
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        AlertsBanner(f.dam.lat, f.dam.lon)
        CautionBanner(f)
        StatGrid(f)
        val end = f.current?.hourStart?.let { runCatching { java.time.OffsetDateTime.parse(it).plusHours(1).toString() }.getOrNull() }
        SectionCard("Today and tomorrow", if (end != null) "Readings for the hour ending ${timeLabel(end)}" else "No reading available", icon = Icons.Outlined.CalendarMonth) {
            NextLine(windowSummary(f.nextGeneration()), big = true)
            Spacer(Modifier.height(10.dp))
            GenStrip(f, 62.dp)
            StripNotes(f)
            BigStripLabels()
            LegendRow(listOfNotNull(Tw.gen to "SWPA schedule", Tw.gen.copy(alpha = 0.5f) to "Likely (our forecast)",
                (Tw.unknown.copy(alpha = 0.35f) to "No schedule: height = chance of generation").takeIf { f.twoDayCells().any { it.chance } },
                Color.White to "Now", null to "Orange bars: height = units running"))
        }
        SectionCard("Last 48 hours", "Generation, MWh per hour", icon = Icons.Outlined.Timeline) { Last48(f) }
        val days = f.outlookDays().take(4)
        if (days.isNotEmpty()) SectionCard("Next few days", icon = Icons.Outlined.WbSunny) {
            ForecastNote(f.generatedAt)
            days.forEachIndexed { i, d ->
                if (i > 0) HorizontalDivider(color = Tw.line)
                Row(Modifier.fillMaxWidth().padding(vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(dayLabel(d.localDate()), fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.widthIn(min = 84.dp))
                    Spacer(Modifier.width(10.dp))
                    Box(Modifier.size(9.dp).background(riskColor(d.pGenerate), CircleShape))
                    Spacer(Modifier.width(10.dp))
                    Text(f.outlookLine(d), fontSize = 16.sp, color = Tw.ink, modifier = Modifier.weight(1f))
                    Text(pct(d.pGenerate), fontSize = 14.sp, color = Tw.mut)
                }
            }
            NoteText("Chance of generation, from our generation outlook.")
        }
        OnTheWater(f, onTab)
        WaterTempPanel(f.dam.id)
    }
}

@Composable
private fun Last48(f: DamFeed) {
    val rows = f.last48()
    val missing = rows.count { it.gen == null }
    if (missing == rows.size) { Text("No generation readings available. This does not mean the dam was off.", color = Tw.mut, fontSize = 16.sp); return }
    if (missing == 0 && rows.none { it.gen!! > 0 }) { Text("No generation in the last 48 hours.", color = Tw.mut, fontSize = 16.sp); return }
    val full = f.dam.units?.let { u -> f.dam.unitMw?.let { u * it } }
    val cap = maxOf(1.0, full ?: 0.0, rows.maxOf { it.gen ?: 0.0 })
    val read = rows.mapNotNull { it.gen }
    val words = "Bar chart of generation in the last 48 hours: ${read.count { it > 0 }} hours with generation, at most ${fmt(read.max())} MWh in an hour" +
        if (missing > 0) ", $missing without a reading." else "."
    Canvas(Modifier.fillMaxWidth().height(140.dp).semantics { contentDescription = words }) {
        val slot = size.width / rows.size
        rows.forEachIndexed { i, r ->
            val v = r.gen
            if (v == null) drawRect(Tw.unknown.copy(alpha = 0.18f), Offset(i * slot, 0f), Size(slot * 0.85f, size.height))
            else if (v > 0) { val h = (size.height * (v / cap)).toFloat(); drawRect(Tw.gen, Offset(i * slot, size.height - h), Size(slot * 0.85f, h)) }
        }
    }
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxWidth().height(18.dp)) {
        val w = maxWidth
        rows.forEachIndexed { i, r ->
            val t = r.start.atZoneSameInstant(com.crcaldwell.tailwater.data.CENTRAL)
            if (t.hour == 0) Text(dayLabel(t.toLocalDate()), fontSize = 11.sp, color = Tw.mut, modifier = Modifier.offset(x = w * (i.toFloat() / rows.size)))
        }
    }
    NoteText(listOfNotNull(full?.let { "Scale: ${fmt(f.dam.units)} units = ${fmt(it)} MWh per hour." },
        missing.takeIf { it > 0 }?.let { "$it hour${if (it == 1) " has" else "s have"} no reading (shown grey)." }).joinToString(" "))
}

@Composable
private fun OnTheWater(f: DamFeed, onTab: (String) -> Unit) {
    val fr = f.flyReport ?: return
    val low = f.lowWater(f.liveStatus())
    val fl = when (low) { null -> emptyList(); true -> fr.lowWater; false -> fr.generation }
    SectionCard("On the water", icon = Icons.Outlined.Phishing) {
        fr.hotFly?.let { h ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.background(Tw.gen.copy(alpha = 0.18f), CircleShape).padding(horizontal = 8.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Star, null, tint = Tw.gen, modifier = Modifier.size(12.dp))
                    Text(" " + (h.label ?: "Hot fly").uppercase(), color = Tw.gen, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
                Spacer(Modifier.width(6.dp))
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(h.name ?: h.title ?: "") }
                    h.size?.let { append(" #$it") }
                }, fontSize = 16.sp)
            }
        }
        if (fl.isNotEmpty()) {
            Overline(if (low == false) "Flies to try · generation" else "Flies to try · low water", modifier = Modifier.padding(top = 8.dp))
            Text(fl.take(3).joinToString(" · ") { it.name + (it.size?.let { s -> " #$s" } ?: "") }, fontSize = 16.sp, modifier = Modifier.padding(top = 4.dp))
        }
        Text("Flies, hatches and reports ›", color = Tw.lakeEdge, fontSize = 16.sp, modifier = Modifier.padding(top = 6.dp).clickable { onTab("report") })
    }
}

@Composable
fun PlaceholderTab(name: String) {
    SectionCard(name) { Text("This tab is still being built for Android.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
}
