package com.crcaldwell.tailwater.ui.tabs

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.BugReport
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Phishing
import androidx.compose.material.icons.outlined.Phone
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Straighten
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedCheck
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.b
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.ints
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.obj
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.data.strings
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.TITLE
import com.crcaldwell.tailwater.ui.components.NoteText
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.panel
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import kotlinx.serialization.json.JsonObject
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Switches to another river's tab (the web app's river picker). Provided by the app's navigation. */
val LocalOpenRiver = compositionLocalOf<(String, String) -> Unit> { { _, _ -> } }

private fun open(ctx: android.content.Context, url: String) = runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }

/** Blue text link; https only, as on the other apps. */
@Composable
fun LinkButton(text: String, url: String?, bold: Boolean = false, size: Int = 15) {
    if (url == null || !url.startsWith("https://")) return
    val ctx = LocalContext.current
    Text(text, color = Tw.lakeEdge, fontSize = size.sp, fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
        modifier = Modifier.padding(vertical = 3.dp).clickable { open(ctx, url) })
}

@Composable
fun PhoneButton(phone: String?) {
    if (phone == null) return
    val ctx = LocalContext.current
    Text(phone, color = Tw.lakeEdge, fontSize = 15.sp, modifier = Modifier.clickable {
        ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + phone.filter { it.isDigit() || it == '+' })))
    })
}

/** Small blue capsule button (web: .chip). */
@Composable
fun Chip(label: String, icon: ImageVector, url: String?) {
    if (url == null || !(url.startsWith("https://") || url.startsWith("tel:"))) return
    val ctx = LocalContext.current
    Row(Modifier.clip(CircleShape).background(Tw.water.copy(alpha = 0.16f)).clickable {
        if (url.startsWith("tel:")) ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse(url))) else open(ctx, url)
    }.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = Tw.lakeEdge, modifier = Modifier.size(13.dp))
        Spacer(Modifier.width(5.dp))
        Text(label, color = Tw.lakeEdge, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** "See it" chip; with several shops it opens a small menu. */
@Composable
private fun SeeIt(links: List<JsonObject>) {
    if (links.isEmpty()) return
    if (links.size == 1) { Chip("See it", Icons.AutoMirrored.Filled.OpenInNew, links[0].s("url")); return }
    var open by remember { mutableStateOf(false) }
    val ctx = LocalContext.current
    Box {
        Row(Modifier.clip(CircleShape).background(Tw.water.copy(alpha = 0.16f)).clickable { open = true }.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.AutoMirrored.Filled.OpenInNew, null, tint = Tw.lakeEdge, modifier = Modifier.size(13.dp))
            Text(" See it", color = Tw.lakeEdge, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        }
        DropdownMenu(open, { open = false }) {
            links.forEach { l -> DropdownMenuItem(text = { Text("See it at ${l.s("shop")}") }, onClick = { open = false; l.s("url")?.let { if (it.startsWith("https://")) open(ctx, it) } }) }
        }
    }
}

private fun shortDate(iso: String?): String = iso?.let { s ->
    runCatching { LocalDate.parse(s).format(DateTimeFormatter.ofPattern("MMM d", Locale.US)) }.getOrNull() ?: s
} ?: ""
private fun flyLabel(x: JsonObject): String {
    val n = x.s("name") ?: ""; val sz = x.s("size") ?: return n
    return if (sz.endsWith("oz")) "$n $sz" else "$n #$sz"
}

/** Big serif tab title with the river picker on the right (web: .tabhead). */
@Composable
fun TabHead(title: String, id: String?, tab: String) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp, modifier = Modifier.weight(1f))
        if (id != null && id in TITLE) {
            val go = LocalOpenRiver.current
            var open by remember { mutableStateOf(false) }
            Box {
                Row(Modifier.clip(RoundedCornerShape(10.dp)).background(Color.White.copy(alpha = 0.06f)).border(1.dp, Tw.line, RoundedCornerShape(10.dp))
                    .clickable { open = true }.padding(horizontal = 10.dp, vertical = 6.dp).widthIn(max = 200.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(TITLE[id] ?: id, color = Tw.water, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Icon(Icons.Filled.ArrowDropDown, null, tint = Tw.water)
                }
                DropdownMenu(open, { open = false }) {
                    TITLE.forEach { (k, v) -> DropdownMenuItem(text = { Text(v) }, onClick = { open = false; if (k != id) go(k, tab) }) }
                }
            }
        }
    }
}

@Composable
private fun Small(t: String?, color: Color = Tw.mut) { if (!t.isNullOrBlank()) Text(t, fontSize = 12.sp, color = color) }

// ---------- River Report, in the Apple apps' order ----------

private const val DRAFT = "Seasonal list reviewed by hand; flies marked \"In reports\" were named by a guide or shop in the last 30 days"

@Composable
fun ReportTab(f: DamFeed?, id: String) {
    val repo = LocalRepo.current
    val hatchesRead by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<JsonObject>?>(null, id) { value = repo?.jsonFile("hatches/$id.json") }
    val guides by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<JsonObject>?>(null, id) { value = repo?.jsonFile("guides/$id.json") }
    val hatches = hatchesRead?.value
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (hatchesRead?.offline == true || guides?.offline == true) com.crcaldwell.tailwater.ui.OfflineBanner()
        if (f == null) {
            hatches?.let { HatchCalendar(it, id) } ?: Text("No hatch calendar yet for this river.", color = Tw.mut)
            return@Column
        }
        val fr = f.flyReportRaw
        TabHead("River Report", id, "report")
        val items = f.riverReport.a("items").objs()
        if (items.isNotEmpty()) ReportSection(items)
        fr?.o("hot_fly")?.let { HotFlyCard(it) }
        NoteText(DRAFT)
        if (fr != null) {
            fr.s("season")?.let { season ->
                Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
                    Text(season, fontWeight = FontWeight.Bold, fontSize = 17.sp)
                    fr.s("summary")?.let { Text(it, fontSize = 16.sp, modifier = Modifier.padding(top = 8.dp)) }
                }
            }
            FlyCard("Low water (no generation)", Tw.calm, fr.a("low_water").objs())
            FlyCard("During generation", Tw.gen, fr.a("generation").objs())
            FlyCard("Spin / lures", Tw.water, fr.a("spin").objs())
            val also = fr.a("also_reported").objs()
            if (also.isNotEmpty()) FlyCard("Also in recent reports", Tw.water, also.map { r ->
                JsonObject(buildMap {
                    r["name"]?.let { put("name", it) }; r["size"]?.let { put("size", it) }; r["see_it"]?.let { put("see_it", it) }
                    put("note", kotlinx.serialization.json.JsonPrimitive(listOfNotNull(r.s("source"), r.s("date")?.let { shortDate(it) }).joinToString(" · ")))
                })
            })
            fr.s("regulations_note")?.let { NoteText(it) }
            val src = fr.a("sources").objs()
            if (src.isNotEmpty()) Column {
                Text("Sources", fontWeight = FontWeight.Bold, fontSize = 17.sp)
                src.forEach { s -> if (s.s("url") != null) LinkButton(s.s("name") + (s.s("date")?.let { " ($it)" } ?: ""), s.s("url"), size = 14) else Text(s.s("name") ?: "", fontSize = 14.sp) }
                fr.s("updated")?.let { NoteText("List updated $it") }
            }
        } else Text("No fly list in the feed yet.", color = Tw.mut)
        hatches?.let { HatchCalendar(it, id) }
        GuideList(guides?.value, TITLE[id] ?: "this river")
    }
}

@Composable
private fun ReportSection(items: List<JsonObject>) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column {
            Text("River report", fontWeight = FontWeight.Bold, fontSize = 17.sp)
            Text("Summaries link to the original reports", fontSize = 13.sp, color = Tw.mut)
        }
        items.forEach { r ->
            Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(r.s("source") ?: "Report", color = Tw.water, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                r.s("reporter")?.let { Small(it + (r.s("author")?.let { a -> " ($a)" } ?: "") + (r.s("date")?.let { d -> " · $d" } ?: "")) }
                r.s("title")?.let { Text(it, fontWeight = FontWeight.Bold, fontSize = 14.sp, color = Tw.ink) }
                val cond = r.a("conditions").objs()
                if (cond.isNotEmpty()) Column {
                    cond.forEach { c ->
                        Text(androidx.compose.ui.text.buildAnnotatedString {
                            withStyle(androidx.compose.ui.text.SpanStyle(color = Tw.mut, fontSize = 12.sp)) { append("${c.s("label") ?: ""}: ") }
                            append(c.s("value") ?: "")
                        }, fontSize = 14.sp, color = Tw.ink)
                    }
                }
                val flies = r.a("flies").objs()
                if (flies.isNotEmpty()) Text(flies.joinToString(", ") { flyLabel(it) }, fontSize = 14.sp)
                r.a("entries").objs().forEach { e ->
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        if (e.s("reporter") != r.s("reporter")) Small(listOfNotNull(e.s("reporter"), e.s("date")).joinToString(" · "))
                        val fl = e.strings("flies_and_lures")
                        if (fl.isNotEmpty()) Text(fl.joinToString(", "), fontSize = 14.sp)
                        if (e.b("generation_mentioned")) Small("Mentions generation", Tw.gen)
                    }
                }
                r.a("posts").objs().forEach { p -> if (p.s("url") != null) LinkButton(p.s("title") ?: "", p.s("url"), size = 14) else Text(p.s("title") ?: "", fontSize = 14.sp) }
                r.s("regulation_note")?.let { Small(it, Tw.gen) }
                LinkButton("Read full report", r.s("url"), bold = true, size = 14)
            }
        }
    }
}

@Composable
private fun HotFlyCard(h: JsonObject) {
    val top = h.s("label") == "Top pick"
    Column(Modifier.fillMaxWidth().panel(edge = Tw.gen.copy(alpha = 0.45f))
        .background(androidx.compose.ui.graphics.Brush.linearGradient(listOf(Tw.gen.copy(alpha = 0.10f), Color.Transparent))).padding(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(if (top) Icons.Filled.Star else Icons.Filled.Bolt, null, tint = Tw.gen, modifier = Modifier.size(15.dp))
            Text(" " + (h.s("label") ?: "Hot fly").uppercase(), color = Tw.gen, fontSize = 12.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            SeeIt(h.a("see_it").objs())
        }
        Text(h.s("name") ?: h.s("title") ?: "", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 22.sp, modifier = Modifier.padding(top = 6.dp, bottom = 2.dp))
        h.s("color")?.takeIf { it != "variety" }?.let { Text(it.replaceFirstChar { c -> c.uppercase() }, fontSize = 16.sp) }
        h.s("why")?.let { Text(it, fontSize = 16.sp, modifier = Modifier.padding(top = 4.dp)) }
        val also = h.strings("also")
        if (also.isNotEmpty()) NoteText("Also: ${also.joinToString(", ")}")
        Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Small(listOfNotNull(h.s("source"), h.s("date")?.let { shortDate(it) }).joinToString(" · "))
            Spacer(Modifier.weight(1f))
            LinkButton("Read the report", h.s("url"), bold = true, size = 14)
        }
    }
}

@Composable
private fun FlyCard(title: String, color: Color, items: List<JsonObject>) {
    if (items.isEmpty()) return
    Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        Text(title, color = color, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.padding(bottom = 4.dp))
        items.forEach { x ->
            Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(flyLabel(x), fontWeight = FontWeight.Bold, fontSize = 16.sp)
                    x.s("note")?.let { Small(it) }
                    x.o("in_reports")?.let { ir ->
                        val bits = listOfNotNull(ir.s("source"), ir.s("date")?.let { shortDate(it) })
                        Text("In reports" + if (bits.isNotEmpty()) ": " + bits.joinToString(", ") else "", color = Tw.calm, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
                SeeIt(x.a("see_it").objs())
            }
        }
    }
}

private val MONTHS = listOf("J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D")

@Composable
private fun HatchCalendar(file: JsonObject, id: String) {
    val list = file.a("hatches").objs()
    if (list.isEmpty()) return
    val repo = LocalRepo.current
    val month = Clock.today().monthValue
    val now = list.filter { month in it.ints("months") }
    val water by produceState<Triple<Long, Double, Boolean>?>(null, id) {
        value = repo?.waterTemp(id)?.value?.sites?.firstOrNull()?.let { s -> repo.gauge(s.usgs) }
            ?.let { g -> g.value.latest("00010")?.let { (at, c) -> c2f(c)?.let { Triple(at, it, g.offline) } } }
    }
    val ctx = LocalContext.current
    SectionCard("Hatch calendar", if (file.s("status")?.startsWith("DRAFT") == true) "Draft · planning guide, not a forecast" else null, icon = Icons.Outlined.BugReport) {
        Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Column(Modifier.weight(1f)) {
                Text("HATCHING NOW", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut)
                Text(if (now.isNotEmpty()) now.joinToString(" · ") { it.s("name") ?: "" } else "Nothing listed for this month", fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 2.dp))
            }
        }
        com.crcaldwell.tailwater.ui.LocalTick.current
        val w = water?.takeIf { !FeedCheck.gaugeLate(java.time.Instant.ofEpochSecond(it.first)) } // only while it still stands for the water now
        if (w != null) Column(Modifier.padding(bottom = 10.dp)) {
            Text("WATER NOW", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut)
            Text("${Math.round(w.second)}°F water", fontWeight = FontWeight.Bold)
            com.crcaldwell.tailwater.ui.SavedLine(w.third)
        } else file.s("water_temp_note")?.let { Text(it, fontSize = 13.sp, color = Tw.mut, modifier = Modifier.padding(bottom = 10.dp)) }
        // Month header
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
            Spacer(Modifier.weight(5.3f))
            MONTHS.forEachIndexed { i, l ->
                Text(l, fontSize = 10.sp, textAlign = TextAlign.Center, color = if (i + 1 == month) Color.White else Tw.mut, fontWeight = if (i + 1 == month) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
            }
        }
        list.forEach { h ->
            var open by remember { mutableStateOf(false) }
            val months = h.ints("months"); val peak = h.ints("peak")
            Row(Modifier.fillMaxWidth().clickable { open = !open }.padding(vertical = 2.dp), horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(5.3f), verticalAlignment = Alignment.CenterVertically) {
                    Icon(if (open) Icons.Filled.ExpandMore else Icons.Filled.ChevronRight, null, tint = Tw.mut, modifier = Modifier.size(12.dp))
                    Text(h.s("name") ?: "", fontSize = 12.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    h.s("confidence")?.takeIf { it in listOf("single report", "single source", "general") }?.let {
                        Text(it, fontSize = 8.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut, maxLines = 1,
                            modifier = Modifier.padding(start = 4.dp).background(Color.White.copy(alpha = 0.08f), CircleShape).padding(horizontal = 4.dp, vertical = 1.dp))
                    }
                }
                MONTHS.indices.forEach { i ->
                    val m = i + 1
                    val bg = when { m in peak -> Tw.water; m in months -> Tw.water.copy(alpha = 0.4f); else -> Color.White.copy(alpha = 0.04f) }
                    Box(Modifier.weight(1f).height(16.dp).clip(RoundedCornerShape(3.dp)).background(bg)
                        .then(if (m == month) Modifier.border(1.dp, Color.White.copy(alpha = 0.8f), RoundedCornerShape(3.dp)) else Modifier))
                }
            }
            if (open) Column(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 8.dp).clip(RoundedCornerShape(10.dp)).background(Color.White.copy(alpha = 0.04f)).padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    h.s("size")?.let { Icon(Icons.Outlined.Straighten, null, tint = Tw.ink, modifier = Modifier.size(12.dp)); Text(" Size $it   ", fontSize = 13.sp) }
                    h.s("time_of_day")?.let { Icon(Icons.Outlined.Schedule, null, tint = Tw.ink, modifier = Modifier.size(12.dp)); Text(" $it", fontSize = 13.sp) }
                }
                val fl = h.o("flies")
                listOf("subsurface" to "Nymph / subsurface", "emerger" to "Emerger", "surface" to "Dry / surface").forEach { (k, l) ->
                    fl.s(k)?.let { Text(buildAnnotatedString { withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append("$l: ") }; append(it) }, fontSize = 13.sp) }
                }
                h.s("note")?.let { NoteText(it) }
                val srcs = h.strings("sources").mapNotNull { file.o("sources").o(it) }
                if (srcs.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    srcs.forEach { s -> Text(s.s("title") ?: "", fontSize = 13.sp, color = if (s.s("url") != null) Tw.lakeEdge else Tw.mut, modifier = Modifier.clickable { s.s("url")?.let { if (it.startsWith("https://")) open(ctx, it) } }) }
                }
            }
        }
        NoteText("Shaded: active · darker: peak · outlined: this month. Tap an insect for sizes and flies.")
    }
}

private val KIND_LABEL = mapOf("guide" to "Guide service", "shop" to "Fly shop", "lodge" to "Lodge")
private fun kindIcon(k: String?) = when (k) { "shop" -> Icons.Outlined.Description; "lodge" -> Icons.Outlined.Place; else -> Icons.Outlined.Phishing }

@Composable
private fun GuideList(g: JsonObject?, riverName: String) {
    val list = g.a("entries").objs()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("Guides & lodges", fontWeight = FontWeight.Bold, fontSize = 17.sp)
        if (list.isEmpty()) { NoteText("No listings for $riverName yet."); return@Column }
        list.forEach { e ->
            val digits = (e.s("phone") ?: "").filter { it.isDigit() }
            Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
                Row(verticalAlignment = Alignment.Top) {
                    Icon(kindIcon(e.s("kind")), null, tint = Tw.water, modifier = Modifier.size(24.dp))
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(e.s("name") ?: "", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                        Small(listOfNotNull(KIND_LABEL[e.s("kind")] ?: e.s("kind"), e.s("town")).joinToString(" · "))
                        e.s("note")?.let { Small(it) }
                    }
                    // Verified = the business agreed to be listed (same label as the web and iPhone apps).
                    val yes = e["verified"]?.toString() == "true"
                    Text(if (yes) "Verified" else "Unverified", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = if (yes) Tw.water else Tw.mut,
                        modifier = Modifier.background(if (yes) Tw.water.copy(alpha = 0.16f) else Tw.mut.copy(alpha = 0.18f), CircleShape).padding(horizontal = 6.dp, vertical = 2.dp))
                }
                Row(Modifier.padding(top = 8.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Chip("Book", Icons.Outlined.CalendarMonth, e.s("booking"))
                    if (digits.length >= 10) Chip("Call", Icons.Outlined.Phone, "tel:$digits")
                    Chip("Website", Icons.Outlined.Link, e.s("website"))
                    Chip("Facebook", Icons.Outlined.Person, e.s("facebook"))
                    Chip("Instagram", Icons.Outlined.Person, e.s("instagram"))
                }
            }
        }
        g.s("disclaimer")?.let { NoteText(it) }
    }
}

// ---------- Regulations, as on the Apple apps: verified banner, summary, one card per section ----------

@Composable
fun RegulationsTab(reg: JsonObject?, id: String? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        TabHead("Regulations", id, "regulations")
        // Rules with a part missing are not shown at all: what is left could read as all there is.
        if (!com.crcaldwell.tailwater.data.FeedWhole.rules(reg)) {
            NoteText("These regulations could not be read completely, so they are not shown. Use AGFC's official regulations.")
            LinkButton("AGFC regulations", "https://www.agfc.com/regulations/", bold = true)
            return@Column
        }
        val day = reg.s("updated")?.let { runCatching { LocalDate.parse(it).format(DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.US)) }.getOrNull() }
        val va = reg.s("verified_against")
        val vt = when { day != null && va != null -> "Verified $day against the $va"; day != null -> "Last verified $day"; va != null -> "Verified against the $va"; else -> null }
        if (vt != null) Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Tw.water.copy(alpha = 0.10f)).padding(10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.CheckCircle, null, tint = Tw.water, modifier = Modifier.size(16.dp))
                Text(" $vt", color = Tw.water, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
            }
            Text(if (reg.b("quoted")) "Rules are quoted word for word from AGFC. A card named “Our advice” is ours, not a rule. AGFC's official regulations take precedence over this app." else "AGFC's official regulations take precedence over this app.", fontSize = 13.sp)
            LinkButton("Read the official AGFC regulations", reg.s("source_url"), size = 13)
        }
        reg.s("summary")?.let { Text(it, fontSize = 16.sp) }
        reg.a("sections").objs().forEach { sec ->
            Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(sec.s("name") ?: "Section", color = Tw.water, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f, fill = false))
                    if (sec.b("youth")) Text("YOUTH", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Tw.gen,
                        modifier = Modifier.padding(start = 8.dp).background(Tw.gen.copy(alpha = 0.25f), CircleShape).padding(horizontal = 6.dp, vertical = 2.dp))
                }
                sec.s("age")?.let {
                    Row(Modifier.clip(RoundedCornerShape(8.dp)).background(Color(0x24FFD64D)).padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Outlined.Person, null, tint = Color(0xFFFFD64D), modifier = Modifier.size(15.dp))
                        Text(" $it", color = Color(0xFFFFD64D), fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                    }
                }
                sec.s("area")?.let { Small(it) }
                sec.strings("rules").forEach { r -> Row(Modifier.padding(start = 4.dp)) { Text("•  ", fontSize = 14.sp); Text(r, fontSize = 14.sp) } }
                sec.s("notes")?.let { Small(it) }
            }
        }
        reg.s("disclaimer")?.let { Text(it, fontSize = 13.sp, color = Tw.gen) }
        reg.a("other_sources").objs().forEach { LinkButton(it.s("title") ?: "Source", it.s("url"), size = 14) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            LinkButton("AGFC regulations", reg.s("source_url"), bold = true)
            Spacer(Modifier.weight(1f))
            reg.s("next_review")?.let { Text("Next review $it", fontSize = 14.sp, color = Tw.mut) }
        }
        NoteText("Always confirm current rules with AGFC before fishing.")
    }
}

// ---------- Research ----------

@Composable
fun ResearchTab(r: JsonObject?, id: String? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        TabHead("Research", id, "research")
        NoteText("Fish surveys and studies on ${id?.let { TITLE[it] } ?: "this river"}, summarized with links to the originals.")
        if (r == null) { Text("Research summaries for this river are coming soon.", color = Tw.mut); return@Column }
        r.s("disclaimer")?.let { Text(it, fontSize = 13.sp, color = Tw.gen) }
        val surveys = r.a("surveys").objs()
        if (surveys.isNotEmpty()) Text("Fish counts and surveys", fontWeight = FontWeight.Bold, fontSize = 17.sp)
        surveys.forEach { s ->
            Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(s.s("title") ?: "Survey", color = Tw.water, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Small(listOfNotNull(s.s("org"), s.s("date"), s.s("location")).joinToString(" · "))
                s.s("method")?.let { Small(it) }
                s.s("summary")?.let { Text(it, fontSize = 14.sp) }
                s.a("counts").objs().forEach { c ->
                    val v = c.d("value")?.let { v -> (if (v % 1.0 == 0.0) fmt(v) else fmt(v, 1)) + (c.s("unit")?.let { " $it" } ?: "") } ?: ""
                    Row(verticalAlignment = Alignment.Top) {
                        Text(c.s("species") ?: "", fontSize = 14.sp, modifier = Modifier.width(110.dp))
                        Text(v, fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.width(90.dp))
                        Text(c.s("note") ?: "", fontSize = 12.sp, color = Tw.mut, modifier = Modifier.weight(1f))
                    }
                }
                LinkButton("Read the survey", s.s("url"), bold = true, size = 14)
            }
        }
        val studies = r.a("studies").objs()
        if (studies.isNotEmpty()) Text("Studies", fontWeight = FontWeight.Bold, fontSize = 17.sp)
        studies.forEach { s ->
            Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(s.s("title") ?: "Study", color = Tw.water, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Small(listOfNotNull(s.s("org"), s.s("date")).joinToString(" · "))
                s.s("summary")?.let { Text(it, fontSize = 14.sp) }
                s.strings("findings").forEach { x -> Row(Modifier.padding(start = 4.dp)) { Text("•  ", fontSize = 14.sp); Text(x, fontSize = 14.sp) } }
                LinkButton("Read the study", s.s("url"), bold = true, size = 14)
            }
        }
        r.s("updated")?.let { NoteText("Updated $it" + (r.s("next_review")?.let { n -> " · next check $n" } ?: "")) }
    }
}

