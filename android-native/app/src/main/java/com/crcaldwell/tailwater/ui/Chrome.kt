package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBackIos
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.ui.components.RiverOutline
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import kotlin.math.sin

/** Faint contour lines behind the home title, as on the Apple apps. */
@Composable
fun Contours(modifier: Modifier = Modifier) {
    Canvas(modifier) {
        val sx = size.width / 600f
        val sy = size.height / 160f
        for (i in 0 until 14) {
            val y0 = i * 16f - 32f
            val p = Path()
            var x = 0f
            while (x <= 600f) {
                val y = y0 + 10f * sin(x / 90f + i * 0.7f) + 6f * sin(x / 37f + i)
                if (x == 0f) p.moveTo(x * sx, y * sy) else p.lineTo(x * sx, y * sy)
                x += 8f
            }
            drawPath(p, Tw.lakeEdge.copy(alpha = 0.22f), style = Stroke(0.8.dp.toPx()))
        }
    }
}

/** Home title band: serif name with a white-to-blue fill over contours, refresh and info, "Updated …". */
@Composable
fun HomeBand(updated: String, onRefresh: () -> Unit, onAbout: () -> Unit, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(top = 16.dp).clip(RoundedCornerShape(22.dp))
        .background(Brush.linearGradient(listOf(Color(0xFF0F2938), Color(0xFF121A26))))) {
        Contours(Modifier.matchParentSize())
        Column(Modifier.padding(horizontal = 20.dp, vertical = 18.dp)) {
            Text("Arkansas Tailwaters", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 30.sp, lineHeight = 34.sp, maxLines = 1,
                style = TextStyle(brush = Brush.horizontalGradient(listOf(Color.White, Tw.lakeEdge))))
            Text("Generation, flows & trout fishing · Little Red · White · Norfork · Beaver", fontSize = 15.sp, color = Tw.mut, modifier = Modifier.padding(top = 4.dp))
            Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(updated, fontSize = 12.sp, color = Tw.mut, modifier = Modifier.weight(1f))
                IconButton(onClick = onRefresh, modifier = Modifier.size(40.dp)) { Icon(Icons.Outlined.Refresh, "Refresh", tint = Tw.lakeEdge, modifier = Modifier.size(28.dp)) }
                IconButton(onClick = onAbout, modifier = Modifier.size(40.dp)) { Icon(Icons.Outlined.Info, "About Arkansas Tailwaters", tint = Tw.lakeEdge, modifier = Modifier.size(28.dp)) }
            }
        }
    }
}

/** Round back button (web/iPhone: chevron in a circle). */
@Composable
fun BackCircle(onBack: () -> Unit) {
    Box(Modifier.size(40.dp).clip(CircleShape).background(Tw.card).border(1.dp, Tw.line, CircleShape).clickable(onClick = onBack),
        contentAlignment = Alignment.Center) {
        Icon(Icons.AutoMirrored.Filled.ArrowBackIos, "All rivers", tint = Tw.lakeEdge, modifier = Modifier.size(20.dp).padding(start = 5.dp))
    }
}

/** River screen title band: back, serif name, dam, live status pill, the river's outline (tap for Maps), refresh. */
@Composable
fun RiverHero(title: String, sub: String?, map: RiverMap?, onBack: () -> Unit, onRefresh: (() -> Unit)?, onMap: () -> Unit, pill: @Composable (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 14.dp, bottom = 10.dp), verticalAlignment = Alignment.Top) {
        BackCircle(onBack)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp, lineHeight = 30.sp, color = Tw.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (!sub.isNullOrEmpty()) Text(sub, fontSize = 15.sp, color = Tw.mut, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (pill != null) Box(Modifier.padding(top = 8.dp)) { pill() }
        }
        if (map != null) RiverOutline(map, Modifier.padding(top = 4.dp).size(76.dp, 56.dp).clickable(onClick = onMap))
        if (onRefresh != null) IconButton(onClick = onRefresh) { Icon(Icons.Outlined.Refresh, "Refresh", tint = Tw.lakeEdge, modifier = Modifier.size(26.dp)) }
        else Spacer(Modifier.width(8.dp))
    }
}

/** Capsule tab bar, scrolls sideways; selected tab filled blue with black text (web: .tabs). */
@Composable
fun PillTabs(tabs: List<Pair<String, String>>, selected: Int, onTab: (String) -> Unit) {
    val state = rememberLazyListState()
    LaunchedEffect(selected) { state.animateScrollToItem((selected - 1).coerceAtLeast(0)) }
    LazyRow(state = state, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth().background(Tw.bg)) {
        itemsIndexed(tabs) { i, (key, label) ->
            val on = i == selected
            val shape = CircleShape
            Box(
                Modifier.clip(shape)
                    .then(if (on) Modifier.background(Tw.selected) else Modifier.background(Color.White.copy(alpha = 0.06f)).border(1.dp, Tw.line, shape))
                    .clickable { onTab(key) }
                    .padding(horizontal = 14.dp, vertical = 7.dp),
            ) {
                Text(label, fontSize = 15.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium, color = if (on) Color.Black else Color.White.copy(alpha = 0.85f))
            }
        }
    }
}

/** Big section heading on home ("More trout water"). */
@Composable
fun SectionHeading(title: String, sub: String?) {
    Column(Modifier.padding(top = 26.dp, bottom = 10.dp)) {
        Text(title, fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 20.sp, color = Tw.ink)
        if (sub != null) Text(sub, fontSize = 12.sp, color = Tw.mut)
    }
}

