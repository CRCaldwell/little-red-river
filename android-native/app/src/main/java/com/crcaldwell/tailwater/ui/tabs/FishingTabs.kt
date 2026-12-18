package com.crcaldwell.tailwater.ui.tabs

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Gavel
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.b
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.dayLabel
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.ints
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.obj
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.data.strings
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.components.SectionCard
import kotlinx.serialization.json.JsonObject
import java.time.LocalDate

/** Opens an https link in the browser (only https, as on the other apps). */
@Composable
fun LinkButton(text: String, url: String?) {
    if (url == null || !url.startsWith("https://")) return
    val ctx = LocalContext.current
    TextButton(onClick = { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }, contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 0.dp)) {
        Text(text, style = MaterialTheme.typography.labelLarge)
    }
}

@Composable
fun PhoneButton(phone: String?) {
    if (phone == null) return
    val ctx = LocalContext.current
    TextButton(onClick = { ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + phone.filter { it.isDigit() || it == '+' }))) },
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 0.dp)) { Text(phone, style = MaterialTheme.typography.labelLarge) }
}

private fun dl(s: String?) = s?.let { runCatching { dayLabel(LocalDate.parse(it.take(10))) }.getOrNull() } ?: ""

@Composable
private fun Body(t: String?) { if (t != null) Text(t, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 4.dp)) }

@Composable
private fun Muted(t: String?) { if (t != null) Text(t, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 2.dp)) }

@Composable
private fun FlyItem(x: JsonObject) {
    Column(Modifier.padding(vertical = 5.dp)) {
        Text(buildAnnotatedString {
            withStyle(SpanStyle(fontWeight = FontWeight.Medium)) { append(x.s("name") ?: "") }
            x.s("size")?.let { withStyle(SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant)) { append("  #$it") } }
            x.s("color")?.let { withStyle(SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant)) { append("  $it") } }
        }, style = MaterialTheme.typography.bodyMedium)
        Muted(x.s("note"))
        x.o("in_reports")?.let { Muted("In ${it.s("source")}'s report, ${dl(it.s("date"))}") }
    }
}

// ---------- River Report: flies, reports, hatches, then shops and guides ----------
@Composable
fun ReportTab(f: DamFeed?, id: String) {
    val repo = LocalRepo.current
    val hatches by produceState<JsonObject?>(null, id) { value = repo?.jsonFile("hatches/$id.json") }
    val guides by produceState<JsonObject?>(null, id) { value = repo?.jsonFile("guides/$id.json") }
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        val r = f?.flyReportRaw
        r?.o("hot_fly")?.let { h ->
            Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer), shape = RoundedCornerShape(16.dp)) {
                Column(Modifier.padding(16.dp).fillMaxWidth()) {
                    Text((h.s("label") ?: "Hot fly").uppercase(), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.tertiary)
                    Text(listOfNotNull(h.s("name"), h.s("size")?.let { "#$it" }).joinToString("  "), style = MaterialTheme.typography.titleLarge)
                    Body(h.s("color")); Body(h.s("why"))
                    if (h.strings("also").isNotEmpty()) Muted("Also: " + h.strings("also").joinToString(", "))
                    LinkButton("${h.s("reporter") ?: h.s("source") ?: "Report"}, ${dl(h.s("date"))}", h.s("url"))
                    h.a("see_it").objs().forEach { LinkButton("See it at ${it.s("shop")}", it.s("url")) }
                }
            }
        }
        if (r != null) SectionCard(listOfNotNull(r.s("season"), "flies").joinToString(" "), r.s("updated")?.let { "Updated $it" }) {
            Body(r.s("summary"))
            listOf("low_water" to "Low water", "generation" to "During generation", "spin" to "Spin").forEach { (k, label) ->
                val list = r.a(k).objs()
                if (list.isNotEmpty()) {
                    Text(label, style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 12.dp))
                    list.forEach { FlyItem(it) }
                }
            }
            val also = r.a("also_reported").objs()
            if (also.isNotEmpty()) {
                Text("Also reported", style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 12.dp))
                also.forEach { x ->
                    Text(listOfNotNull(x.s("name"), x.s("size")?.let { "#$it" }).joinToString("  "), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    LinkButton("${x.s("source")}, ${dl(x.s("date"))}", x.s("url"))
                }
            }
            r.s("regulations_note")?.let { Note(it) }
        }
        val items = f?.riverReport.a("items").objs()
        if (items.isNotEmpty()) SectionCard("Latest river reports", "Summaries and links; read the full report on the source's site.") {
            items.forEachIndexed { i, it ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
                val entries = it.a("entries").objs()
                val latest = (listOfNotNull(it.s("date")) + entries.mapNotNull { e -> e.s("date") }).maxOrNull()
                LinkButton(it.s("reporter") ?: it.s("source") ?: "Report", it.s("url"))
                Muted(listOfNotNull(if (it.s("reporter") != null) it.s("source") else null, latest?.let { l -> dl(l) }).joinToString(" · "))
                Body(it.s("summary"))
                val flies = it.a("flies").objs()
                if (flies.isNotEmpty()) Muted("Flies: " + flies.joinToString(", ") { x -> (x.s("name") ?: "") + (x.s("size")?.let { s -> " #$s" } ?: "") })
                entries.forEach { e ->
                    val w = e.strings("working").ifEmpty { e.strings("flies_and_lures") }
                    Muted(listOfNotNull(e.s("reporter"), e.s("date")?.let { d -> dl(d) }).joinToString(", ") + if (w.isNotEmpty()) ": " + w.joinToString(", ") else "")
                }
            }
        }
        hatches?.let { HatchCalendar(it) }
        guides?.let { GuideList(it) }
        if (r == null && items.isEmpty() && hatches == null && guides == null) {
            if (repo != null) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally)) else Muted("No fishing information yet for this river.")
        }
    }
}

private val MONTHS = listOf("J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D")

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun HatchCalendar(h: JsonObject) {
    val list = h.a("hatches").objs()
    if (list.isEmpty()) return
    val m = Clock.today().monthValue
    val pri = MaterialTheme.colorScheme.primary
    SectionCard("Hatch calendar", "Lighter = active, bright = peak. A planning guide, not a forecast.") {
        list.forEachIndexed { i, x ->
            if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
            val months = x.ints("months"); val peak = x.ints("peak")
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.Medium)) { append(x.s("name") ?: "") }
                    x.s("size")?.let { withStyle(SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant)) { append("  #$it") } }
                }, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                if (m in months) Text("NOW", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onPrimary,
                    modifier = Modifier.background(pri, RoundedCornerShape(4.dp)).padding(horizontal = 6.dp, vertical = 2.dp))
            }
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                MONTHS.forEachIndexed { mi, l ->
                    val on = (mi + 1) in months; val pk = (mi + 1) in peak
                    Box(Modifier.weight(1f).height(22.dp).background(when { pk -> pri; on -> pri.copy(alpha = 0.35f); else -> MaterialTheme.colorScheme.surfaceContainerHigh }, RoundedCornerShape(4.dp)),
                        contentAlignment = Alignment.Center) {
                        Text(l, style = MaterialTheme.typography.labelSmall, fontWeight = if (mi + 1 == m) FontWeight.Bold else FontWeight.Normal,
                            color = if (pk) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface)
                    }
                }
            }
            val fl = x.o("flies")
            Muted(listOfNotNull(fl.s("subsurface")?.let { "Sub: $it." }, fl.s("surface")?.let { "Dry: $it." }, x.s("time_of_day")?.let { "$it." }).joinToString(" ").ifBlank { null })
            x.s("note")?.let { Note(it) }
        }
        h.s("water_temp_note")?.let { Note(it) }
        h.o("sources")?.values?.mapNotNull { it.obj() }?.forEach { LinkButton(it.s("title") ?: "Source", it.s("url")) }
    }
}

private val KIND = mapOf("shop" to "Fly shops", "guide" to "Guides", "lodge" to "Lodging", "outfitter" to "Outfitters")

@Composable
private fun GuideList(g: JsonObject) {
    val entries = g.a("entries").objs()
    if (entries.isEmpty()) return
    entries.groupBy { it.s("kind") ?: "other" }.forEach { (k, list) ->
        SectionCard(KIND[k] ?: k.replaceFirstChar { it.uppercase() }) {
            list.forEachIndexed { i, e ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 6.dp), color = MaterialTheme.colorScheme.outlineVariant)
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.Medium)) { append(e.s("name") ?: "") }
                    e.s("town")?.let { withStyle(SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant)) { append("  $it") } }
                }, style = MaterialTheme.typography.bodyMedium)
                Muted(e.s("note"))
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    LinkButton("Website", e.s("website")); LinkButton("Book", e.s("booking")); LinkButton("Facebook", e.s("facebook")); LinkButton("Instagram", e.s("instagram"))
                }
                PhoneButton(e.s("phone"))
            }
        }
    }
    g.s("disclaimer")?.let { Note(it) }
    Note("Listings checked ${g.s("updated") ?: ""}. No paid placements.")
}

// ---------- Regulations (AGFC text, verbatim from the feed) ----------
@Composable
fun RegulationsTab(reg: JsonObject?) {
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (reg == null) { Muted("Regulations are unavailable right now. Check agfc.com before you fish."); return@Column }
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer), shape = RoundedCornerShape(12.dp)) {
            Row(Modifier.padding(12.dp)) {
                Icon(Icons.Outlined.Gavel, null, Modifier.size(20.dp))
                Text("  " + (reg.s("disclaimer") ?: "Always check current AGFC regulations."), style = MaterialTheme.typography.bodyMedium)
            }
        }
        Body(reg.s("summary"))
        reg.a("sections").objs().forEach { s ->
            SectionCard((s.s("name") ?: "") + if (s.b("youth")) "  · youth" else "", s.s("area")) {
                s.strings("rules").forEach { r -> Row(Modifier.padding(vertical = 3.dp)) { Text("•  "); Text(r, style = MaterialTheme.typography.bodyMedium) } }
                s.s("notes")?.let { Note(it) }
            }
        }
        Note("Verified against: ${reg.s("verified_against") ?: ""} · updated ${reg.s("updated") ?: ""}")
        LinkButton("Official AGFC Fishing Guidebook", reg.s("source_url"))
        reg.a("other_sources").objs().forEach { LinkButton(it.s("title") ?: "Source", it.s("url")) }
    }
}

// ---------- Research ----------
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ResearchTab(r: JsonObject?) {
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (r == null) { Muted("No research summaries for this river."); return@Column }
        val surveys = r.a("surveys").objs()
        if (surveys.isNotEmpty()) SectionCard("Surveys") {
            surveys.forEachIndexed { i, s ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
                LinkButton(s.s("title") ?: "Survey", s.s("url"))
                Muted("${s.s("org") ?: ""} · ${s.s("date") ?: ""}")
                Muted(listOfNotNull(s.s("location"), s.s("method")).joinToString(" · ").ifBlank { null })
                Body(s.s("summary"))
                val counts = s.a("counts").objs()
                if (counts.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    counts.forEach { c -> AssistChip(onClick = {}, label = { Text("${c.s("species")}: ${fmt(c.d("value"))} ${c.s("unit") ?: ""}") }) }
                }
            }
        }
        val studies = r.a("studies").objs()
        if (studies.isNotEmpty()) SectionCard("Studies") {
            studies.forEachIndexed { i, s ->
                if (i > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
                LinkButton(s.s("title") ?: "Study", s.s("url"))
                Muted("${s.s("org") ?: ""} · ${s.s("date") ?: ""}")
                Body(s.s("summary"))
                s.strings("findings").forEach { x -> Row(Modifier.padding(vertical = 2.dp)) { Text("•  "); Text(x, style = MaterialTheme.typography.bodyMedium) } }
            }
        }
        r.s("disclaimer")?.let { Note(it) }
    }
}
