package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.ui.components.SmallStripLabels
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import com.crcaldwell.tailwater.ui.theme.statusColor
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import com.crcaldwell.tailwater.data.levels
import com.crcaldwell.tailwater.data.flyPicks
import com.crcaldwell.tailwater.data.UNKNOWN_NOTE
import com.crcaldwell.tailwater.data.releaseInfo
import com.crcaldwell.tailwater.ui.components.StripNotes
import com.crcaldwell.tailwater.data.nextGeneration
import com.crcaldwell.tailwater.data.windowSummary
import com.crcaldwell.tailwater.ui.components.GenStrip
import com.crcaldwell.tailwater.ui.components.Overline
import com.crcaldwell.tailwater.ui.components.RiverOutline
import com.crcaldwell.tailwater.ui.components.StatusChip
import com.crcaldwell.tailwater.ui.components.StripLabels
import com.crcaldwell.tailwater.ui.components.ValueText

val TITLE = mapOf("greers_ferry" to "Little Red River", "bull_shoals" to "White River", "norfork" to "North Fork River", "beaver" to "Upper White River")

data class HomeRiver(val ref: DamRef, val feed: DamFeed?, val map: RiverMap?, val saved: Boolean = false)

data class HomeWater(val water: com.crcaldwell.tailwater.data.TroutWater, val map: RiverMap?, val gauges: List<com.crcaldwell.tailwater.data.GaugeFile?>, val saved: Boolean = false)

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
    PullToRefreshBox(isRefreshing = state.refreshing, onRefresh = onRefresh, modifier = modifier.fillMaxSize()) {
        LazyColumn(
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 40.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            item { HomeBand(updated, onRefresh, onAbout) }
            item { SafetyLine() }
            val v = state.value
            when {
                v != null -> {
                    // One banner when nothing is live; otherwise a line on each river whose own update failed.
                    val allSaved = v.rivers.none { it.feed != null && !it.saved } && (state.offline || v.rivers.any { it.saved })
                    if (allSaved) item { OfflineBanner() }
                    items(v.rivers, key = { it.ref.id }) { RiverCard(it.copy(saved = it.saved && !allSaved), onOpen) }
                    if (v.waters.isNotEmpty()) item { SectionHeading("More trout water", "No generation schedule · live gauges, weather, maps and regulations") }
                    items(v.waters, key = { it.water.id }) { TroutCard(it.water, it.map, it.gauges, onOpenWater, it.saved) }
                    item { HomeFooter(onAbout) }
                }
                state.error != null -> item { ErrorBox("$UNKNOWN_NOTE\n${state.error}", onRefresh) }
                else -> item { Box(Modifier.fillMaxWidth().padding(60.dp), contentAlignment = Alignment.Center) { Text("Loading…", color = Tw.mut) } }
            }
        }
    }
}

/** Card background: status-tinted glow from the top-left over a dark blue gradient (web: .card). */
fun Modifier.homeCard(tint: Color, edge: Color): Modifier = this
    .shadow(10.dp, RoundedCornerShape(22.dp), ambientColor = Color.Black, spotColor = Color.Black)
    .clip(RoundedCornerShape(22.dp))
    .background(Brush.linearGradient(listOf(Color(0xFF122633), Color(0xFF171A24)), start = Offset(Float.POSITIVE_INFINITY, 0f), end = Offset(0f, Float.POSITIVE_INFINITY)))
    .drawBehind { drawRect(Brush.radialGradient(listOf(tint, Color.Transparent), center = Offset.Zero, radius = 360.dp.toPx() * 0.7f)) }
    .border(1.dp, edge, RoundedCornerShape(22.dp))

@Composable
fun BigStat(label: String, value: String, unit: String, sub: String? = null) {
    Column {
        Overline(label)
        ValueText(value, unit, 26)
        if (sub != null) Text(sub, fontSize = 11.sp, color = Tw.mut)
    }
}

@Composable
fun NextLine(text: String, big: Boolean = false) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Outlined.Schedule, null, tint = Tw.ink, modifier = Modifier.size(if (big) 20.dp else 18.dp))
        Spacer(Modifier.width(6.dp))
        Text("Next: $text", fontSize = if (big) 17.sp else 15.sp, fontWeight = if (big) FontWeight.SemiBold else FontWeight.Medium, color = Tw.ink)
    }
}

@Composable
fun RiverCard(r: HomeRiver, onOpen: (String) -> Unit) {
    val title = TITLE[r.ref.id] ?: r.ref.river
    val f = r.feed
    val st = f?.liveStatus() ?: GenStatus.UNKNOWN
    val sc = statusColor(st)
    // Outline art never shares space with text (same rule as the web and iPhone cards), decided by the card's own width.
    BoxWithConstraints(Modifier.fillMaxWidth().heightIn(min = 300.dp).homeCard(sc.copy(alpha = 0.22f), sc.copy(alpha = 0.35f))
        .clickable { onOpen(r.ref.id) }) {
    val wide = maxWidth >= 480.dp
    val textMax = maxWidth * 0.62f - 36.dp
    val fullW = maxWidth
    if (wide) RiverOutline(r.map, Modifier.align(Alignment.TopEnd).padding(top = 92.dp, end = 20.dp).size(maxWidth * 0.38f, 140.dp))
    Column(
        Modifier.fillMaxWidth().padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Text(title, fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp, lineHeight = 28.sp, color = Tw.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text("${r.ref.name} Dam", fontSize = 15.sp, color = Tw.mut)
            }
            if (!wide) RiverOutline(r.map, Modifier.padding(start = 16.dp).size(80.dp, 56.dp))
        }
        val text = Modifier.widthIn(max = if (wide) textMax else fullW)
        Box(text) { StatusChip(st) }
        if (f == null) { UnsureText("$UNKNOWN_NOTE Release and schedule unavailable.", text); return@Column }
        val c = f.current
        val rel = f.releaseInfo()
        ObservedLine(f, text)
        SavedLine(r.saved, text)
        CautionLine(f, text)
        f.flyPicks(st)?.let { (k, v) ->
            Column(Modifier.widthIn(max = if (wide) textMax else fullW)) { Overline(k); Text(v, fontSize = 16.sp, color = Tw.ink, modifier = Modifier.padding(top = 2.dp)) }
        }
        Spacer(Modifier.weight(1f, fill = false))
        Row(horizontalArrangement = Arrangement.spacedBy(22.dp), verticalAlignment = Alignment.Bottom) {
            BigStat("Release", fmt(rel.cfs), "cfs", rel.sub.ifEmpty { null })
            BigStat("Units", fmt(c?.unitsEquiv, 1), "of ${fmt(f.dam.units)}")
            val lv = f.levels()
            BigStat("Lake", fmt(lv.lake, 1), "ft", lv.lakeNote.ifEmpty { null } ?: lv.vsFull?.let { "${if (it >= 0) "+" else ""}${fmt(it, 1)} vs full" })
        }
        if (rel.cfs == null && rel.anyKnown) Text(rel.parts, fontSize = 12.5.sp, lineHeight = 17.sp, color = Tw.mut)
        NextLine(windowSummary(f.nextGeneration()))
        Column {
            GenStrip(f, 30.dp)
            StripNotes(f)
            SmallStripLabels()
        }
    }
    }
}

@Composable
fun HomeFooter(onAbout: () -> Unit = {}) {
    Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        @OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
        androidx.compose.foundation.layout.FlowRow(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            listOf(GenStatus.OFF, GenStatus.LOW, GenStatus.SOON, GenStatus.ON, GenStatus.UNKNOWN).forEach { st ->
                val c = statusColor(st)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).background(c, CircleShape))
                    Text(" " + st.short, fontSize = 12.sp, color = c)
                }
            }
        }
        Text(buildAnnotatedString {
            append("Schedules: SWPA · Flows & lakes: U.S. Army Corps of Engineers, USGS · Weather: NWS · ")
            withStyle(SpanStyle(color = Tw.lakeEdge)) { append("About, privacy & sources") }
        }, fontSize = 12.sp, color = Tw.mut, modifier = Modifier.clickable(onClick = onAbout))
    }
}
