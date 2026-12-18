package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.clickable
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
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.GaugeFile
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.data.TroutWater
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.fmt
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

/** Home card for a no-schedule water: outline, season, live flow and water temperature. */
@Composable
fun TroutCard(w: TroutWater, m: RiverMap?, gauges: List<GaugeFile?>, onOpen: (String) -> Unit) {
    fun latest(code: String) = gauges.firstNotNullOfOrNull { it?.latest(code)?.second }
    val flow = latest("00060"); val temp = c2f(latest("00010"))
    Card(Modifier.fillMaxWidth().clickable { onOpen(w.id) }, shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)) {
        Column(Modifier.padding(16.dp)) {
            Row {
                Column(Modifier.weight(1f)) {
                    Text(w.name, style = MaterialTheme.typography.titleLarge)
                    w.subtitle?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
                RiverOutline(m, Modifier.size(92.dp, 50.dp))
            }
            w.season?.let {
                Row(Modifier.padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.CalendarMonth, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                    Text("  $it", style = MaterialTheme.typography.labelLarge)
                }
            }
            Row(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                if (flow != null) Column { Overline("Flow"); ValueText(fmt(flow), "cfs") }
                if (temp != null) Column { Overline("Water"); ValueText(fmt(temp), "°F") }
                if (flow == null && temp == null) Text("Live USGS gauge", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WaterScreen(id: String, tab: String, onTab: (String) -> Unit, onBack: () -> Unit) {
    val repo = LocalRepo.current
    val fi by produceState<JsonObject?>(null, id) { value = repo?.jsonFile("fishing/$id.json") }
    val m by produceState<RiverMap?>(null, id) { value = repo?.map(id) }
    val sel = WATER_TABS.indexOfFirst { it.first == tab }.coerceAtLeast(0)
    val w = fi.o("water")
    Column(Modifier.fillMaxSize()) {
        TopAppBar(
            navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "All rivers") } },
            title = {
                Column {
                    Text(w.s("name") ?: "…", style = MaterialTheme.typography.titleLarge)
                    w.s("subtitle")?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
            },
            actions = { RiverOutline(m, Modifier.size(64.dp, 36.dp).padding(end = 8.dp)) },
            colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
        )
        PrimaryScrollableTabRow(selectedTabIndex = sel, edgePadding = 8.dp, containerColor = MaterialTheme.colorScheme.surface) {
            WATER_TABS.forEachIndexed { i, (key, label) ->
                Tab(selected = i == sel, onClick = { onTab(key) }, text = { Text(label) },
                    selectedContentColor = MaterialTheme.colorScheme.primary, unselectedContentColor = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        val f = fi
        if (f == null) { Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }; return@Column }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            when (WATER_TABS[sel].first) {
                "now" -> WaterNow(id, f)
                "weather" -> WeatherTab(id, w.d("lat"), w.d("lon"))
                "report" -> ReportTab(null, id)
                "map" -> MapTab(id)
                "regulations" -> RegulationsTab(f.o("regulations"))
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun WaterNow(id: String, fi: JsonObject) {
    val w = fi.o("water")
    val map = fi.o("map")
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AlertsBanner(w.d("lat"), w.d("lon"))
        Card(Modifier.fillMaxWidth().padding(top = 14.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer), shape = RoundedCornerShape(12.dp)) {
            Row(Modifier.padding(12.dp)) {
                Icon(Icons.Outlined.Info, null, Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text(if (w.s("kind") == "spring_fed") "Spring-fed river: flows are steady and there is no generation schedule."
                    else "No public generation schedule here. Call the generation line before you wade, and watch the water.", style = MaterialTheme.typography.bodyMedium)
            }
        }
        fi.o("regulations").s("summary")?.let { SectionCard("On the water") { Text(it, style = MaterialTheme.typography.bodyMedium); Note("Full regulations are on the Regulations tab.") } }
        GaugesPanel(map.a("gauges").objs())
        WaterTempPanel(id)
        val reaches = map.a("reaches").objs()
        if (reaches.isNotEmpty()) SectionCard("Dams and generation") {
            reaches.forEachIndexed { i, r ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
                Text(r.s("name") ?: "", style = MaterialTheme.typography.titleSmall)
                r.s("dam")?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                r.s("generation_phone")?.let { Row(verticalAlignment = Alignment.CenterVertically) { Text("Generation info: ", style = MaterialTheme.typography.bodyMedium); PhoneButton(it) } }
                r.s("note")?.let { Note(it) }
            }
        }
        val links = map.a("links").objs()
        if (links.isNotEmpty()) SectionCard("Links") { links.forEach { LinkButton(it.s("title") ?: "Link", it.s("url")) } }
    }
}
