package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.clickable
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Call
import androidx.compose.material.icons.outlined.Phishing
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.ui.components.Pill
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PrimaryScrollableTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.GaugeFile
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.data.TroutWater
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.gaugeSeen
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.ui.components.Overline
import com.crcaldwell.tailwater.ui.components.RiverOutline
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.ValueText
import com.crcaldwell.tailwater.ui.tabs.AlertsBanner
import com.crcaldwell.tailwater.ui.tabs.GaugesPanel
import com.crcaldwell.tailwater.ui.tabs.LinkButton
import com.crcaldwell.tailwater.ui.tabs.MapTab
import com.crcaldwell.tailwater.ui.tabs.Note
import com.crcaldwell.tailwater.ui.tabs.PhoneButton
import com.crcaldwell.tailwater.ui.tabs.RegulationsTab
import com.crcaldwell.tailwater.ui.tabs.ReportTab
import com.crcaldwell.tailwater.ui.tabs.WaterTempPanel
import com.crcaldwell.tailwater.ui.tabs.WeatherTab
import com.crcaldwell.tailwater.ui.tabs.latest
import kotlinx.serialization.json.JsonObject

/** Same tabs as the Apple apps for waters with no generation schedule. */
val WATER_TABS = listOf("now" to "Now", "weather" to "Weather", "report" to "Hatches", "map" to "Maps", "regulations" to "Regulations")

/** Home card for a no-schedule water: outline, season, live flow and water temperature (web: .card.small). */
@Composable
fun TroutCard(w: TroutWater, m: RiverMap?, gauges: List<GaugeFile?>, onOpen: (String) -> Unit, saved: Boolean = false) {
    fun latest(code: String) = gauges.firstNotNullOfOrNull { it?.latest(code) }
    val flow = latest("00060"); val temp = latest("00010")
    LocalTick.current // the reading keeps ageing while the screen is open
    val seen = listOfNotNull(flow, temp).minOfOrNull { it.first }?.let(::gaugeSeen) // the older of the two
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxWidth().heightIn(min = 170.dp).homeCard(Tw.water.copy(alpha = 0.22f), Tw.water.copy(alpha = 0.3f)).clickable { onOpen(w.id) }) {
        // Outline art never shares space with text (web .card.small rule): its own box bottom-right, text held to 64% - 34dp.
        val textMax = maxWidth * 0.64f - 34.dp
        RiverOutline(m, Modifier.align(Alignment.BottomEnd).padding(end = 18.dp, bottom = 18.dp).size(maxWidth * 0.36f, 72.dp), riverWidth = 2.dp)
        Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Column {
                Text(w.name, fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 22.sp, color = Tw.ink)
                w.subtitle?.let { Text(it, fontSize = 15.sp, color = Tw.mut) }
            }
            w.season?.let { Box(Modifier.widthIn(max = textMax)) { Pill(it, Tw.lakeEdge, Icons.Outlined.CalendarMonth) } }
            Row(Modifier.padding(top = 6.dp).widthIn(max = textMax), horizontalArrangement = Arrangement.spacedBy(22.dp)) {
                if (flow != null) BigStat("Flow", fmt(flow.second), "cfs")
                if (temp != null) BigStat("Water", fmt(c2f(temp.second)), "°F")
                if (flow == null && temp == null) Text("Live USGS gauge", fontSize = 16.sp, color = Tw.mut)
            }
            if (seen != null) Text(seen.text, fontSize = 13.sp, color = if (seen.late) Tw.warnInk else Tw.mut, modifier = Modifier.widthIn(max = textMax))
            SavedLine(saved && (flow != null || temp != null), Modifier.widthIn(max = textMax))
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WaterScreen(id: String, tab: String, onTab: (String) -> Unit, onBack: () -> Unit) {
    val repo = LocalRepo.current
    var reload by androidx.compose.runtime.remember { androidx.compose.runtime.mutableIntStateOf(0) }
    val read by produceState<FeedRepository.Read<JsonObject>?>(null, id, reload) { value = repo?.jsonFile("fishing/$id.json", if (reload > 0) 0L else 3600_000L) }
    val fi = read?.value
    val m by produceState<RiverMap?>(null, id) { value = repo?.map(id) }
    val sel = WATER_TABS.indexOfFirst { it.first == tab }.coerceAtLeast(0)
    val w = fi.o("water")
    Column(Modifier.fillMaxSize()) {
        RiverHero(w.s("name") ?: "…", w.s("subtitle"), m, onBack, { reload++ }, onMap = { onTab("map") }, pill = w.s("season")?.let { season -> { Pill(season, Tw.lakeEdge, Icons.Outlined.CalendarMonth) } })
        PillTabs(WATER_TABS, sel, onTab)
        if (fi == null) { SafetyLine(Modifier.padding(horizontal = 16.dp, vertical = 12.dp)); Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }; return@Column }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            Spacer(Modifier.height(12.dp))
            SafetyLine()
            if (read?.offline == true) { Spacer(Modifier.height(12.dp)); OfflineBanner() }
            when (WATER_TABS[sel].first) {
                "now" -> WaterNow(id, fi, onTab)
                "weather" -> WeatherTab(id, w.d("lat"), w.d("lon"))
                "report" -> ReportTab(null, id)
                "map" -> MapTab(id, fi.o("regulations"))
                "regulations" -> RegulationsTab(fi.o("regulations"))
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun WaterNow(id: String, fi: JsonObject, onTab: (String) -> Unit) {
    val w = fi.o("water")
    val map = fi.o("map")
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        AlertsBanner(w.d("lat"), w.d("lon"))
        Text(if (w.s("kind") == "spring_fed") "Spring-fed river with no generation schedule. Heavy rain can still raise the river fast: watch the water, not just your phone."
            else "No public generation schedule here. Call the generation line before you wade, and watch the water.",
            fontSize = 14.sp, color = Color(0xFFCFE8FB),
            modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Tw.min.copy(alpha = 0.10f))
                .border(1.dp, Tw.min.copy(alpha = 0.30f), RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 12.dp))
        fi.o("regulations")?.takeIf(com.crcaldwell.tailwater.data.FeedWhole::rules).s("summary")?.let { sum ->
            SectionCard("On the water", icon = Icons.Outlined.Phishing) {
                Text(sum, fontSize = 15.sp, color = Tw.ink)
                Text("Full regulations ›", color = Tw.lakeEdge, fontSize = 15.sp, modifier = Modifier.padding(top = 8.dp).clickable { onTab("regulations") })
            }
        }
        GaugesPanel(map.a("gauges").objs())
        WaterTempPanel(id)
        val reaches = map.a("reaches").objs()
        if (reaches.isNotEmpty()) SectionCard("Dams and generation", icon = Icons.Outlined.Call) {
            reaches.forEachIndexed { i, r ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = Tw.line)
                Text(r.s("name") ?: "", fontWeight = FontWeight.Bold, color = Tw.ink)
                r.s("dam")?.let { Text(it, fontSize = 13.sp, color = Tw.mut) }
                r.s("generation_phone")?.let { Row(verticalAlignment = Alignment.CenterVertically) { Text("Generation info: ", fontSize = 15.sp, color = Tw.ink); PhoneButton(it) } }
                r.s("note")?.let { Note(it) }
            }
        }
        val links = map.a("links").objs()
        if (links.isNotEmpty()) SectionCard("Links", icon = Icons.Outlined.Link) { links.forEach { LinkButton((it.s("title") ?: "Link") + " ›", it.s("url")) } }
    }
}
