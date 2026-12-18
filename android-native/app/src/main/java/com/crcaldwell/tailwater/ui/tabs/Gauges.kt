package com.crcaldwell.tailwater.ui.tabs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.GaugeFile
import com.crcaldwell.tailwater.data.WaterTemp
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.data.timeLabel
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.components.Overline
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.ValueText
import kotlinx.serialization.json.JsonObject
import java.time.Instant

/** USGS parameter codes the apps show: label, unit, decimals. */
val PARAM = mapOf("00060" to Triple("Flow", "cfs", 0), "00065" to Triple("Stage", "ft", 2), "00010" to Triple("Water temp", "°F", 1),
    "62614" to Triple("Lake level", "ft", 2), "62615" to Triple("Lake level", "ft", 2))

fun GaugeFile.latest(code: String): Pair<Long, Double>? = series[code]?.lastOrNull()?.takeIf { it.size >= 2 }?.let { it[0].toLong() to it[1] }

/** River gauges panel (server copy of USGS readings). gauges = [{usgs, name, note}]. */
@Composable
fun GaugesPanel(gauges: List<JsonObject>) {
    if (gauges.isEmpty()) return
    val repo = LocalRepo.current
    val files by produceState<List<GaugeFile?>>(emptyList(), gauges) { value = gauges.map { g -> repo?.gauge(g.s("usgs") ?: "") } }
    SectionCard("River gauges", "U.S. Geological Survey") {
        gauges.forEachIndexed { i, g ->
            if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
            Text(g.s("name") ?: "", style = MaterialTheme.typography.titleSmall)
            g.s("note")?.let { Note(it) }
            val f = files.getOrNull(i)
            val vals = PARAM.keys.mapNotNull { k -> f?.latest(k)?.let { k to it } }
            if (vals.isEmpty()) Text("No recent readings", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            else Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                vals.forEach { (k, v) ->
                    val (label, unit, dg) = PARAM.getValue(k)
                    Column { Overline(label); ValueText(fmt(if (k == "00010") c2f(v.second) else v.second, dg), unit, 20) }
                }
            }
            val last = vals.maxOfOrNull { it.second.first }
            if (last != null) Note("${timeLabel(Instant.ofEpochSecond(last).toString())} · USGS ${g.s("usgs")}")
            LinkButton("USGS ${g.s("usgs")}", "https://waterdata.usgs.gov/monitoring-location/USGS-${g.s("usgs")}/")
        }
    }
}

/** Water temperature now vs. normal for this date. */
@Composable
fun WaterTempPanel(id: String) {
    val repo = LocalRepo.current
    val wt by produceState<WaterTemp?>(null, id) { value = repo?.waterTemp(id) }
    val sites = wt?.sites ?: return
    if (sites.isEmpty()) return
    val files by produceState<List<GaugeFile?>>(emptyList(), sites) { value = sites.map { repo?.gauge(it.usgs) } }
    val doy = (Clock.today().dayOfYear - 1).coerceIn(0, 364)
    SectionCard("Water temperature") {
        sites.forEachIndexed { i, s ->
            if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
            Text(s.name, style = MaterialTheme.typography.titleSmall)
            val cur = c2f(files.getOrNull(i)?.latest("00010")?.second)
            val n = s.normalByDoy.getOrNull(doy)
            Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Column { Overline("Now"); ValueText(cur?.let { fmt(it, 1) } ?: "–", if (cur != null) "°F" else "", 20) }
                if (n != null && n.size >= 3) Column { Overline("Normal today"); ValueText("${fmt(n[0])}–${fmt(n[2])}", "°F", 20) }
            }
        }
        Note(wt?.note ?: "Normal range = 10th to 90th percentile for this date${sites[0].years?.let { ", $it" } ?: ""}. ${wt?.source ?: ""}")
    }
}
