package com.crcaldwell.tailwater.ui.tabs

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
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.data.dayLabel
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.genStatus
import com.crcaldwell.tailwater.data.hours
import com.crcaldwell.tailwater.data.localDate
import com.crcaldwell.tailwater.data.outlookLine
import com.crcaldwell.tailwater.data.pct
import com.crcaldwell.tailwater.data.twoDayCells
import com.crcaldwell.tailwater.ui.HeroCard
import com.crcaldwell.tailwater.ui.StatGrid
import com.crcaldwell.tailwater.ui.components.GenStrip
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.StripLabels
import com.crcaldwell.tailwater.ui.theme.LocalGenColors
import com.crcaldwell.tailwater.ui.theme.riskColor

@Composable
fun NowTab(f: DamFeed) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AlertsBanner(f.dam.lat, f.dam.lon)
        HeroCard(f)
        StatGrid(f)
        SectionCard("Today and tomorrow", "Bar height = units running") {
            GenStrip(f.twoDayCells(), f.dam.units, 76.dp, nowLine = true)
            StripLabels(listOf("Today", "noon", "Tomorrow", "noon", ""))
            Legend()
        }
        SectionCard("Last 48 hours", "Generation, MWh per hour") { Last48(f) }
        if (f.forecast.isNotEmpty()) SectionCard("Next few days") {
            f.forecast.take(4).forEach { d ->
                Row(Modifier.fillMaxWidth().height(44.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(dayLabel(d.localDate()), style = MaterialTheme.typography.titleSmall, modifier = Modifier.width(84.dp))
                    Box(Modifier.size(10.dp).background(riskColor(d.pGenerate), CircleShape))
                    Spacer(Modifier.width(12.dp))
                    Text(d.outlookLine(), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                    Text(pct(d.pGenerate), style = MaterialTheme.typography.bodyMedium)
                }
            }
            Text("Chance of generation, from our generation outlook.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        OnTheWater(f)
        WaterTempPanel(f.dam.id)
    }
}

@Composable
private fun Legend() {
    val g = LocalGenColors.current
    Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        LegendItem(g.gen, "SWPA schedule")
        LegendItem(g.gen.copy(alpha = 0.42f), "Likely (our forecast)")
    }
}

@Composable
private fun LegendItem(c: Color, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(10.dp).background(c, RoundedCornerShape(3.dp)))
        Spacer(Modifier.width(5.dp))
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Last48(f: DamFeed) {
    val rows = f.hours().takeLast(48)
    val total = rows.sumOf { it.gen ?: 0.0 }
    if (rows.isEmpty() || total <= 0.0) {
        Text("No generation in the last 48 hours.", color = MaterialTheme.colorScheme.onSurfaceVariant)
        return
    }
    val cap = f.dam.units * f.dam.unitMw
    val g = LocalGenColors.current
    val base = MaterialTheme.colorScheme.outlineVariant
    Canvas(Modifier.fillMaxWidth().height(70.dp)) {
        val gap = 1.5.dp.toPx()
        val bw = (size.width - gap * (rows.size - 1)) / rows.size
        rows.forEachIndexed { i, r ->
            val v = r.gen ?: 0.0
            val h = if (v > 0) maxOf(3.dp.toPx(), (size.height * (v / cap)).toFloat().coerceAtMost(size.height)) else 2.dp.toPx()
            drawRoundRect(if (v > 0) g.gen else base, Offset(i * (bw + gap), size.height - h), Size(bw, h), CornerRadius(2.dp.toPx()))
        }
    }
    StripLabels(listOf("48 hours ago", "24 hours ago", "Now"))
    Text("${fmt(total)} MWh generated in all", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 6.dp))
}

@Composable
private fun OnTheWater(f: DamFeed) {
    val fr = f.flyReport ?: return
    val st = f.genStatus()
    val fl = if (st == GenStatus.ON) fr.generation else fr.lowWater
    if (fr.hotFly == null && fl.isEmpty()) return
    SectionCard("On the water") {
        fr.hotFly?.let { h ->
            Text(buildAnnotatedString {
                withStyle(SpanStyle(color = MaterialTheme.colorScheme.tertiary, fontWeight = FontWeight.Medium)) { append((h.label ?: "Hot fly").uppercase() + "  ") }
                append(listOfNotNull(h.name ?: h.title, h.size?.let { "#$it" }).joinToString(" "))
            }, style = MaterialTheme.typography.bodyMedium)
        }
        if (fl.isNotEmpty()) {
            Text(if (st == GenStatus.ON) "FLIES TO TRY · GENERATION" else "FLIES TO TRY · LOW WATER", style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 10.dp))
            Text(fl.take(3).joinToString(" · ") { it.name + (it.size?.let { s -> " #$s" } ?: "") }, style = MaterialTheme.typography.bodyMedium)
        }
    }
}

@Composable
fun PlaceholderTab(name: String) {
    SectionCard(name) { Text("This tab is still being built for Android.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
}
