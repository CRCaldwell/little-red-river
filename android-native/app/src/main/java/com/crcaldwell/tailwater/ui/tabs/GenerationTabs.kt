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
import androidx.compose.ui.platform.LocalDensity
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
import com.crcaldwell.tailwater.data.forecastWords
import com.crcaldwell.tailwater.data.noHours
import com.crcaldwell.tailwater.data.hoursInWords
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.crcaldwell.tailwater.data.calmHours
import com.crcaldwell.tailwater.data.dayGap
import com.crcaldwell.tailwater.data.dayHours
import com.crcaldwell.tailwater.data.gapText
import com.crcaldwell.tailwater.data.genGaps
import com.crcaldwell.tailwater.data.scheduleCheck
import com.crcaldwell.tailwater.data.stretches
import com.crcaldwell.tailwater.ui.UnknownText
import com.crcaldwell.tailwater.data.hours
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.outlookDays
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
import com.crcaldwell.tailwater.ui.LocalTick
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
    LocalTick.current
    val today = Clock.today()
    val days = remember(f) { f.schedule.associateBy { it.date } }
    fun mwOf(d: LocalDate) = days[d.toString()]?.scheduledMw?.takeIf { m -> m.any { it != null } } // may hold nulls: hours SWPA's page didn't give us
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
                val tot = m?.sumOf { it ?: 0.0 }
                val holes = m != null && m.any { it == null }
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
                    Text(when { tot == null -> "–"; tot > 0 -> (if (holes) "≥" else "") + fmt(tot); holes || (d >= today && f.scheduleCheck(d)?.old == true) -> "?"; else -> "none" }, fontSize = 10.sp, maxLines = 1,
                        color = if (on) sub else if ((tot ?: 0.0) > 0) Tw.gen else Tw.mut)
                }
            }
        }
        val m = mwOf(sel)
        val day = days[sel.toString()]
        if (m != null) {
            // A day that is over can no longer change.
            if (sel >= today) f.scheduleCheck(sel)?.let { c ->
                if (c.old) Text(c.text, fontSize = 14.sp, color = Tw.warnInk, modifier = Modifier.fillMaxWidth().panel(12.dp, Tw.soon.copy(alpha = 0.35f)).padding(horizontal = 14.dp, vertical = 12.dp))
                else NoteText(c.text)
            }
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
    @Composable fun gap() = UnknownText(f.dayGap(sel) + ".", Modifier.padding(top = 6.dp))
    when {
        f.schedule.isEmpty() && sel >= t -> {
            Text("Schedule unavailable", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            Text("This does not mean the dam will be off. The app checks again every time it refreshes.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp))
            gap()
        }
        sel > t -> {
            Text("No schedule posted yet", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            Text("SWPA usually posts each day's schedule the day before, and posts the weekend and Monday on Friday. The app checks SWPA every time it refreshes.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp))
            gap()
            Text("See the Generation tab for the hour-by-hour odds.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp))
        }
        sel == t -> {
            Text("SWPA hasn't posted today's schedule yet.", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            Text("Check back later, or see the Generation tab for our forecast.", color = Tw.mut, modifier = Modifier.padding(top = 6.dp))
            gap()
        }
        else -> Text("No SWPA schedule saved for this day. SWPA overwrites each day's page a week later, and this app only has the days it saved.", color = Tw.mut)
    }
}

/** Scheduled MW (wide, orange) with the Corps' metered value (narrow, blue) over it. An hour nobody has reported is a
 *  full-height grey block, wide for the schedule and narrow for the meter, so it can't be read as zero. */
@Composable
internal fun DayChart(f: DamFeed, sel: LocalDate, m: List<Double?>, act: List<Double?>?, versions: Int?) {
    val acts = act.orEmpty()
    val max = maxOf(1.0, m.maxOf { it ?: 0.0 }, acts.filterNotNull().maxOrNull() ?: 0.0)
    val nice = ceil(max / 20) * 20
    val isToday = sel == Clock.today()
    val tm = rememberTextMeasurer()
    val metered = acts.filterNotNull()
    val missing = m.count { it == null }
    // Only an hour that has ended can lack a metered reading.
    val unread = (0 until if (isToday) Clock.hour() else if (sel < Clock.today()) 24 else 0).filter { acts.getOrNull(it) == null }
    SectionCard(longDate(sel), if (sel > Clock.today()) "SWPA schedule, MW per hour" else "Scheduled vs. metered, MW per hour", icon = Icons.Outlined.CalendarMonth) {
        val plan = hoursInWords(List(24) { h -> m.getOrNull(h).let { if (it == null) "schedule missing" else if (it > 0) "${fmt(it)} MW scheduled" else "nothing scheduled" } })
        val read = hoursInWords(List(24) { h -> acts.getOrNull(h)?.let { "${fmt(it)} MWh metered" } ?: if (h in unread) "no metered reading" else "" })
        val words = "Bar chart. $plan.${if (read.isEmpty()) "" else " $read."} The list Hour by hour has the same numbers."
        Canvas(Modifier.fillMaxWidth().height(220.dp).semantics { contentDescription = words }) {
            val L = 30.dp.toPx(); val B = 20.dp.toPx(); val cw = (size.width - L) / 24
            fun y(v: Double) = ((size.height - B) - (v / nice) * (size.height - B - 8.dp.toPx())).toFloat()
            for (g in 0..4) { val v = nice / 4 * g; drawLine(Color.White.copy(alpha = 0.08f), Offset(L, y(v)), Offset(size.width, y(v)), 1f); label(tm, fmt(v), L - 4.dp.toPx(), y(v), TextAlign.End) }
            for (h in 0 until 24 step 3) label(tm, hourLabel(h), L + cw * (h + 0.5f), size.height - 7.dp.toPx())
            fun gap(h: Int, at: Float, w: Float) = drawRect(Tw.missing, Offset(L + cw * (h + at), y(nice)), Size(cw * w, y(0.0) - y(nice)))
            m.forEachIndexed { h, v -> if (v == null) gap(h, 0.08f, 0.84f) else if (v > 0) drawRect(Tw.gen, Offset(L + cw * (h + 0.08f), y(v)), Size(cw * 0.84f, y(0.0) - y(v))) }
            acts.forEachIndexed { h, v -> if (v != null && v > 0) drawRect(Tw.lakeEdge, Offset(L + cw * (h + 0.34f), y(v)), Size(cw * 0.32f, y(0.0) - y(v))) }
            // Over the scheduled bar, so a run on the schedule never hides that its reading is missing.
            unread.forEach { gap(it, 0.34f, 0.32f) }
            if (isToday) { val x = L + cw * (Clock.hour() + 0.5f); drawLine(Color.White.copy(alpha = 0.6f), Offset(x, 4.dp.toPx()), Offset(x, size.height - B), 1.5.dp.toPx()) }
        }
        LegendRow(listOf(Tw.gen to "SWPA schedule", Tw.lakeEdge to "Actual (Corps)", Tw.missing to "Missing"))
        Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Total", fontWeight = FontWeight.Bold, fontSize = 16.sp)
            Spacer(Modifier.weight(1f))
            Text("${if (missing > 0) "at least " else ""}${fmt(m.sumOf { it ?: 0.0 })} MWh scheduled" + if (metered.isNotEmpty()) " · ${fmt(metered.sum())} actual" + (if (unread.isNotEmpty()) " (${unread.size} h missing)" else "") else "", fontSize = 14.sp, color = Tw.mut)
        }
        if (missing > 0) UnknownText("$missing hour${if (missing == 1) " is" else "s are"} missing from this schedule. That does not mean the dam will be off.", Modifier.padding(top = 6.dp))
        if (unread.isNotEmpty()) UnknownText("${unread.size} hour${if (unread.size == 1) " has" else "s have"} no metered reading (narrow grey bars). That does not mean zero.", Modifier.padding(top = 6.dp))
        if ((versions ?: 0) > 1) NoteText("SWPA revised this schedule ${versions!! - 1} time(s); showing the latest.")
    }
}

@Composable
private fun HourByHour(f: DamFeed, sel: LocalDate, m: List<Double?>, act: List<Double?>?) {
    val isToday = sel == Clock.today()
    val nowH = Clock.hour()
    val um = f.dam.unitMw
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
                Text(fmt(v), fontSize = 15.sp, color = if ((v ?: 0.0) > 0) Tw.gen else Tw.ink, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
                Text(if (v == null || um == null) "–" else fmt(v / um, 1), fontSize = 15.sp, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
                Text(a?.let { fmt(it) } ?: "·", fontSize = 15.sp, color = if ((a ?: 0.0) >= 10) Tw.gen else Tw.mut, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun Reliability(f: DamFeed) {
    val t = Clock.today().toString()
    val past = f.schedule.filter { it.date < t && it.scheduledMwh != null && it.actualMwh.all { v -> v != null } } // only days with every hour, both ways
    val sched = past.sumOf { it.scheduledMwh ?: 0.0 }
    val act = past.sumOf { d -> d.actualMwh.sumOf { it ?: 0.0 } }
    val match = past.count { d -> ((d.scheduledMwh ?: 0.0) > 0) == (d.actualMwh.sumOf { it ?: 0.0 } >= 20) }
    SectionCard("Schedule vs. actual", "last ${past.size} days", icon = Icons.Filled.CheckCircle) {
        if (past.isNotEmpty()) {
            Text("Scheduled ${fmt(sched)} MWh, actually generated ${fmt(act)} MWh. The schedule called generation correctly on $match of ${past.size} days.", fontSize = 16.sp)
            NoteText("Generation often starts an hour or two later and runs lighter than SWPA's plan.")
        } else Text("Builds up as the app archives schedules.", color = Tw.mut)
    }
}

internal fun shareText(f: DamFeed, sel: LocalDate, m: List<Double?>): String {
    val unit = f.dam.unitMw
    val holes = m.any { it == null }
    val runs = mutableListOf<String>()
    var s: Int? = null
    m.forEachIndexed { h, v ->
        val on = if (unit != null) (v ?: 0.0) >= unit / 2 else (v ?: 0.0) > 0
        if (on && s == null) s = h
        if ((!on || h == 23) && s != null) {
            val e = if (on) 24 else h
            val u = unit?.let { " (${maxOf(1, (m.subList(s!!, e).maxOf { v2 -> v2 ?: 0.0 } / it).roundToInt())} units)" } ?: ""
            runs += stretches((s!! until e).toList()) + u; s = null
        }
    }
    val plan = "${when { runs.isNotEmpty() -> "generation " + runs.joinToString(", "); holes -> "schedule incomplete"; m.sumOf { it ?: 0.0 } > 0 -> "low output only (under half a unit)"; else -> "no generation scheduled" }}.${if (runs.isNotEmpty() && holes) " Some hours are missing from this schedule." else ""}"
    val check = if (sel >= Clock.today()) f.scheduleCheck(sel) else null // an unverified schedule says so before it says anything else
    return "${f.dam.name} Dam (${f.dam.river}), ${longDate(sel)}: ${if (check?.old == true) "${check.text} It showed $plan" else plan + (check?.let { " ${it.text}." } ?: "")} SWPA schedule, via Arkansas Tailwaters."
}

// ---------- Generation outlook (the Apple apps' ForecastView) ----------

@Composable
fun GenerationTab(f: DamFeed) {
    LocalTick.current
    val meta = f.forecastMeta
    val bt = meta.o("backtest")
    val rain = f.rain().associateBy { it.date }
    val corps = f.usace()
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column {
            Text("Generation outlook · next 7 days", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp)
            NoteText("Days that SWPA has posted start from its schedule. Later days are odds from 20 years of Corps records: recent generation, lake level, rain, season, weekday, and how hot or cold it is forecast to be where the power is used.")
        }
        ForecastNote(f.generatedAt)
        val days = f.outlookDays()
        if (days.isEmpty()) Text("Forecast unavailable right now.", color = Tw.mut)
        days.forEach { DayCard(f, it, rain[it.date]) }
        if (corps.isNotEmpty()) CorpsCard(corps)
        if (bt != null) AccuracyCard(bt, meta.s("trained_through") ?: bt.s("trained_through") ?: "", meta.o("record"))
    }
}

@Composable
private fun DayCard(f: DamFeed, d: ForecastDay, rain: RainDay?) {
    val date = LocalDate.parse(d.date)
    val title = if (date == Clock.today()) "Today" else fd(date, "EEEE, MMM d")
    Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(title, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
            Text(pct(d.pGenerate), fontSize = 24.sp, fontWeight = FontWeight.Bold, color = riskColor(d.pGenerate))
            Text(" chance", fontSize = 13.sp, color = Tw.mut)
        }
        val lu = d.likelyUnits.map { it?.roundToInt() }
        val known = lu.count { it != null }
        val top = maxOf(1.0, f.dam.units ?: 0.0, lu.maxOfOrNull { it ?: 0 }?.toDouble() ?: 0.0)
        if (known > 0) {
            Row(Modifier.fillMaxWidth().height(42.dp).clearAndSetSemantics { contentDescription = forecastWords(d) }, horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.Bottom) {
                lu.forEach { u ->
                    val fr = minOf(1f, (u ?: 0) / top.toFloat())
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        if (u != null && u > 0) Text("$u", fontSize = 8.sp, fontWeight = FontWeight.Bold, color = Tw.gen, lineHeight = 9.sp)
                        Box(Modifier.fillMaxWidth().height(if (u == null) 30.dp else if (u > 0) (8 + 22 * fr).dp else 4.dp)
                            .background(if (u == null) Tw.unknown.copy(alpha = 0.22f) else if (u > 0) Tw.gen.copy(alpha = 0.45f + 0.55f * fr) else Tw.mut.copy(alpha = 0.18f)))
                    }
                }
            }
        } else if (d.hourlyP.any { it != null }) {
            Row(Modifier.fillMaxWidth().height(22.dp).clearAndSetSemantics { contentDescription = forecastWords(d) }.clip(RoundedCornerShape(4.dp)), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                d.hourlyP.forEach { p -> Box(Modifier.weight(1f).height(22.dp).background(riskColor(p))) }
            }
        } else UnknownText("Hourly forecast unavailable.")
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { listOf("12a", "6a", "12p", "6p", "12a").forEach { Text(it, fontSize = 9.sp, color = Tw.mut) } }
        Row(Modifier.fillMaxWidth()) {
            f.calmHours(date)?.let { "No generation scheduled ${hourLabel(it.first)}–${hourLabel(it.second + 1)}" }?.let { Icon(Icons.Outlined.CalendarMonth, null, tint = Tw.mut, modifier = Modifier.size(13.dp)); Text(" $it", fontSize = 12.sp, color = Tw.mut) }
            Spacer(Modifier.weight(1f))
            val inches = rain?.rainIn; val chance = rain?.pop
            if (inches == null || chance == null) Text("Rain forecast unavailable", fontSize = 12.sp, color = Tw.mut)
            else { Icon(Icons.Outlined.Cloud, null, tint = Tw.mut, modifier = Modifier.size(13.dp)); Text(" ${String.format(Locale.US, "%.2f", inches)} in ($chance%)", fontSize = 12.sp, color = Tw.mut) }
        }
        // Worked out from the hourly forecast itself, so a missing summary field can't turn it into "no generation".
        val on = lu.indices.filter { (lu[it] ?: 0) > 0 }
        val fromSchedule = d.basis == "schedule"
        // A day that starts from the schedule can't be beaten by it, unless its run is too small to show as a unit: then it is still named.
        val scheduled = (!fromSchedule || on.isEmpty()) && f.dayHours(date).any { (it.mw ?: 0.0) > 0 }
        fun units(n: Int) = "$n unit${if (n == 1) "" else "s"}"
        if (scheduled) UnknownText("SWPA has generation scheduled this day. See the Schedule tab; it beats this forecast.")
        if (on.isNotEmpty()) {
            val most = on.maxOf { lu[it]!! }
            Text("Likely ${if (most > 1) "up to " else ""}${units(most)}, ${stretches(on)} (${on.size} h)", fontWeight = FontWeight.SemiBold)
            val levels = on.map { lu[it]!! }.distinct().sortedDescending()
            if (levels.size > 1) NoteText(levels.joinToString(" · ") { n -> "${units(n)}: ${on.count { lu[it] == n }} h" })
        } else if (known == 24 && !scheduled) Text(noHours(d), fontWeight = FontWeight.SemiBold)
        f.dayGap(date).takeIf { it.isNotEmpty() }?.let { UnknownText("$it.") }
        if (known in 1..23) UnknownText("Some hours are missing from this forecast.")
        if (known > 0) Text(if (fromSchedule) "From SWPA's posted schedule, which can change without notice." else "Based on the recent pattern. It is often off by a few unit-hours.", fontSize = 11.sp, color = Tw.mut)
        else if ((d.pGenerate ?: 0.0) >= 0.3 && d.expectedMwh != null) NoteText("If they run: about ${fmt(d.expectedMwh)} MWh expected")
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

/** Forecasts as they were given, scored after the fact. Shown once there are enough days to mean something, as on the web. */
internal fun recordLine(r: kotlinx.serialization.json.JsonObject?): String {
    val calls = r.d("calls")?.takeIf { it >= 70 } ?: return ""
    val right = r.d("right") ?: return ""
    val yesterday = r.d("yesterday_right") ?: return ""
    val since = r.s("since")?.let { runCatching { LocalDate.parse(it) }.getOrNull() } ?: return ""
    return "Since ${fd(since, "MMM d, yyyy")}, the forecasts shown here were right on ${pct(right / calls)} of ${fmt(calls)} calls, one to seven days ahead. " +
        "\"Same as yesterday\" would have been right on ${pct(yesterday / calls)}."
}

@Composable
private fun AccuracyCard(bt: kotlinx.serialization.json.JsonObject, trained: String, record: kotlinx.serialization.json.JsonObject?) {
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
        NoteText("Trained again every week, last through $trained. The test is of the model alone, without SWPA's schedule. Rain forecasts are shown but not used: they didn't make it better.")
        recordLine(record).takeIf { it.isNotEmpty() }?.let { Text(it, fontSize = 14.sp, modifier = Modifier.padding(top = 6.dp)) }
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
internal data class Pt(val t: Long, val lake: Double?, val gen: Double?)

@Composable
fun LakeTab(f: DamFeed) {
    var range by remember { mutableStateOf("month") }
    val repo = LocalRepo.current
    val history by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<kotlinx.serialization.json.JsonObject>?>(null, range) {
        if (range != "month") value = repo?.jsonFile("${f.dam.id}_history.json", 6 * 3600_000L)
    }
    val pts: List<Pt> = if (range == "month") f.hours().map { Pt(it.start.toInstant().toEpochMilli(), it.lake, it.gen) }
    else {
        val days = RANGES.first { it.first == range }.third
        val cut = days?.let { System.currentTimeMillis().coerceAtMost(Clock.now().toEpochMilli()) - it * 86_400_000L } ?: Long.MIN_VALUE
        history?.value.a("rows").mapNotNull { r ->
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
        if (range != "month" && history?.offline == true) com.crcaldwell.tailwater.ui.OfflineBanner()
        SectionCard("${f.dam.name} Lake level", icon = Icons.Filled.Straighten) { LakeLine(pts.filter { it.lake != null }, f.dam.topConservationFt) }
        SectionCard("Generation (${if (range == "month") "hourly" else "daily"} MWh)", icon = Icons.Filled.Bolt) { GenBars(pts, range == "month") }
        NoteText("Full pool is the top of the conservation pool. Above it, the Corps is storing flood water and generation tends to run long. Well below it, generation is mostly short peaking runs.")
    }
}

/** The lake chart in words, for a screen reader (web: lineChart). */
internal fun lakeWords(pts: List<Pt>, top: Double?): String {
    val read = pts.filter { it.lake != null }
    if (read.isEmpty()) return "No lake readings."
    fun day(t: Long) = java.time.Instant.ofEpochMilli(t).atZone(com.crcaldwell.tailwater.data.CENTRAL).format(DateTimeFormatter.ofPattern("MMMM d, yyyy", Locale.US))
    fun feet(p: Pt) = "${fmt(p.lake, 2)} ft on ${day(p.t)}"
    return "Line chart of the lake level from ${day(read.first().t)} to ${day(read.last().t)}. Latest ${feet(read.last())}. Lowest ${feet(read.minBy { it.lake!! })}, highest ${feet(read.maxBy { it.lake!! })}." +
        (top?.let { " Full pool is ${fmt(it, 2)} ft." } ?: "")
}

/** The generation chart in words (web: barChart). */
internal fun genWords(pts: List<Pt>, hourly: Boolean): String {
    val read = pts.mapNotNull { it.gen }; val ran = read.filter { it > 0 }
    if (read.isEmpty()) return "No generation readings."
    return "Bar chart of generation: ${fmt(ran.sum())} MWh in all, in ${fmt(ran.size.toDouble())} of the ${fmt(read.size.toDouble())} ${if (hourly) "hours" else "days"} with a reading" +
        (if (ran.isEmpty()) "." else ", at most ${fmt(ran.max())} MWh in one ${if (hourly) "hour" else "day"}.") + if (hourly) " The Data tab lists every hour." else ""
}

private fun xTickLabel(t: Long, span: Long): String {
    val d = java.time.Instant.ofEpochMilli(t).atZone(java.time.ZoneOffset.UTC)
    return when { span > 400 * 86_400_000L -> "${d.year}"; span > 40 * 86_400_000L -> d.format(DateTimeFormatter.ofPattern("MMM ''yy", Locale.US)); else -> d.format(DateTimeFormatter.ofPattern("MMM d", Locale.US)) }
}

@Composable
private fun LakeLine(pts: List<Pt>, top: Double?) {
    if (pts.size < 2) { Text("No lake readings.", color = Tw.mut); return }
    val tm = rememberTextMeasurer()
    val words = remember(pts, top) { lakeWords(pts, top) }
    Canvas(Modifier.fillMaxWidth().height(220.dp).semantics { contentDescription = words }) {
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

/** Generation over time. Hours or days without a reading are full-height grey blocks, so a gap never looks like zero. */
@Composable
internal fun GenBars(pts: List<Pt>, hourly: Boolean) {
    if (pts.isEmpty()) return
    val tm = rememberTextMeasurer()
    val gaps = remember(pts, hourly) { genGaps(pts.map { it.t to it.gen }, hourly) }
    val words = remember(pts, hourly) { genWords(pts, hourly) }
    Canvas(Modifier.fillMaxWidth().height(160.dp).semantics { contentDescription = words }) {
        val L = 40.dp.toPx(); val B = 18.dp.toPx(); val cw = size.width - L
        val max = maxOf(1.0, pts.maxOf { it.gen ?: 0.0 })
        val t0 = pts.first().t; val t1 = pts.last().t
        val step = if (hourly) 3_600_000L else 86_400_000L
        val bw = maxOf(0.6f, cw / ((t1 - t0) / step + 1))
        fun x(t: Long) = L + ((t - t0).toFloat() / (t1 - t0).coerceAtLeast(1)) * (cw - bw)
        fun y(v: Double) = (6.dp.toPx() + (1 - v / max) * (size.height - B - 6.dp.toPx())).toFloat()
        for (i in 0..2) { val v = max * i / 2; drawLine(Color.White.copy(alpha = 0.08f), Offset(L, y(v)), Offset(size.width, y(v)), 1f); label(tm, fmt(v), L - 4.dp.toPx(), y(v), TextAlign.End) }
        gaps.forEach { drawRect(Tw.missing, Offset(x(it.start), y(max)), Size(x(it.end - step) - x(it.start) + bw, y(0.0) - y(max))) }
        pts.filter { (it.gen ?: 0.0) > 0 }.forEach { p -> drawRect(Tw.gen, Offset(x(p.t), y(p.gen!!)), Size(bw, y(0.0) - y(p.gen))) }
        for (i in 0..4) { val t = t0 + (t1 - t0) * i / 4; label(tm, xTickLabel(t, t1 - t0), L + cw * i / 4, size.height - 6.dp.toPx(), if (i == 0) TextAlign.Start else if (i == 4) TextAlign.End else TextAlign.Center) }
    }
    if (gaps.isNotEmpty()) UnknownText(gapText(gaps, hourly), Modifier.padding(top = 6.dp))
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
                    val k = LocalDensity.current.fontScale.coerceAtLeast(1f)   // "Dec 23, 12:00 PM" must fit whole: without AM or PM, noon and midnight look the same
                    val widths = listOf(138.dp, 52.dp, 72.dp, 52.dp, 66.dp, 62.dp).map { it * k }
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

