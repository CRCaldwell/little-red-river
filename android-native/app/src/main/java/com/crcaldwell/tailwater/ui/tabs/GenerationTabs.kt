package com.crcaldwell.tailwater.ui.tabs

import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBackIos
import androidx.compose.material.icons.automirrored.filled.ArrowForwardIos
import androidx.compose.material.icons.automirrored.outlined.List
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Cloud
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material.icons.outlined.Phishing
import androidx.compose.material.icons.outlined.TableChart
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.CENTRAL
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.ForecastDay
import com.crcaldwell.tailwater.data.RainDay
import com.crcaldwell.tailwater.data.UsaceDay
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.ago
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.hourLabel
import com.crcaldwell.tailwater.data.hours
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.pct
import com.crcaldwell.tailwater.data.rain
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.data.timeLabel
import com.crcaldwell.tailwater.data.usace
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.components.LegendRow
import com.crcaldwell.tailwater.ui.components.NoteText
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.panel
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import com.crcaldwell.tailwater.ui.theme.riskColor
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt

@Composable
fun Note(text: String) = NoteText(text)

private fun fd(d: LocalDate, p: String) = d.format(DateTimeFormatter.ofPattern(p, Locale.US))
private fun longDate(d: LocalDate) = fd(d, "EEEE, MMMM d")

/** Grey grid lines, axis labels; shared by the schedule and lake charts. */
private fun DrawScope.label(tm: TextMeasurer, s: String, x: Float, y: Float, align: TextAlign = TextAlign.Center) {
    val r = tm.measure(s, TextStyle(fontSize = 11.sp, color = Tw.mut))
    val dx = when (align) { TextAlign.End -> -r.size.width.toFloat(); TextAlign.Start -> 0f; else -> -r.size.width / 2f }
    drawText(r, topLeft = Offset(x + dx, y - r.size.height / 2f))
}

// ---------- Schedule: week strip, day chart, hour by hour (the Apple apps' ScheduleView) ----------

private val WEEK_RANGE = -2..1

@Composable
fun ScheduleTab(f: DamFeed) {
    val today = Clock.today()
    val days = remember(f) { f.schedule.associateBy { it.date } }
    fun mwOf(d: LocalDate) = days[d.toString()]?.scheduledMw?.takeIf { it.size == 24 }
    var off by remember { mutableIntStateOf(0) }
    var sel by remember { mutableStateOf(today) }
    fun week(o: Int): List<LocalDate> { val sun = today.minusDays((today.dayOfWeek.value % 7).toLong()).plusWeeks(o.toLong()); return (0..6).map { sun.plusDays(it.toLong()) } }
    fun go(o: Int) {
        if (o !in WEEK_RANGE || o == off) return
        off = o
        val w = week(o)
        sel = if (today in w) today else if (o > 0) w[0] else w[6]
    }
    val w = week(off)
    val nextPosted = week(off + 1).any { it > today && mwOf(it) != null }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            WeekArrow(Icons.AutoMirrored.Filled.ArrowBackIos, off > WEEK_RANGE.first, false) { go(off - 1) }
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(when (off) { 0 -> "This week"; 1 -> "Next week"; -1 -> "Last week"; else -> "${-off} weeks ago" }, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Text("${fd(w[0], "MMM d")} – ${fd(w[6], "MMM d")}", fontSize = 12.sp, color = Tw.mut)
            }
            WeekArrow(Icons.AutoMirrored.Filled.ArrowForwardIos, off < WEEK_RANGE.last, nextPosted) { go(off + 1) }
        }
        var dx by remember { mutableStateOf(0f) }
        Row(Modifier.fillMaxWidth().pointerInput(off) {
            detectHorizontalDragGestures(onDragStart = { dx = 0f }, onDragEnd = { if (abs(dx) > 120) go(off + if (dx < 0) 1 else -1) }) { _, d -> dx += d }
        }, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            w.forEach { d ->
                val m = mwOf(d)
                val tot = m?.sum()
                val on = d == sel
                val shape = RoundedCornerShape(14.dp)
                Column(Modifier.weight(1f).heightIn(min = 62.dp).clip(shape)
                    .then(if (on) Modifier.background(Tw.selected) else Modifier.background(Color.White.copy(alpha = 0.05f)).border(1.dp, Color.White.copy(alpha = 0.07f), shape))
                    .clickable { sel = d }.padding(vertical = 6.dp, horizontal = 2.dp),
                    horizontalAlignment = Alignment.CenterHorizontally) {
                    val dim = tot == null && d > today && !on
                    val c = if (on) Color.Black else if (dim) Tw.ink.copy(alpha = 0.6f) else Tw.ink
                    val sub = if (on) Color.Black.copy(alpha = 0.7f) else Tw.mut
                    Text(if (d == today) "TODAY" else fd(d, "EEE").uppercase(), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = sub, maxLines = 1)
                    Text("${d.dayOfMonth}", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = c)
                    Text(when { tot == null -> "–"; tot > 0 -> fmt(tot); else -> "off" }, fontSize = 10.sp, maxLines = 1,
                        color = if (on) sub else if ((tot ?: 0.0) > 0) Tw.gen else Tw.mut)
                }
            }
        }
        val m = mwOf(sel)
        val day = days[sel.toString()]
        if (m != null) {
            DayChart(f, sel, m, day?.actualMwh, day?.versions)
            HourByHour(f, sel, m, day?.actualMwh)
            Reliability(f)
            val ctx = LocalContext.current
            Row(Modifier.panel(10.dp, Tw.line).clickable {
                ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, shareText(f, sel, m)), "Share"))
            }.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.IosShare, null, tint = Tw.ink, modifier = Modifier.size(18.dp))
                Text("  Share this day's schedule", fontSize = 16.sp)
            }
        } else {
            SectionCard(longDate(sel), icon = Icons.Outlined.CalendarMonth) { NoSchedule(sel, f) }
            Reliability(f)
        }
    }
}

@Composable
private fun WeekArrow(icon: androidx.compose.ui.graphics.vector.ImageVector, enabled: Boolean, dot: Boolean, onClick: () -> Unit) {
    Box(Modifier.size(40.dp, 34.dp).clickable(enabled = enabled, onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, if (dot) "Next week, schedule posted" else null, tint = Tw.water.copy(alpha = if (enabled) 1f else 0.3f), modifier = Modifier.size(18.dp))
        if (dot) Box(Modifier.align(Alignment.TopEnd).padding(top = 4.dp, end = 6.dp).size(7.dp).background(Tw.gen, CircleShape))
    }
}

@Composable
private fun NoSchedule(sel: LocalDate, f: DamFeed) {
    val t = Clock.today()
    when {
        sel > t -> {
            Text("No schedule posted yet", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            Text("SWPA usually posts each day's schedule the day before, and posts the weekend and Monday on Friday. The app checks SWPA every time it refreshes.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp))
            f.forecast.firstOrNull { it.date == sel.toString() }?.let { Text("Our forecast: ${pct(it.pGenerate)} chance of generation. See the Generation tab for the hour-by-hour odds.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp)) }
        }
        sel == t -> {
            Text("SWPA hasn't posted today's schedule yet.", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            Text("Check back later, or see the Generation tab for our forecast.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp))
        }
        else -> Text("No SWPA schedule saved for this day. SWPA overwrites each day's page a week later, and this app only has the days it saved.", color = Tw.mut)
    }
}

/** Scheduled MW (wide, orange) with the Corps' metered value (narrow, blue) over it. */
@Composable
private fun DayChart(f: DamFeed, sel: LocalDate, m: List<Double>, act: List<Double?>?, versions: Int?) {
    val acts = act.orEmpty()
    val max = maxOf(1.0, m.max(), acts.filterNotNull().maxOrNull() ?: 0.0)
    val nice = ceil(max / 20) * 20
    val isToday = sel == Clock.today()
    val tm = rememberTextMeasurer()
    val metered = acts.filterNotNull()
    SectionCard(longDate(sel), if (sel > Clock.today()) "SWPA schedule, MW per hour" else "Scheduled vs. metered, MW per hour", icon = Icons.Outlined.CalendarMonth) {
        Canvas(Modifier.fillMaxWidth().height(220.dp)) {
            val L = 30.dp.toPx(); val B = 20.dp.toPx(); val cw = (size.width - L) / 24
            fun y(v: Double) = ((size.height - B) - (v / nice) * (size.height - B - 8.dp.toPx())).toFloat()
            for (g in 0..4) { val v = nice / 4 * g; drawLine(Color.White.copy(alpha = 0.08f), Offset(L, y(v)), Offset(size.width, y(v)), 1f); label(tm, fmt(v), L - 4.dp.toPx(), y(v), TextAlign.End) }
            for (h in 0 until 24 step 3) label(tm, hourLabel(h), L + cw * (h + 0.5f), size.height - 7.dp.toPx())
            m.forEachIndexed { h, v -> if (v > 0) drawRect(Tw.gen, Offset(L + cw * (h + 0.08f), y(v)), Size(cw * 0.84f, y(0.0) - y(v))) }
            acts.forEachIndexed { h, v -> if (v != null && v > 0) drawRect(Tw.lakeEdge, Offset(L + cw * (h + 0.34f), y(v)), Size(cw * 0.32f, y(0.0) - y(v))) }
            if (isToday) { val x = L + cw * (Clock.hour() + 0.5f); drawLine(Color.White.copy(alpha = 0.6f), Offset(x, 4.dp.toPx()), Offset(x, size.height - B), 1.5.dp.toPx()) }
        }
        LegendRow(listOf(Tw.gen to "SWPA schedule", Tw.lakeEdge to "Actual (Corps)"))
        Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Total", fontWeight = FontWeight.Bold, fontSize = 16.sp)
            Spacer(Modifier.weight(1f))
            Text("${fmt(m.sum())} MWh scheduled" + if (metered.isNotEmpty()) " · ${fmt(metered.sum())} actual" else "", fontSize = 14.sp, color = Tw.mut)
        }
        if ((versions ?: 0) > 1) NoteText("SWPA revised this schedule ${versions!! - 1} time(s); showing the latest.")
    }
}

@Composable
private fun HourByHour(f: DamFeed, sel: LocalDate, m: List<Double>, act: List<Double?>?) {
    val isToday = sel == Clock.today()
    val nowH = Clock.hour()
    val um = f.dam.unitMw.takeIf { it > 0 } ?: 1.0
    SectionCard("Hour by hour", icon = Icons.AutoMirrored.Outlined.List) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 3.dp)) {
            listOf("Time", "Sched MW", "Units", "Actual").forEachIndexed { i, h ->
                Text(h, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut, textAlign = if (i == 0) TextAlign.Start else TextAlign.End, modifier = Modifier.weight(1f))
            }
        }
        m.forEachIndexed { h, v ->
            val a = act?.getOrNull(h)
            val bg = when { isToday && h == nowH -> Tw.water.copy(alpha = 0.18f); h % 2 == 0 -> Color.White.copy(alpha = 0.025f); else -> Color.Transparent }
            Row(Modifier.fillMaxWidth().background(bg).padding(horizontal = 6.dp, vertical = 3.dp)) {
                Text(hourLabel(h), fontSize = 15.sp, modifier = Modifier.weight(1f))
                Text(fmt(v), fontSize = 15.sp, color = if (v > 0) Tw.gen else Tw.ink, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
                Text(String.format(Locale.US, "%.1f", v / um), fontSize = 15.sp, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
                Text(a?.let { fmt(it) } ?: "·", fontSize = 15.sp, color = if ((a ?: 0.0) >= 10) Tw.gen else Tw.mut, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun Reliability(f: DamFeed) {
    val t = Clock.today().toString()
    val past = f.schedule.filter { it.date < t && it.actualMwh.orEmpty().any { v -> v != null } }
    val sched = past.sumOf { it.scheduledMwh ?: 0.0 }
    val act = past.sumOf { d -> d.actualMwh.orEmpty().sumOf { it ?: 0.0 } }
    val match = past.count { d -> ((d.scheduledMwh ?: 0.0) > 0) == (d.actualMwh.orEmpty().sumOf { it ?: 0.0 } >= 20) }
    SectionCard("Schedule vs. actual", "last ${past.size} days", icon = Icons.Filled.CheckCircle) {
        if (past.isNotEmpty()) {
            Text("Scheduled ${fmt(sched)} MWh, actually generated ${fmt(act)} MWh. The schedule called generation correctly on $match of ${past.size} days.", fontSize = 16.sp)
            NoteText("Generation often starts an hour or two later and runs lighter than SWPA's plan.")
        } else Text("Builds up as the app archives schedules.", color = Tw.mut)
    }
}

private fun shareText(f: DamFeed, sel: LocalDate, m: List<Double>): String {
    val runs = mutableListOf<String>()
    var s: Int? = null
    m.forEachIndexed { h, v ->
        val on = v >= f.dam.unitMw / 2
        if (on && s == null) s = h
        if ((!on || h == 23) && s != null) {
            val e = if (on) 24 else h
            val u = maxOf(1, (m.subList(s!!, e).max() / f.dam.unitMw).roundToInt())
            runs += "${hourLabel(s!!)}–${hourLabel(e % 24)} ($u units)"; s = null
        }
    }
    return "${f.dam.name} Dam (${f.dam.river}), ${longDate(sel)}: ${if (runs.isNotEmpty()) "generation " + runs.joinToString(", ") else "no generation scheduled"}. SWPA schedule, via Arkansas Tailwaters."
}

// ---------- Generation outlook (the Apple apps' ForecastView) ----------

@Composable
fun GenerationTab(f: DamFeed) {
    val meta = f.forecastMeta
    val bt = meta.o("backtest")
    val rain = f.rain().associateBy { it.date }
    val corps = f.usace()
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column {
            Text("Generation outlook · next 7 days", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp)
            NoteText("Odds of generation from 20 years of Corps records: lake level, recent generation, recent rain, season and weekday. SWPA's own schedule (Schedule tab) beats this for today once it's posted.")
        }
        if (f.forecast.isEmpty()) Text("Forecast unavailable right now.", color = Tw.mut)
        f.forecast.forEach { DayCard(it, rain[it.date], f.dam.units) }
        if (corps.isNotEmpty()) CorpsCard(corps)
        if (bt != null) AccuracyCard(bt, meta.s("trained_through") ?: bt.s("trained_through") ?: "")
    }
}

/** Longest daylight run (5am-8pm) where every hour is under 15%. */
private fun calmWindow(p: List<Double>): String? {
    if (p.size != 24) return null
    var best: Pair<Int, Int>? = null; var start: Int? = null
    for (h in 5..20) {
        if (p[h] < 0.15) { if (start == null) start = h; if (best == null || h - start > best.second - best.first) best = start to h } else start = null
    }
    return best?.takeIf { it.second - it.first >= 2 }?.let { "Likely calm ${hourLabel(it.first)}–${hourLabel((it.second + 1) % 24)}" }
}

@Composable
private fun DayCard(d: ForecastDay, rain: RainDay?, maxUnits: Int) {
    val date = LocalDate.parse(d.date)
    val title = if (date == Clock.today()) "Today" else fd(date, "EEEE, MMM d")
    Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(title, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
            Text(pct(d.pGenerate), fontSize = 24.sp, fontWeight = FontWeight.Bold, color = riskColor(d.pGenerate))
            Text(" chance", fontSize = 13.sp, color = Tw.mut)
        }
        val lu = d.likelyUnits
        if (lu != null && lu.size == 24) {
            Row(Modifier.fillMaxWidth().height(42.dp), horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.Bottom) {
                lu.forEach { u ->
                    val fr = if (maxUnits > 0) minOf(1f, u.toFloat() / maxUnits) else 0f
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        if (u > 0) Text("$u", fontSize = 8.sp, fontWeight = FontWeight.Bold, color = Tw.gen, lineHeight = 9.sp)
                        Box(Modifier.fillMaxWidth().height(if (u > 0) (8 + 22 * fr).dp else 4.dp)
                            .background(if (u > 0) Tw.gen.copy(alpha = 0.45f + 0.55f * fr) else Tw.mut.copy(alpha = 0.18f)))
                    }
                }
            }
        } else {
            Row(Modifier.fillMaxWidth().height(22.dp).clip(RoundedCornerShape(4.dp)), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                d.hourlyP.orEmpty().forEach { p -> Box(Modifier.weight(1f).height(22.dp).background(riskColor(p))) }
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { listOf("12a", "6a", "12p", "6p", "12a").forEach { Text(it, fontSize = 9.sp, color = Tw.mut) } }
        Row(Modifier.fillMaxWidth()) {
            calmWindow(d.hourlyP.orEmpty())?.let { Icon(Icons.Outlined.Phishing, null, tint = Tw.mut, modifier = Modifier.size(13.dp)); Text(" $it", fontSize = 12.sp, color = Tw.mut) }
            Spacer(Modifier.weight(1f))
            rain?.let { r -> Icon(Icons.Outlined.Cloud, null, tint = Tw.mut, modifier = Modifier.size(13.dp)); Text(" ${String.format(Locale.US, "%.2f", r.rainIn ?: 0.0)} in (${r.pop ?: 0}%)", fontSize = 12.sp, color = Tw.mut) }
        }
        if (lu != null) {
            val w = d.genWindow
            if (w == null || (d.unitHours ?: 0.0) <= 0) Text("Likely no generation", fontWeight = FontWeight.SemiBold)
            else {
                val u = "${w.maxUnits} unit${if (w.maxUnits == 1) "" else "s"}"
                val hrs = d.genHours?.let { fmt(it) } ?: "${w.endHour - w.startHour}"
                Text("Likely ${if (w.maxUnits > 1) "up to " else ""}$u, ${hourLabel(w.startHour)}–${hourLabel(w.endHour % 24)} ($hrs h${if (w.contiguous == false) ", on and off" else ""})", fontWeight = FontWeight.SemiBold)
                val lv = d.unitHoursByLevel.filter { it.hours >= 0.5 }
                if (lv.size > 1) NoteText(lv.sortedByDescending { it.units }.joinToString(" · ") { "${it.units} unit${if (it.units == 1) "" else "s"}: ${it.hours.roundToInt()} h" })
            }
            Text("Based on the recent pattern. It is often off by a few unit-hours.", fontSize = 11.sp, color = Tw.mut)
        } else if (d.pGenerate >= 0.3) NoteText("If they run: about ${fmt(d.expectedMwh)} MWh expected")
    }
}

@Composable
private fun PlainCard(title: String, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        Text(title, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.padding(bottom = 4.dp))
        content()
    }
}

@Composable
private fun CorpsCard(days: List<UsaceDay>) {
    PlainCard("Corps planned release") {
        NoteText("The U.S. Army Corps of Engineers' own daily release forecast, not ours.")
        days.forEachIndexed { i, d ->
            if (i > 0) HorizontalDivider(color = Tw.line)
            val date = LocalDate.parse(d.date)
            Row(Modifier.fillMaxWidth().padding(vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (date == Clock.today()) "Today" else fd(date, "EEE, MMM d"), fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
                Text(buildAnnotatedString {
                    append(d.releaseCfs?.let { "${fmt(it)} cfs" } ?: "–")
                    d.approxUnitHours?.let { withStyle(SpanStyle(color = Tw.mut)) { append(" ≈ ${it.roundToInt()} unit-h") } }
                }, fontSize = 14.sp, color = Tw.mut)
            }
        }
    }
}

@Composable
private fun AccuracyCard(bt: kotlinx.serialization.json.JsonObject, trained: String) {
    val t = bt.o("units").o("by_lead").o("1")
    val fmae = t.o("forecast").d("unit_hours_mae")
    val base = t.o("last7").d("unit_hours_mae") ?: t.o("yesterday").d("unit_hours_mae")
    PlainCard("How good is this?") {
        Text("Tested on ${fmt(bt.d("days_scored"))} days the model never saw (${bt.s("test_period") ?: ""}):", fontSize = 14.sp)
        val items = buildList {
            add("Called \"generation or not\" right on ${pct(bt.d("day_accuracy"))} of days, vs. ${pct(bt.d("day_accuracy_always_yes"))} for always guessing yes.")
            add("Ranks risky hours well (score ${String.format(Locale.US, "%.2f", bt.d("hour_auc") ?: 0.0)} where 1.0 is perfect and 0.5 is a coin flip).")
            add("Daily amount is rough: off by about ${fmt(bt.d("mwh_mae"))} MWh on average.")
            if (fmae != null) add("Units for tomorrow: off by about ${String.format(Locale.US, "%.1f", fmae)} unit-hours a day" + (base?.let { " (vs. ${String.format(Locale.US, "%.1f", it)} for \"same as recent days\")" } ?: "") + ".")
            t.o("forecast").d("hour_units_within1")?.let { add("Hour by hour, within one unit ${pct(it)} of the time.") }
        }
        items.forEach { Text("•  $it", fontSize = 14.sp, modifier = Modifier.padding(top = 4.dp)) }
        Text("When it said…", fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 10.dp))
        bt.a("calibration").objs().forEach { c ->
            Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                Text(c.s("bin") ?: "", fontWeight = FontWeight.Bold, fontSize = 13.sp, modifier = Modifier.width(84.dp))
                Text("it happened ${pct(c.d("observed"))}", fontSize = 13.sp, color = Tw.mut, modifier = Modifier.weight(1f))
                Text("${fmt(c.d("n"))} days", fontSize = 13.sp, color = Tw.mut)
            }
        }
        NoteText("Model trained through $trained. Rain forecasts are shown but not used by the model.")
    }
}

@Composable
fun ListRow(a: String, b: String, c: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(a, fontWeight = FontWeight.Bold, modifier = Modifier.width(92.dp))
        Text(b, color = Tw.mut, modifier = Modifier.weight(1f))
        Text(c, fontSize = 14.sp, color = Tw.mut, textAlign = TextAlign.End)
    }
}

// ---------- Lake: 30 days / 1 year / 5 years / All, as on the Apple apps ----------

private val RANGES = listOf(Triple("month", "30 days", 30), Triple("year", "1 year", 365), Triple("five", "5 years", 1826), Triple("all", "All", null))
private data class Pt(val t: Long, val lake: Double?, val gen: Double?)

@Composable
fun LakeTab(f: DamFeed) {
    var range by remember { mutableStateOf("month") }
    val repo = LocalRepo.current
    val history by produceState<kotlinx.serialization.json.JsonObject?>(null, range) {
        if (range != "month") value = repo?.jsonFile("${f.dam.id}_history.json", 6 * 3600_000L)
    }
    val pts: List<Pt> = if (range == "month") f.hours().map { Pt(it.start.toInstant().toEpochMilli(), it.lake, it.gen) }
    else {
        val days = RANGES.first { it.first == range }.third
        val cut = days?.let { System.currentTimeMillis().coerceAtMost(Clock.now().toEpochMilli()) - it * 86_400_000L } ?: Long.MIN_VALUE
        history.a("rows").mapNotNull { r ->
            val a = r as? kotlinx.serialization.json.JsonArray ?: return@mapNotNull null
            val t = runCatching { LocalDate.parse((a[0] as kotlinx.serialization.json.JsonPrimitive).content).atTime(12, 0).atZone(java.time.ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull() ?: return@mapNotNull null
            Pt(t, (a.getOrNull(1) as? kotlinx.serialization.json.JsonPrimitive)?.content?.toDoubleOrNull(), (a.getOrNull(2) as? kotlinx.serialization.json.JsonPrimitive)?.content?.toDoubleOrNull())
        }.filter { it.t >= cut }
    }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(9.dp)).background(Color.White.copy(alpha = 0.07f)).padding(2.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            RANGES.forEach { (k, l, _) ->
                val on = k == range
                Box(Modifier.weight(1f).clip(RoundedCornerShape(7.dp)).background(if (on) Color(0xFF5B5F6B) else Color.Transparent).clickable { range = k }.padding(vertical = 6.dp), contentAlignment = Alignment.Center) {
                    Text(l, fontSize = 14.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium)
                }
            }
        }
        if (range != "month" && history == null) Text("Loading history…", color = Tw.mut)
        SectionCard("${f.dam.name} Lake level", icon = Icons.Filled.Straighten) { LakeLine(pts.filter { it.lake != null }, f.dam.topConservationFt) }
        SectionCard("Generation (${if (range == "month") "hourly" else "daily"} MWh)", icon = Icons.Filled.Bolt) { GenBars(pts) }
        NoteText("Full pool is the top of the conservation pool. Above it, the Corps is storing flood water and generation tends to run long. Well below it, generation is mostly short peaking runs.")
    }
}

private fun xTickLabel(t: Long, span: Long): String {
    val d = java.time.Instant.ofEpochMilli(t).atZone(java.time.ZoneOffset.UTC)
    return when { span > 400 * 86_400_000L -> "${d.year}"; span > 40 * 86_400_000L -> d.format(DateTimeFormatter.ofPattern("MMM ''yy", Locale.US)); else -> d.format(DateTimeFormatter.ofPattern("MMM d", Locale.US)) }
}

@Composable
private fun LakeLine(pts: List<Pt>, top: Double?) {
    if (pts.size < 2) { Text("No lake readings.", color = Tw.mut); return }
    val tm = rememberTextMeasurer()
    Canvas(Modifier.fillMaxWidth().height(220.dp)) {
        val L = 40.dp.toPx(); val B = 18.dp.toPx(); val cw = size.width - L
        var lo = pts.minOf { it.lake!! }; var hi = pts.maxOf { it.lake!! }
        if (top != null) { lo = minOf(lo, top); hi = maxOf(hi, top) }
        val pad = maxOf(0.5, (hi - lo) * 0.08); lo -= pad; hi += pad
        val t0 = pts.first().t; val t1 = pts.last().t
        fun x(t: Long) = L + ((t - t0).toFloat() / (t1 - t0).coerceAtLeast(1)) * cw
        fun y(v: Double) = (6.dp.toPx() + (1 - (v - lo) / (hi - lo)) * (size.height - B - 6.dp.toPx())).toFloat()
        for (i in 0..4) { val v = lo + (hi - lo) * i / 4; drawLine(Color.White.copy(alpha = 0.08f), Offset(L, y(v)), Offset(size.width, y(v)), 1f); label(tm, fmt(v, if (hi - lo < 6) 1 else 0), L - 4.dp.toPx(), y(v), TextAlign.End) }
        if (top != null) {
            drawLine(Color.White.copy(alpha = 0.5f), Offset(L, y(top)), Offset(size.width, y(top)), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 10f)))
            label(tm, "Full pool ${fmt(top, 2)} ft", L + 4.dp.toPx(), y(top) - 9.dp.toPx(), TextAlign.Start)
        }
        val step = maxOf(1, pts.size / 900)
        val path = Path()
        pts.filterIndexed { i, _ -> i % step == 0 || i == pts.size - 1 }.forEachIndexed { i, p -> if (i == 0) path.moveTo(x(p.t), y(p.lake!!)) else path.lineTo(x(p.t), y(p.lake!!)) }
        drawPath(path, Tw.water, style = Stroke(2.dp.toPx(), join = StrokeJoin.Round))
        for (i in 0..4) { val t = t0 + (t1 - t0) * i / 4; label(tm, xTickLabel(t, t1 - t0), L + cw * i / 4, size.height - 6.dp.toPx(), if (i == 0) TextAlign.Start else if (i == 4) TextAlign.End else TextAlign.Center) }
    }
}

@Composable
private fun GenBars(pts: List<Pt>) {
    if (pts.isEmpty()) return
    val tm = rememberTextMeasurer()
    Canvas(Modifier.fillMaxWidth().height(160.dp)) {
        val L = 40.dp.toPx(); val B = 18.dp.toPx(); val cw = size.width - L
        val max = maxOf(1.0, pts.maxOf { it.gen ?: 0.0 })
        val t0 = pts.first().t; val t1 = pts.last().t
        val bw = maxOf(0.6f, cw / pts.size)
        fun y(v: Double) = (6.dp.toPx() + (1 - v / max) * (size.height - B - 6.dp.toPx())).toFloat()
        for (i in 0..2) { val v = max * i / 2; drawLine(Color.White.copy(alpha = 0.08f), Offset(L, y(v)), Offset(size.width, y(v)), 1f); label(tm, fmt(v), L - 4.dp.toPx(), y(v), TextAlign.End) }
        pts.filter { (it.gen ?: 0.0) > 0 }.forEach { p ->
            val x = L + ((p.t - t0).toFloat() / (t1 - t0).coerceAtLeast(1)) * (cw - bw)
            drawRect(Tw.gen, Offset(x, y(p.gen!!)), Size(bw, y(0.0) - y(p.gen)))
        }
        for (i in 0..4) { val t = t0 + (t1 - t0) * i / 4; label(tm, xTickLabel(t, t1 - t0), L + cw * i / 4, size.height - 6.dp.toPx(), if (i == 0) TextAlign.Start else if (i == 4) TextAlign.End else TextAlign.Center) }
    }
}

// ---------- Data: the raw hourly table, with CSV export ----------

@Composable
fun DataTab(f: DamFeed) {
    val rows = f.hours().reversed()
    val ctx = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard("Hourly data", "Last ${rows.size} hours · newest first", icon = Icons.Outlined.TableChart) {
            Row(Modifier.panel(10.dp, Tw.line).clickable {
                val csv = (listOf("hour_start,gen_mwh,turbine_cfs,spill_cfs,release_cfs,lake_ft,tailwater_ft") +
                    f.hours().map { r -> listOf(r.start, r.gen, r.turbine, r.spill, r.release, r.lake, r.tail).joinToString(",") { it?.toString() ?: "" } }).joinToString("\n")
                ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/csv")
                    .putExtra(Intent.EXTRA_SUBJECT, "${f.dam.id}-hourly.csv").putExtra(Intent.EXTRA_TEXT, csv), "Export CSV"))
            }.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.IosShare, null, modifier = Modifier.size(18.dp)); Text("  Export CSV", fontSize = 16.sp)
            }
            Box(Modifier.padding(top = 12.dp).heightIn(max = 600.dp).horizontalScroll(rememberScrollState())) {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    val widths = listOf(118.dp, 52.dp, 72.dp, 52.dp, 66.dp, 62.dp)
                    Row(Modifier.background(Color(0xFF1A1F2A))) {
                        listOf("Hour", "MWh", "Turb cfs", "Spill", "Lake ft", "TW ft").forEachIndexed { i, h ->
                            Text(h, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut, textAlign = if (i == 0) TextAlign.Start else TextAlign.End, modifier = Modifier.width(widths[i]).padding(horizontal = 8.dp, vertical = 5.dp))
                        }
                    }
                    rows.forEach { r ->
                        HorizontalDivider(color = Tw.line)
                        Row {
                            val cells = listOf(timeLabel(r.start.toString()), fmt(r.gen), fmt(r.turbine), fmt(r.spill), fmt(r.lake, 2), fmt(r.tail, 2))
                            cells.forEachIndexed { i, c ->
                                Text(c, fontSize = 13.sp, fontWeight = if (i == 0) FontWeight.Medium else FontWeight.Normal, maxLines = 1, textAlign = if (i == 0) TextAlign.Start else TextAlign.End,
                                    modifier = Modifier.width(widths[i]).padding(horizontal = 8.dp, vertical = 5.dp))
                            }
                        }
                    }
                }
            }
        }
        SectionCard("Data sources", icon = Icons.Outlined.Description) {
            Text("•  Generation, releases, lake and tailwater: U.S. Army Corps of Engineers (CWMS), hour ending, Central time")
            Text("•  Schedules: Southwestern Power Administration", modifier = Modifier.padding(top = 4.dp))
            NoteText("Feed updated ${ago(f.generatedAt)}")
        }
    }
}

