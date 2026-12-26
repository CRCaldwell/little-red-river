package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import com.crcaldwell.tailwater.ui.components.StatusChip
import com.crcaldwell.tailwater.ui.components.panel
import com.crcaldwell.tailwater.ui.theme.Tw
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
import com.crcaldwell.tailwater.data.UNKNOWN_NOTE
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.levels
import com.crcaldwell.tailwater.data.releaseInfo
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

val SUB = mapOf("greers_ferry" to "Greers Ferry Dam", "bull_shoals" to "Bull Shoals Dam", "norfork" to "Norfork Dam", "beaver" to "Beaver Dam")

data class RiverData(val feed: DamFeed, val map: RiverMap?)

/** The page that scrolls under a river's tabs, so that the map can leave part of it free to scroll by. */
val LocalPage = compositionLocalOf<ScrollState?> { null }

@Composable
fun ScrollingPage(content: @Composable ColumnScope.() -> Unit) {
    val page = rememberScrollState()
    CompositionLocalProvider(LocalPage provides page) { Column(Modifier.fillMaxSize().verticalScroll(page).padding(horizontal = 16.dp), content = content) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RiverScreen(
    id: String,
    tab: String,
    state: Loadable<RiverData>,
    onTab: (String) -> Unit,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    tabContent: @Composable (String, RiverData) -> Unit = { t, d -> DefaultTab(t, d, onTab) },
) {
    val sel = DAM_TABS.indexOfFirst { it.first == tab }.coerceAtLeast(0)
    Column(Modifier.fillMaxSize()) {
        RiverHero(TITLE[id] ?: id, SUB[id], state.value?.map, onBack, onRefresh, onMap = { onTab("map") }) {
            state.value?.feed?.let { Column { StatusChip(it.liveStatus()); ObservedLine(it, Modifier.padding(top = 6.dp)) } }
        }
        PillTabs(DAM_TABS, sel, onTab)
        PullToRefreshBox(isRefreshing = state.refreshing, onRefresh = onRefresh, modifier = Modifier.fillMaxSize()) {
            when {
                state.value != null -> ScrollingPage {
                    if (state.offline) { Spacer(Modifier.height(12.dp)); OfflineBanner() }
                    Spacer(Modifier.height(12.dp))
                    SafetyLine()
                    Spacer(Modifier.height(14.dp))
                    if (DAM_TABS[sel].first != "now") UnsureBanner(state.value.feed)
                    tabContent(DAM_TABS[sel].first, state.value)
                    Spacer(Modifier.height(24.dp))
                }
                // Scrolls, so that pulling down to refresh works here too.
                state.error != null -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 12.dp)) { SafetyLine(); ErrorBox("$UNKNOWN_NOTE\n${state.error}", onRefresh) }
                else -> Column(Modifier.fillMaxSize().padding(horizontal = 16.dp, vertical = 12.dp)) { SafetyLine(); Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
            }
        }
    }
}

@Composable
fun DefaultTab(tab: String, d: RiverData, onTab: (String) -> Unit = {}) {
    when (tab) {
        "now" -> NowTab(d.feed, onTab)
        "weather" -> com.crcaldwell.tailwater.ui.tabs.WeatherTab(d.feed)
        "schedule" -> com.crcaldwell.tailwater.ui.tabs.ScheduleTab(d.feed)
        "generation" -> com.crcaldwell.tailwater.ui.tabs.GenerationTab(d.feed)
        "lake" -> com.crcaldwell.tailwater.ui.tabs.LakeTab(d.feed)
        "data" -> com.crcaldwell.tailwater.ui.tabs.DataTab(d.feed)
        "report" -> com.crcaldwell.tailwater.ui.tabs.ReportTab(d.feed, d.feed.dam.id)
        "regulations" -> com.crcaldwell.tailwater.ui.tabs.RegulationsTab(d.feed.regulations as? kotlinx.serialization.json.JsonObject, d.feed.dam.id)
        "research" -> com.crcaldwell.tailwater.ui.tabs.ResearchTab(d.feed.research as? kotlinx.serialization.json.JsonObject, d.feed.dam.id)
        "map" -> com.crcaldwell.tailwater.ui.tabs.MapTab(d.feed.dam.id, (d.feed.regulations as? kotlinx.serialization.json.JsonObject)?.takeIf { com.crcaldwell.tailwater.data.FeedWhole.rules(it) }, d.feed)
        else -> PlaceholderTab(DAM_TABS.first { it.first == tab }.second)
    }
}

@Composable
fun StatTile(icon: ImageVector, label: String, value: String, unit: String, note: String, modifier: Modifier = Modifier) {
    Column(modifier.panel().padding(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = Tw.lakeEdge, modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(6.dp))
            Text(label.uppercase(), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut, letterSpacing = 0.3.sp)
        }
        Text(buildAnnotatedString {
            append(value)
            withStyle(SpanStyle(fontSize = 14.sp, fontWeight = FontWeight.Medium, color = Tw.mut)) { append(" $unit") }
        }, fontSize = 26.sp, fontWeight = FontWeight.Bold, color = Tw.ink, maxLines = 1, modifier = Modifier.padding(top = 2.dp))
        if (note.isNotEmpty()) Text(note, fontSize = 13.sp, lineHeight = 17.sp, color = Tw.mut)
    }
}

/** Release, Units, Lake, Tailwater: same four tiles, labels and notes as the Apple apps. */
@Composable
fun StatGrid(f: DamFeed) {
    LocalTick.current
    val c = f.current
    val rel = f.releaseInfo()
    val lv = f.levels()
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatTile(Icons.Filled.Waves, "Release", fmt(rel.cfs), "cfs", rel.parts, Modifier.weight(1f).fillMaxHeight())
            StatTile(Icons.Filled.Bolt, "Units", fmt(c?.unitsEquiv, 1), "of ${fmt(f.dam.units)}", c?.genMwh?.let { "${fmt(it)} MWh in the hour observed" } ?: "", Modifier.weight(1f).fillMaxHeight())
        }
        Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatTile(Icons.Filled.Straighten, "Lake", fmt(lv.lake, 2), "ft", if (lv.lake == null) "No recent reading" else listOfNotNull(lv.vsFull?.let { "${if (it >= 0) "+" else ""}${fmt(it, 1)} ft vs. full pool" }, lv.lakeSeen).joinToString(" · "), Modifier.weight(1f).fillMaxHeight())
            StatTile(Icons.Filled.Speed, "Tailwater", fmt(lv.tailwater, 2), "ft", if (lv.tailwater != null) "Stage below the dam · ${lv.tailwaterSeen}" else "No recent reading", Modifier.weight(1f).fillMaxHeight())
        }
    }
}
