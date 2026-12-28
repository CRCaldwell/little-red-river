package com.crcaldwell.tailwater.ui.tabs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.foundation.clickable
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.ui.LocalRefresh
import com.crcaldwell.tailwater.ui.RefreshLoop
import com.crcaldwell.tailwater.ui.components.NoteText
import com.crcaldwell.tailwater.ui.theme.Tw
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.data.GaugeFile
import com.crcaldwell.tailwater.data.WaterTemp
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.gaugeSeen
import com.crcaldwell.tailwater.data.gaugesSeen
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.LocalTick
import com.crcaldwell.tailwater.ui.SavedLine
import com.crcaldwell.tailwater.ui.components.Overline
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.ValueText
import kotlinx.serialization.json.JsonObject

/** USGS parameter codes the apps show: label, unit, decimals. */
val PARAM = mapOf("00060" to Triple("Flow", "cfs", 0), "00065" to Triple("Stage", "ft", 2), "00010" to Triple("Water temp", "°F", 1),
    "62614" to Triple("Lake level", "ft", 2), "62615" to Triple("Lake level", "ft", 2))

fun GaugeFile.latest(code: String): Pair<Long, Double>? = series[code]?.lastOrNull()?.takeIf { it.size >= 2 }?.let { it[0].toLong() to it[1] }

/** River gauges panel (server copy of USGS readings). gauges = [{usgs, name, note}]. */
@Composable
fun GaugesPanel(gauges: List<JsonObject>) {
    if (gauges.isEmpty()) return
    val repo = LocalRepo.current
    LocalTick.current // a reading keeps ageing while the screen is open
    val refresh = LocalRefresh.current
    var files by remember(gauges) { mutableStateOf<List<FeedRepository.Read<GaugeFile>?>>(emptyList()) }
    RefreshLoop(gauges to refresh) { first -> files = gauges.map { repo?.gauge(it.s("usgs") ?: "", fresh = !first || refresh > 0) } }
    SectionCard("River gauges", "U.S. Geological Survey") {
        gauges.forEachIndexed { i, g ->
            if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = Tw.line)
            Text(g.s("name") ?: "", fontWeight = FontWeight.Bold, fontSize = 16.sp)
            g.s("note")?.let { NoteText(it) }
            val f = files.getOrNull(i)?.value
            val vals = PARAM.keys.mapNotNull { k -> f?.latest(k)?.let { k to it } }
            if (vals.isEmpty()) Text("No recent readings", fontSize = 16.sp, color = Tw.mut)
            else Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                vals.forEach { (k, v) ->
                    val (label, unit, dg) = PARAM.getValue(k)
                    GaugeValue(label, fmt(if (k == "00010") c2f(v.second) else v.second, dg), unit)
                }
            }
            if (vals.isNotEmpty()) SavedLine(files.getOrNull(i)?.offline)
            if (vals.isNotEmpty()) {
                val ctx = androidx.compose.ui.platform.LocalContext.current
                Text(buildAnnotatedString {
                    gaugesSeen(vals.map { (k, v) -> PARAM.getValue(k).first to v.first }).forEach { withStyle(SpanStyle(color = if (it.late) Tw.warnInk else Tw.mut)) { append("${it.text} · ") } }
                    withStyle(SpanStyle(color = Tw.lakeEdge)) { append("USGS ${g.s("usgs")}") }
                }, fontSize = 13.sp, color = Tw.mut, modifier = Modifier.padding(top = 8.dp).clickable {
                    ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://waterdata.usgs.gov/monitoring-location/USGS-${g.s("usgs")}/")))
                })
            }
        }
    }
}

/** Label over a big value (web: .gv). */
@Composable
fun GaugeValue(label: String, value: String, unit: String) {
    Column(Modifier.padding(top = 6.dp)) {
        Text(label, fontSize = 13.sp, color = Tw.mut)
        Text(buildAnnotatedString {
            append(value)
            if (unit.isNotEmpty()) withStyle(SpanStyle(fontSize = 13.sp, color = Tw.mut, fontWeight = FontWeight.Normal)) { append(" $unit") }
        }, fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Tw.ink)
    }
}

/** Water temperature now vs. normal for this date. */
@Composable
fun WaterTempPanel(id: String) {
    val repo = LocalRepo.current
    val read by produceState<FeedRepository.Read<WaterTemp>?>(null, id) { value = repo?.waterTemp(id) }
    LocalTick.current
    val wt = read?.value
    val sites = wt?.sites ?: return
    if (sites.isEmpty()) return
    val refresh = LocalRefresh.current
    var files by remember(sites) { mutableStateOf<List<FeedRepository.Read<GaugeFile>?>>(emptyList()) }
    RefreshLoop(sites to refresh) { first -> files = sites.map { repo?.gauge(it.usgs, fresh = !first || refresh > 0) } }
    val doy = (Clock.today().dayOfYear - 1).coerceIn(0, 364)
    SectionCard("Water temperature") {
        sites.forEachIndexed { i, s ->
            if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = Tw.line)
            Text(s.name, fontWeight = FontWeight.Bold, fontSize = 16.sp)
            val reading = files.getOrNull(i)?.value?.latest("00010")
            val cur = c2f(reading?.second)
            val seen = reading?.first?.let(::gaugeSeen)
            val n = s.normalByDoy.getOrNull(doy)
            Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                GaugeValue(if (seen?.late == true) "Last reading" else "Now", cur?.let { fmt(it, 1) } ?: "–", if (cur != null) "°F" else "")
                if (n != null && n.size >= 3) GaugeValue("Normal today", "${fmt(n[0])}–${fmt(n[2])}", "°F")
            }
            seen?.let { Text(it.text, fontSize = 13.sp, color = if (it.late) Tw.warnInk else Tw.mut, modifier = Modifier.padding(top = 6.dp)) }
            SavedLine(read?.offline == true || (cur != null && files.getOrNull(i)?.offline == true))
        }
        HorizontalDivider(Modifier.padding(top = 8.dp), color = Tw.line)
        NoteText(wt?.note ?: "Normal range = 10th to 90th percentile for this date${sites[0].years?.let { ", $it" } ?: ""}. ${wt?.source ?: ""}")
    }
}
