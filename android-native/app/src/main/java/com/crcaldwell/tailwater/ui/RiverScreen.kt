package com.crcaldwell.tailwater.ui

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
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Water
import androidx.compose.material.icons.filled.Waves
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PrimaryScrollableTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.genStatus
import com.crcaldwell.tailwater.data.nextGeneration
import com.crcaldwell.tailwater.data.windowSummary
import com.crcaldwell.tailwater.ui.components.RiverOutline
import com.crcaldwell.tailwater.ui.components.statusIcon
import com.crcaldwell.tailwater.ui.tabs.NowTab
import com.crcaldwell.tailwater.ui.tabs.PlaceholderTab
import com.crcaldwell.tailwater.ui.theme.statusColors

/** Same tabs, names and order as the Apple apps and the web app. */
val DAM_TABS = listOf(
    "now" to "Now", "weather" to "Weather", "schedule" to "Schedule", "generation" to "Generation", "lake" to "Lake",
    "data" to "Data", "report" to "River Report", "regulations" to "Regulations", "map" to "Maps", "research" to "Research",
)

data class RiverData(val feed: DamFeed, val map: RiverMap?)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RiverScreen(
    id: String,
    tab: String,
    state: Loadable<RiverData>,
    onTab: (String) -> Unit,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    tabContent: @Composable (String, RiverData) -> Unit = { t, d -> DefaultTab(t, d) },
) {
    val sel = DAM_TABS.indexOfFirst { it.first == tab }.coerceAtLeast(0)
    Column(Modifier.fillMaxSize()) {
        TopAppBar(
            navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "All rivers") } },
            title = {
                Column {
                    Text(TITLE[id] ?: id, style = MaterialTheme.typography.titleLarge)
                    state.value?.let { Text("${it.feed.dam.name} Dam", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
            },
            actions = {
                RiverOutline(state.value?.map, Modifier.size(64.dp, 36.dp))
                IconButton(onClick = onRefresh) { Icon(Icons.Outlined.Refresh, "Refresh") }
            },
            colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
        )
        PrimaryScrollableTabRow(selectedTabIndex = sel, edgePadding = 8.dp, containerColor = MaterialTheme.colorScheme.surface) {
            DAM_TABS.forEachIndexed { i, (key, label) ->
                Tab(selected = i == sel, onClick = { onTab(key) }, text = { Text(label) },
                    selectedContentColor = MaterialTheme.colorScheme.primary, unselectedContentColor = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        PullToRefreshBox(isRefreshing = state.refreshing, onRefresh = onRefresh, modifier = Modifier.fillMaxSize()) {
            when {
                state.value != null -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
                    if (state.offline) { Spacer(Modifier.height(12.dp)); OfflineBanner() }
                    tabContent(DAM_TABS[sel].first, state.value)
                    Spacer(Modifier.height(24.dp))
                }
                state.error != null -> ErrorBox(state.error, onRefresh)
                else -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
        }
    }
}

@Composable
fun DefaultTab(tab: String, d: RiverData) {
    when (tab) {
        "now" -> NowTab(d.feed)
        "weather" -> com.crcaldwell.tailwater.ui.tabs.WeatherTab(d.feed)
        "schedule" -> com.crcaldwell.tailwater.ui.tabs.ScheduleTab(d.feed)
        "generation" -> com.crcaldwell.tailwater.ui.tabs.GenerationTab(d.feed)
        "lake" -> com.crcaldwell.tailwater.ui.tabs.LakeTab(d.feed)
        "data" -> com.crcaldwell.tailwater.ui.tabs.DataTab(d.feed)
        "report" -> com.crcaldwell.tailwater.ui.tabs.ReportTab(d.feed, d.feed.dam.id)
        "regulations" -> com.crcaldwell.tailwater.ui.tabs.RegulationsTab(d.feed.regulations as? kotlinx.serialization.json.JsonObject)
        "research" -> com.crcaldwell.tailwater.ui.tabs.ResearchTab(d.feed.research as? kotlinx.serialization.json.JsonObject)
        "map" -> com.crcaldwell.tailwater.ui.tabs.MapTab(d.feed.dam.id)
        else -> PlaceholderTab(DAM_TABS.first { it.first == tab }.second)
    }
}

/** Big status card at the top of Now. */
@Composable
fun HeroCard(f: DamFeed) {
    val st = f.genStatus()
    val (bg, fg) = statusColors(st)
    Card(
        Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 12.dp),
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(containerColor = bg, contentColor = fg),
    ) {
        Column(Modifier.padding(18.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(statusIcon(st), null, Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text(st.text, style = MaterialTheme.typography.labelLarge)
            }
            Text(buildAnnotatedString {
                append(fmt(f.current?.releaseCfs))
                withStyle(SpanStyle(fontSize = 16.sp)) { append("  cfs released") }
            }, fontSize = 45.sp, lineHeight = 52.sp, modifier = Modifier.padding(top = 6.dp))
            Text(windowSummary(f.nextGeneration()), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 4.dp))
        }
    }
}

@Composable
fun StatTile(icon: ImageVector, label: String, value: String, unit: String, note: String, modifier: Modifier = Modifier) {
    Card(modifier, shape = RoundedCornerShape(16.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)) {
        Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(icon, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text(label.uppercase(), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Text(buildAnnotatedString {
                append(value)
                withStyle(SpanStyle(fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)) { append(" $unit") }
            }, fontSize = 28.sp, modifier = Modifier.padding(top = 8.dp))
            Text(note, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
fun StatGrid(f: DamFeed) {
    val c = f.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatTile(Icons.Filled.Bolt, "Units", fmt(c?.unitsEquiv, 1), "of ${f.dam.units}", "${fmt(c?.genMwh)} MWh this hour", Modifier.weight(1f))
            StatTile(Icons.Filled.Waves, "Lake", fmt(c?.lakeFt, 1), "ft", "${fmt(c?.lakeVsTopConservationFt, 1)} ft vs full pool", Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatTile(Icons.Filled.Speed, "Tailwater", fmt(c?.tailwaterFt, 1), "ft", "Stage below the dam", Modifier.weight(1f))
            StatTile(Icons.Filled.Water, "Turbines", fmt(c?.turbineCfs), "cfs", "Spill ${fmt(c?.spillCfs)} cfs", Modifier.weight(1f))
        }
    }
}
