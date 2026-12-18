package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.DamRef
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.flyPicks
import com.crcaldwell.tailwater.data.genStatus
import com.crcaldwell.tailwater.data.nextGeneration
import com.crcaldwell.tailwater.data.twoDayCells
import com.crcaldwell.tailwater.data.windowSummary
import com.crcaldwell.tailwater.ui.components.GenStrip
import com.crcaldwell.tailwater.ui.components.Overline
import com.crcaldwell.tailwater.ui.components.RiverOutline
import com.crcaldwell.tailwater.ui.components.StatusChip
import com.crcaldwell.tailwater.ui.components.StripLabels
import com.crcaldwell.tailwater.ui.components.ValueText

val TITLE = mapOf("greers_ferry" to "Little Red River", "bull_shoals" to "White River", "norfork" to "North Fork River", "beaver" to "Upper White River")

data class HomeRiver(val ref: DamRef, val feed: DamFeed?, val map: RiverMap?)

data class HomeWater(val water: com.crcaldwell.tailwater.data.TroutWater, val map: RiverMap?, val gauges: List<com.crcaldwell.tailwater.data.GaugeFile?>)

data class HomeData(val rivers: List<HomeRiver>, val waters: List<HomeWater> = emptyList())

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    state: Loadable<HomeData>,
    updated: String,
    onRefresh: () -> Unit,
    onOpen: (String) -> Unit,
    onOpenWater: (String) -> Unit = {},
    onAbout: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    Column(modifier.fillMaxSize().nestedScroll(scroll.nestedScrollConnection)) {
        LargeTopAppBar(
            title = {
                Column {
                    Text("Arkansas Tailwaters")
                    if (updated.isNotEmpty()) Text(updated, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            },
            actions = { IconButton(onClick = onAbout) { Icon(Icons.Outlined.Info, "About") } },
            scrollBehavior = scroll,
            colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface, scrolledContainerColor = MaterialTheme.colorScheme.surface),
        )
        PullToRefreshBox(isRefreshing = state.refreshing, onRefresh = onRefresh, modifier = Modifier.fillMaxSize()) {
            when {
                state.value != null -> LazyColumn(
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    if (state.offline) item { OfflineBanner() }
                    items(state.value.rivers, key = { it.ref.id }) { RiverCard(it, onOpen) }
                    if (state.value.waters.isNotEmpty()) item {
                        Column(Modifier.padding(top = 12.dp)) {
                            Text("More trout water", style = MaterialTheme.typography.titleLarge)
                            Text("No generation schedule · live gauges, weather, maps and regulations", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    items(state.value.waters, key = { it.water.id }) { TroutCard(it.water, it.map, it.gauges, onOpenWater) }
                    item { HomeFooter() }
                }
                state.error != null -> ErrorBox(state.error, onRefresh)
                else -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
        }
    }
}

@Composable
fun RiverCard(r: HomeRiver, onOpen: (String) -> Unit) {
    val title = TITLE[r.ref.id] ?: r.ref.river
    Card(
        Modifier.fillMaxWidth().clickable { onOpen(r.ref.id) },
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
    ) {
        Column(Modifier.padding(16.dp)) {
            Row {
                Column(Modifier.weight(1f)) {
                    Text(title, style = MaterialTheme.typography.titleLarge)
                    Text("${r.ref.name} Dam", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                RiverOutline(r.map, Modifier.size(92.dp, 50.dp))
            }
            val f = r.feed
            if (f == null) {
                Spacer(Modifier.height(10.dp))
                Text("Data unavailable right now", color = MaterialTheme.colorScheme.onSurfaceVariant)
                return@Column
            }
            val st = f.genStatus()
            val c = f.current
            Spacer(Modifier.height(10.dp))
            StatusChip(st)
            Row(Modifier.padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                Column { Overline("Release"); ValueText(fmt(c?.releaseCfs), "cfs") }
                Column { Overline("Units"); ValueText(fmt(c?.unitsEquiv, 1), "of ${f.dam.units}") }
                Column { Overline("Lake"); ValueText(fmt(c?.lakeFt, 1), "ft") }
            }
            Row(Modifier.padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Schedule, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(windowSummary(f.nextGeneration()), style = MaterialTheme.typography.bodyMedium)
            }
            GenStrip(f.twoDayCells(), f.dam.units, 30.dp, Modifier.padding(top = 12.dp))
            StripLabels(listOf("Today", "Tomorrow", ""))
            f.flyPicks(st)?.let { (k, v) ->
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(color = MaterialTheme.colorScheme.tertiary, fontWeight = FontWeight.Medium)) { append(k) }
                    append(" · $v")
                }, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 10.dp))
            }
        }
    }
}

@Composable
fun HomeFooter() {
    Column(Modifier.padding(top = 8.dp, bottom = 8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            com.crcaldwell.tailwater.data.GenStatus.entries.reversed().forEach { st ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    val (bg, _) = com.crcaldwell.tailwater.ui.theme.statusColors(st)
                    androidx.compose.foundation.layout.Box(Modifier.size(10.dp).androidx_bg(bg))
                    Text("  " + st.short, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        Text("Schedules: SWPA · Flows & lakes: U.S. Army Corps of Engineers, USGS · Weather: NWS", style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
    }
}

private fun Modifier.androidx_bg(c: androidx.compose.ui.graphics.Color) = this.then(Modifier.background(c, RoundedCornerShape(3.dp)))
