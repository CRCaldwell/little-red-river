package com.crcaldwell.tailwater.data

import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.roundToInt

/** Generation wording, ported line for line from the web app (gen.js). Every feed has been through FeedCheck first. */

val CENTRAL: ZoneId = ZoneId.of("America/Chicago")

/** Clock seam so screenshot tests can freeze time at the feed's timestamp. */
object Clock {
    @Volatile var now: () -> Instant = { Instant.now() }
    fun central(): ZonedDateTime = now().atZone(CENTRAL)
    fun today(): LocalDate = central().toLocalDate()
    fun hour(): Int = central().hour
}

/** Our forecast's chance of generation for a day: [p] = its daily figure, [top] = the highest of its hourly figures. They
 *  come from separate models and are never mixed: the hourly one is always named as such. [from] = when a forecast more
 *  than 3 hours old was made. */
data class Odds(val p: Double?, val top: Double?, val part: Boolean, val from: String = "")

/** A day without a complete, verified schedule: [why] in words, and what our forecast says. */
data class OpenDay(val date: LocalDate, val why: String, val odds: Odds?)

/** The next stretch of generation, or why there is none to name. [noData] = days ahead nobody has told us about;
 *  [partial] = days with some hours missing; [open] = days without a complete, verified schedule (a forecast never closes
 *  such a day); [low] = the first day with only low output scheduled. */
/** The day and the hour (1-24) a run stops. */
data class RunEnd(val date: LocalDate, val hour: Int)

/** Where a run that is still on at midnight ends (web: pastMidnight). [last] = null when it stops the same day. [more] = the
 *  schedule itself stops there, so nobody has said whether the water does. [most] = the most units after midnight. */
data class PastMidnight(val last: RunEnd? = null, val more: Boolean = false, val most: Int = 0, val old: Boolean = false)

data class NextGen(
    val date: LocalDate? = null, val start: Int = 0, val end: Int = 0, val scheduled: Boolean = false, val old: Boolean = false,
    val units: Int? = null, val p: Double? = null, val from: String = "", val low: LocalDate? = null, val ran: Boolean = false,
    val noData: List<LocalDate> = emptyList(), val partial: List<LocalDate> = emptyList(), val open: List<OpenDay> = emptyList(),
    val later: PastMidnight = PastMidnight(),
)

fun DamFeed.scheduleFor(date: LocalDate): ScheduleDay? = schedule.firstOrNull { it.date == date.toString() }
fun DamFeed.forecastFor(date: LocalDate): ForecastDay? = outlook().firstOrNull { it.date == date.toString() }

/** Next stretch of generation: SWPA's schedule when posted, otherwise our forecast (web: nextGeneration). */
fun DamFeed.nextGeneration(threshold: Double = 0.5): NextGen {
    val today = Clock.today()
    val noData = mutableListOf<LocalDate>()
    val partial = mutableListOf<LocalDate>()
    val open = mutableListOf<OpenDay>()
    var low: LocalDate? = null
    var ran = false // today's schedule had generation in the hours already gone, so nothing ahead means "no more"
    for (off in 0 until 7) {
        val date = today.plusDays(off.toLong())
        val first = if (off == 0) Clock.hour() else 0
        val cells = dayHours(date, threshold)
        val ahead = cells.drop(first)
        if (off == 0) ran = cells.take(first).any { it.on && it.scheduled }
        if (ahead.all { it.unknown } && dayOdds(date, first) == null) noData += date
        else if (ahead.any { it.unknown }) partial += date
        if (low == null && ahead.any { it.low }) low = date
        val s = (first until 24).firstOrNull { cells[it].on }
        if (s != null) {
            var e: Int = s
            while (e + 1 < 24 && cells[e + 1].on && cells[e + 1].scheduled == cells[s].scheduled) e++
            val run = cells.subList(s, e + 1)
            val later = pastMidnight(date, e, run[0].scheduled, threshold)
            return NextGen(date, s, e, run[0].scheduled, run[0].old || later.old, units = run.maxOf { it.units ?: 0 }.takeIf { it > 0 },
                p = if (run[0].scheduled) null else run.mapNotNull { it.p }.maxOrNull(), from = forecastAge(generatedAt).from, noData = noData, partial = partial, open = open, later = later)
        }
        if (ahead.any { !it.scheduled || it.old }) open += OpenDay(date, scheduleGap(ahead), dayOdds(date, first))
    }
    return NextGen(low = low, ran = ran, noData = noData, partial = partial, open = open)
}

private fun DamFeed.pastMidnight(day: LocalDate, end: Int, scheduled: Boolean, threshold: Double): PastMidnight {
    var out = PastMidnight()
    if (end != 23) return out
    var date = day.plusDays(1)
    while (true) {
        val cells = dayHours(date, threshold)
        val on = cells.takeWhile { it.on && it.scheduled == scheduled }
        if (on.isNotEmpty()) out = out.copy(last = RunEnd(date, on.size), most = maxOf(out.most, on.maxOf { it.units ?: 0 }), old = out.old || on.any { it.old })
        if (on.size < cells.size) return out.copy(more = scheduled && !cells[on.size].scheduled)
        date = date.plusDays(1)
    }
}

private fun scheduleGap(cells: List<HourCell>) =
    if (cells.none { it.scheduled }) "schedule unavailable" else if (cells.any { it.old }) "schedule not verified" else "schedule incomplete"

/** Today's daily figure includes hours already gone, so today only the hours left count. */
private fun DamFeed.dayOdds(date: LocalDate, first: Int): Odds? {
    val fc = forecastFor(date)
    val ps = fc?.hourlyP.orEmpty().drop(first).filterNotNull()
    val day = if (date == Clock.today()) null else fc?.pGenerate
    return if (day == null && ps.isEmpty()) null else Odds(day, ps.maxOrNull(), ps.isNotEmpty() && ps.size < 24 - first, forecastAge(generatedAt).from)
}

private fun odds100(p: Double) = if (p > 0 && p < 0.005) "under 1%" else pct(p)

/** "highest hour 83%" when one hour is likelier than the figure for the whole day, which would otherwise hide it. */
fun topHour(p: Double, top: Double?): String = if (top != null && (top * 100).roundToInt() > (p * 100).roundToInt()) "highest hour ${odds100(top)}" else ""

private fun oddsText(o: Odds?): String {
    if (o == null) return "forecast unavailable"
    val high = o.p?.let { topHour(it, o.top) }.orEmpty()
    return (if (o.p == null) "highest hourly forecast probability ${odds100(o.top!!)}" else "forecast generation probability ${odds100(o.p)}${if (high.isEmpty()) "" else " ($high)"}") +
        (if (o.part) " (hourly forecast incomplete)" else "") + if (o.from.isEmpty()) "" else " (delayed forecast from ${o.from})"
}

/** "Tomorrow: schedule unavailable; forecast generation probability 20%", or empty when that day has a complete, verified schedule. */
fun DamFeed.dayGap(date: LocalDate): String {
    val first = if (date == Clock.today()) Clock.hour() else 0
    val ahead = dayHours(date).drop(first)
    return if (ahead.any { !it.scheduled || it.old }) "${dayLabel(date)}: ${scheduleGap(ahead)}; ${oddsText(dayOdds(date, first))}" else ""
}

const val OLD_SCHEDULE = "Previously published schedule — verification unavailable"

data class ScheduleCheck(val old: Boolean, val text: String)

/** When SWPA's schedule for a day was last checked, or null when no schedule is posted for that day. */
fun DamFeed.scheduleCheck(date: LocalDate): ScheduleCheck? {
    val d = scheduleFor(date)?.takeIf { s -> s.scheduledMw.any { it != null } } ?: return null
    val at = FeedCheck.time(d.checked)?.let { clock(it) } ?: "unknown"
    return if (d.verified()) ScheduleCheck(false, "Checked with SWPA: $at") else ScheduleCheck(true, "$OLD_SCHEDULE. Last verified: $at.")
}

/** The warning for today's and tomorrow's schedule when SWPA could not be rechecked, or empty. */
fun DamFeed.oldScheduleNote(): String {
    val t = Clock.today()
    val old = listOf(t, t.plusDays(1)).mapNotNull { d -> scheduleCheck(d)?.takeIf { it.old }?.let { d to it.text } }
    return if (old.size == 2 && old[0].second == old[1].second) old[0].second else old.joinToString(" ") { (d, text) -> "${dayLabel(d)}: $text" }
}

fun hourLabel(h0: Int): String {
    val h = ((h0 % 24) + 24) % 24
    return when { h == 0 -> "12am"; h == 12 -> "noon"; h < 12 -> "${h}am"; else -> "${h - 12}pm" }
}

fun dayLabel(date: LocalDate, long: Boolean = false): String {
    val today = Clock.today()
    return when (date) {
        today -> "Today"
        today.plusDays(1) -> "Tomorrow"
        today.minusDays(1) -> "Yesterday"
        else -> date.format(DateTimeFormatter.ofPattern(if (long) "EEEE, MMM d" else "EEE, MMM d", Locale.US))
    }
}

private fun units(n: Int) = "$n unit${if (n == 1) "" else "s"}"

/** Text for nextGeneration(). "No generation scheduled" only covers days with a complete, verified SWPA schedule. */
fun windowSummary(w: NextGen): String {
    val days = { a: List<LocalDate> -> a.joinToString(", ") { dayLabel(it) } }
    val mid = { d: LocalDate -> dayLabel(d).replaceFirst(Regex("^To"), "to") } // "today", "tomorrow" inside a sentence
    val today = Clock.today()
    if (w.date == null) {
        if (w.noData.size == 7) return "Schedule unavailable · forecast unavailable"
        val none = { d: LocalDate -> if (w.low != null && w.low <= d) "Only low output (under half a unit) ${if (w.ran) "still " else ""}scheduled" else "No ${if (w.ran) "more " else ""}generation scheduled" }
        val gap = w.open.firstOrNull() ?: return "${none(today.plusDays(6))} in the next 7 days"
        val last = gap.date.minusDays(1)
        val top = w.open.maxBy { it.odds?.p ?: 0.0 } // the first of the likeliest
        val p = top.odds?.p ?: 0.0
        return (if (gap.date == today) "" else "${none(last)} ${if (last == today) "today" else "through ${mid(last)}"}. ") +
            "${dayLabel(gap.date)}: ${gap.why}; ${oddsText(gap.odds)}" +
            (if (top != gap && p >= 0.2) ". Highest day: ${pct(p)} ${mid(top.date)}" + (if (gap.odds == null && top.odds!!.from.isNotEmpty()) " (delayed forecast from ${top.odds.from})" else "") else "") +
            if (w.low != null && w.low >= gap.date) ". Low output scheduled ${mid(w.low)}" else ""
    }
    val running = w.scheduled && w.date == today && w.start <= Clock.hour()
    // "3am", "tomorrow 3am", "Sat, Dec 26 12am": a run can go on past midnight. A full day ends at 12am of the next one.
    val to = w.later.last?.let { if (it.hour == 24) RunEnd(it.date.plusDays(1), 0) else it }
    val stop = if (to == null) hourLabel(w.end + 1) else "${mid(to.date)} ${hourLabel(to.hour)}"
    val base = if (running) "Scheduled until ${if (w.later.more) "at least " else ""}$stop" else "${dayLabel(w.date)} ${hourLabel(w.start)}–$stop${if (w.later.more) " or later" else ""}"
    val unitText = w.units?.let { (if (w.later.most > it) "up to " else "") + units(maxOf(it, w.later.most)) }
    val gap = (if (w.noData.isNotEmpty()) " · no data for ${days(w.noData)}" else "") + (if (w.partial.isNotEmpty()) " · some hours missing for ${days(w.partial)}" else "")
    if (w.scheduled) {
        val unsure = w.open.map { it.date } - w.noData.toSet() - w.partial.toSet()
        return base + (unitText?.let { " · $it" } ?: "") + (if (w.old) " · schedule not verified" else if (unsure.isNotEmpty()) " · no confirmed schedule for ${days(unsure)}" else "") + gap
    }
    return base + (unitText?.let { " · likely $it" } ?: w.p?.let { " (${pct(it)})" } ?: "") + " · no confirmed schedule" + (if (w.from.isEmpty()) "" else " · delayed forecast from ${w.from}") + gap
}

/** Stands beside flow and generation in every state (R1 W-02). */
const val SAFETY = "Generation and river levels can change without notice. This app does not establish that it is safe to enter the river."

const val UNKNOWN_NOTE = "Current water conditions cannot be verified."

/** "4:00 PM", "noon", or "Dec 21, 4:00 PM" when it wasn't today. */
fun clock(t: Instant): String {
    val d = t.atZone(CENTRAL)
    val at = if (d.minute != 0 || d.hour % 12 != 0) d.format(DateTimeFormatter.ofPattern("h:mm a", Locale.US)) else if (d.hour == 0) "midnight" else "noon"
    return if (d.toLocalDate() == Clock.today()) at else "${d.format(DateTimeFormatter.ofPattern("MMM d", Locale.US))}, $at"
}

/** When a USGS gauge reading was measured, and whether it is too old to stand for the water now. */
data class GaugeSeen(val late: Boolean, val text: String)
fun gaugeSeen(epochSeconds: Long): GaugeSeen {
    val t = Instant.ofEpochSecond(epochSeconds)
    return FeedCheck.gaugeLate(t).let { GaugeSeen(it, "${if (it) "Data delayed · measured" else "Measured"} ${clock(t)}") }
}

/** For gauge values shown together, given as name to seconds: one line when all were measured at the same time, else one for each, so
 *  that a fresh value never hides that another is old, nor the other way round (web: gaugesSeen). */
fun gaugesSeen(values: List<Pair<String, Long>>): List<GaugeSeen> {
    val all = values.map { it.first to gaugeSeen(it.second) }
    if (all.distinctBy { it.second.text }.size < 2) return all.take(1).map { it.second }
    return all.map { (name, s) -> s.copy(text = "$name: ${s.text.replaceFirstChar(Char::lowercase)}") }
}

/** A chart of a day in words: what each hour says, once for every run of hours that say the same. */
fun hoursInWords(hours: List<String>): String {
    val runs = mutableListOf<Triple<String, Int, Int>>()
    hours.forEachIndexed { h, t -> val l = runs.lastOrNull(); if (l?.first == t) runs[runs.size - 1] = Triple(t, l.second, h + 1) else runs += Triple(t, h, h + 1) }
    return runs.filter { it.first.isNotEmpty() }.joinToString("; ") { (t, from, to) -> if (from == 0 && to == 24) "$t all day" else "$t ${hourLabel(from)}–${hourLabel(to)}" }
}

/** The headline of a forecast day on which no single hour is expected to run. It always keeps the chance: the units and the
 *  chance come from separate models, so "no hours" alone could deny a real one. Same words as noHours in gen.js. */
fun noHours(d: ForecastDay): String {
    val top = d.hourlyP.filterNotNull().maxOrNull()
    val high = d.pGenerate?.let { topHour(it, top) }.orEmpty()
    return "No particular hours predicted" + when {
        d.pGenerate != null -> ". Chance of generation: ${odds100(d.pGenerate)}${if (high.isEmpty()) "" else " ($high)"}"
        top != null -> ". Highest hourly chance: ${odds100(top)}"
        else -> ""
    }
}

/** The bars of a forecast day in words, hour by hour: the same numbers as the web's table "Every hour in numbers".
 *  The units and the chance come from separate models, so 0 units is only a number here, never "no generation". */
fun forecastWords(d: ForecastDay): String = "Hourly forecast: " + hoursInWords(List(24) { h ->
    val u = d.likelyUnits.getOrNull(h)?.roundToInt(); val p = d.hourlyP.getOrNull(h)
    listOfNotNull(u?.let { "$it unit-equivalent${if (it == 1) "" else "s"} predicted" }, p?.let { "${pct(it)} chance of generation" })
        .joinToString(", ").ifEmpty { "no forecast" }
}) + "."

/** The lake and tailwater level as far as they may be shown now. [lakeNote] says when a late lake level was measured, [lakeSeen] and
 *  [tailwaterSeen] when any level was. */
data class Levels(val lake: Double?, val vsFull: Double?, val lakeNote: String, val tailwater: Double?, val lakeSeen: String = "", val tailwaterSeen: String = "")

/** Each level's age is measured against the clock, on its own, whatever the age of the generation reading beside it. A tailwater
 *  level more than 3 hours old, or one that nothing dates, is unknown. The lake moves slowly: after 3 hours it is only shown with
 *  its time, and after a day it is unknown too. Same rule as `levels` in check.js. */
fun DamFeed.levels(): Levels {
    fun at(s: String?, hours: Long) = FeedCheck.time(s)?.takeIf { t -> (Clock.now().toEpochMilli() - t.toEpochMilli()) in -5 * 60_000L..hours * 3_600_000L }
    val c = current
    val lakeAt = at(c?.lakeAt, 24)?.takeIf { c?.lastLake != null }
    val tailwaterAt = at(c?.tailwaterAt, FeedCheck.LATE_MIN / 60)?.takeIf { c?.lastTailwater != null }
    return Levels(
        lake = c?.lastLake.takeIf { lakeAt != null }, vsFull = c?.lastLakeVsFull.takeIf { lakeAt != null },
        lakeNote = if (lakeAt != null && FeedCheck.gaugeLate(lakeAt)) gaugeSeen(lakeAt.epochSecond).text else "",
        tailwater = c?.lastTailwater.takeIf { tailwaterAt != null },
        lakeSeen = lakeAt?.let { gaugeSeen(it.epochSecond).text } ?: "", tailwaterSeen = tailwaterAt?.let { gaugeSeen(it.epochSecond).text } ?: "",
    )
}

/** How old a forecast is, by when its file was made. After 3 hours it is [late] and says so; after a day, or when nothing says how
 *  old it is, it is [gone]: not shown any more. */
data class ForecastAge(val gone: Boolean, val from: String) {
    val text get() = if (from.isEmpty()) "" else "Data delayed · forecast from $from"
    val late get() = gone || from.isNotEmpty()
}
fun forecastAge(made: String?): ForecastAge {
    val t = FeedCheck.time(made) ?: return ForecastAge(true, "")
    val gone = t.plusSeconds(86_400) < Clock.now()
    return ForecastAge(gone, if (!gone && FeedCheck.gaugeLate(t)) clock(t) else "")
}

/** Our generation forecast, as long as it may still be used. */
fun DamFeed.outlook(): List<ForecastDay> = if (forecastAge(generatedAt).gone) emptyList() else forecast
/** Its days that are not over. */
fun DamFeed.outlookDays(): List<ForecastDay> = outlook().filter { it.date >= Clock.today().toString() }

/** The hours or days of a forecast that aren't over yet. A saved forecast can be old. The next entry's start is one's end; the last lasts [hours]. */
fun List<Period>.ahead(hours: Long): List<Period> = filterIndexed { i, p ->
    (FeedCheck.time(getOrNull(i + 1)?.startTime) ?: FeedCheck.time(p.startTime)?.plusSeconds(hours * 3600))?.let { it > Clock.now() } == true
}

/** When the readings were measured. This is never the time the feed was published. Empty when there is no reading. */
fun DamFeed.observedText(): String {
    val o = observed() ?: return ""
    val h = o.minutes / 60
    return if (o.late) "Data delayed · observed at ${clock(o.end)} (${if (h < 48) "$h hours ago" else "${h / 24} days ago"})" else "Observed: ${clock(o.end)} · ${o.minutes} min ago"
}

/** What a reader must know beside the status, or empty. */
fun DamFeed.caution(): String = when (genStatus()) {
    GenStatus.UNKNOWN -> UNKNOWN_NOTE
    GenStatus.DELAYED -> "These are the last readings received. $UNKNOWN_NOTE"
    GenStatus.RELEASE -> "Water is being released without generation."
    GenStatus.RAN -> "Generation was scheduled after the last reading, so the water may be up." + if (ranSince().any { it.old }) " The schedule has not been verified." else ""
    GenStatus.DUE, GenStatus.SOON -> {
        val next = dayHours(Clock.today()).drop(Clock.hour()).firstOrNull { it.on }
        "No generation in the last hour observed." + if (next?.scheduled != true) " Later today is our forecast, not a confirmed schedule." else if (next.old) " The schedule has not been verified." else ""
    }
    else -> ""
}

/** Total release in words. The total is never guessed from the turbines alone. */
data class ReleaseInfo(val cfs: Double?, val sub: String, val parts: String, val anyKnown: Boolean)

fun DamFeed.releaseInfo(): ReleaseInfo {
    val c = current
    val cfs = { v: Double? -> if (v == null) "unknown" else "${fmt(v)} cfs" }
    val parts = "Turbine ${cfs(c?.turbineCfs)} · spillway ${cfs(c?.spillCfs)}"
    if (c?.releaseCfs != null) return when (c.releaseSource) {
        "calculated" -> ReleaseInfo(c.releaseCfs, "calculated", "Calculated: turbine + spillway. $parts", true)
        "reported" -> ReleaseInfo(c.releaseCfs, "", "Reported by the Corps. $parts", true)
        else -> ReleaseInfo(c.releaseCfs, "", parts, true)
    }
    val last = lastRelease()
    return ReleaseInfo(null, "total unavailable", "Total release unavailable. $parts" + (last?.let { ". Last total: ${cfs(it.cfs)}${if (it.source == "calculated") " (calculated)" else ""} at ${clock(it.end)}" } ?: ""),
        c?.turbineCfs != null || c?.spillCfs != null || last != null)
}

/** Which flies suit the water: true = low water, false = generation, null = we can't tell. Needs a known total release. */
fun DamFeed.lowWater(st: GenStatus = genStatus()): Boolean? {
    if (st == GenStatus.ON || st == GenStatus.RELEASE) return false
    if (st != GenStatus.OFF && st != GenStatus.SOON && st != GenStatus.LOW) return null
    val cell = dayHours(Clock.today())[Clock.hour()]
    if (st == GenStatus.LOW && cell.on && cell.scheduled) return false // a scheduled run is starting up: the water is about to rise
    return current?.releaseCfs?.let { it < (dam.unitCfs ?: 3000.0) / 2 }
}

fun DamFeed.twoDayCells(): List<HourCell> = dayHours(Clock.today()) + dayHours(Clock.today().plusDays(1))

/** What the two-day strip can't show as bars: missing hours, days without a confirmed schedule, and an old schedule. */
fun DamFeed.stripNotes(): List<String> {
    val t = Clock.today()
    val cells = twoDayCells()
    val days = listOf(Triple("today", t, cells.take(24)), Triple("tomorrow", t.plusDays(1), cells.drop(24)))
    val odds = days.associate { (name, d, _) -> name to dayGap(d).takeIf { "probability" in it } }
    val none = days.filter { (name, _, c) -> odds[name] == null && c.all { it.unknown } }.map { it.first }
    val some = days.filter { (_, _, c) -> c.any { it.unknown } && !c.all { it.unknown } }.map { it.first }
    val w = nextGeneration()
    val said = if (w.date == null) w.open.firstOrNull()?.date else null // the "Next" line beside this chart already says it
    return buildList {
        if (none.isNotEmpty()) add("Schedule and forecast unavailable for ${none.joinToString(" or ")}.")
        if (some.isNotEmpty()) add("Some hours of the schedule or forecast are missing for ${some.joinToString(" or ")}.")
        days.forEach { (name, d, c) ->
            val ahead = if (name == "today") c.drop(Clock.hour()) else c
            odds[name]?.takeIf { d != said && ahead.any { it.chance || it.unknown } }?.let { add("$it.") }
        }
        // Bars that come from an old forecast say so, unless the "Next" line or a note above already does.
        val told = (this + windowSummary(w)).any { "delayed forecast" in it }
        val old = forecastAge(generatedAt).text
        if (!told && old.isNotEmpty() && cells.drop(Clock.hour()).any { !it.scheduled && !it.unknown }) add(old)
        oldScheduleNote().takeIf { it.isNotEmpty() }?.let { add(it) }
    }
}

/** Clock hours as separate stretches: [6,7,16,17] is "6am–8am, 4pm–6pm", and all 24 are "all day". The gaps are never swallowed. */
fun stretches(hrs: List<Int>): String {
    val runs = mutableListOf<Pair<Int, Int>>()
    hrs.forEach { h -> if (runs.lastOrNull()?.second == h) runs[runs.size - 1] = runs.last().first to h + 1 else runs += h to h + 1 }
    return runs.joinToString(", ") { if (it.first == 0 && it.second == 24) "all day" else "${hourLabel(it.first)}–${hourLabel(it.second)}" }
}

/** A day of the two-day strip in words, for a screen reader (web: dayWords). */
fun dayWords(cells: List<HourCell>): String {
    fun at(want: (HourCell) -> Boolean) = stretches(cells.indices.filter { want(cells[it]) })
    val parts = listOf(
        "generation scheduled" to at { it.on && it.scheduled }, "low output scheduled" to at { it.low && it.scheduled },
        "generation likely by our forecast, no schedule" to at { it.on && !it.scheduled },
        "no schedule, only a chance of generation" to at { it.chance }, "no schedule or forecast" to at { it.unknown },
    ).filter { it.second.isNotEmpty() }.joinToString("; ") { "${it.first} ${it.second}" }
    return parts.ifEmpty { "no generation scheduled" } + if (cells.any { it.old }) " (schedule not verified)" else ""
}

/** One line for a forecast day (web: outlookLine). The posted schedule outranks our forecast, and low odds, or no hour
 *  picked out by the forecast, never read as a quiet day. */
fun DamFeed.outlookLine(d: ForecastDay): String {
    val cells = dayHours(d.localDate())
    fun say(list: List<Int>) = list.max().let { n -> if (n == 0) "" else " ${if (list.any { it != n }) "up to " else ""}${units(n)}" }
    val run = (0..23).filter { cells[it].scheduled && cells[it].on }
    val unsure = if (cells.any { it.old }) " (not verified)" else ""
    if (run.isNotEmpty()) return "Scheduled${say(run.map { cells[it].units ?: 0 })}, ${stretches(run)}$unsure"
    if (cells.any { it.low }) return "Low output scheduled$unsure"
    if (unsure.isEmpty() && cells.all { it.scheduled }) return "No generation scheduled"
    val on = d.likelyUnits.indices.filter { (d.likelyUnits[it] ?: 0.0) > 0 }
    if (on.isNotEmpty()) return "Likely${say(on.map { d.likelyUnits[it]!!.roundToInt() })}, ${stretches(on)}"
    val p = d.pGenerate ?: return "Forecast unavailable"
    val high = topHour(p, d.hourlyP.filterNotNull().maxOrNull())
    return "${if (p >= 0.5) "Generation likely · no" else if (p >= 0.2) "Possible generation · no" else "No"} confirmed schedule" +
        (if (high.isEmpty()) "" else " · $high") + if (d.hourlyP.count { it != null } < 24) " · hourly forecast incomplete" else ""
}

/** Hours or days in a row without a generation reading, from [start] up to [end] (milliseconds). */
data class GenGap(val start: Long, val end: Long, val count: Int)

private const val HOUR_MS = 3_600_000L
private const val DAY_MS = 24 * HOUR_MS

/** Gaps in a history of (time, generation) points, whether the reading is blank or the hour is absent. */
fun genGaps(points: List<Pair<Long, Double?>>, hourly: Boolean): List<GenGap> {
    val step = if (hourly) HOUR_MS else DAY_MS
    val out = mutableListOf<GenGap>()
    fun add(t: Long) { val l = out.lastOrNull(); if (l?.end == t) out[out.size - 1] = l.copy(end = t + step, count = l.count + 1) else out += GenGap(t, t + step, 1) }
    var due = points.firstOrNull()?.first ?: return out
    for ((t, gen) in points) {
        while (due < t) { add(due); due += step }
        if (gen == null) add(t)
        due = t + step
    }
    return out
}

/** Says which hours or days are missing: the newest three stretches by name, the rest by number. */
fun gapText(gaps: List<GenGap>, hourly: Boolean): String {
    fun date(t: Long) = Instant.ofEpochMilli(t).atZone(if (hourly) CENTRAL else java.time.ZoneOffset.UTC).format(DateTimeFormatter.ofPattern("MMM d", Locale.US))
    fun hour(t: Long) = hourLabel(Instant.ofEpochMilli(t).atZone(CENTRAL).hour)
    fun name(g: GenGap) = when {
        !hourly -> if (g.count == 1) date(g.start) else "${date(g.start)} to ${date(g.end - DAY_MS)}"
        date(g.start) == date(g.end) -> "${date(g.start)} ${hour(g.start)}–${hour(g.end)}"
        else -> "${date(g.start)} ${hour(g.start)} to ${date(g.end)} ${hour(g.end)}"
    }
    val n = gaps.sumOf { it.count }
    val more = gaps.size - 3
    return "$n ${if (hourly) "hour" else "day"}${if (n == 1) " is" else "s are"} missing a generation reading (shown grey): ${gaps.takeLast(3).reversed().joinToString(", ") { name(it) }}" +
        "${if (more > 0) " and $more earlier gap${if (more == 1) "" else "s"}" else ""}. That does not mean zero."
}

fun ForecastDay.localDate(): LocalDate = LocalDate.parse(date)

/** Up to three fly names suited to the current water (same order of preference as the other apps). */
fun DamFeed.flyPicks(st: GenStatus): Pair<String, String>? {
    val fr = flyReport
    fr?.hotFly?.let { hot ->
        val d = hot.date?.let { " · " + LocalDate.parse(it).format(DateTimeFormatter.ofPattern("MMM d", Locale.US)) } ?: ""
        val main = hot.name?.let { n -> hot.size?.takeIf { it.isNotBlank() }?.let { "$n #$it" } ?: n } ?: hot.title
        val names = listOfNotNull(main) + hot.also.take(2)
        return ((hot.label ?: "Hot fly").uppercase() + d) to names.joinToString(" · ")
    }
    val low = lowWater(st) ?: return null // no suggestion when we can't tell what the water is doing
    val names = ((if (low) fr?.lowWater else fr?.generation) ?: emptyList()).take(3).map { it.name }
    if (names.isNotEmpty()) return (if (low) "FLIES TO TRY · LOW WATER" else "FLIES TO TRY · GENERATION") to names.joinToString(" · ")
    val fl = flies.take(3).map { it.name }
    return if (fl.isNotEmpty()) "FLIES TO TRY" to fl.joinToString(" · ") else null
}

/** Hourly rows from the feed. */
data class HourRow(val start: OffsetDateTime, val gen: Double?, val turbine: Double?, val spill: Double?, val release: Double?, val lake: Double?, val tail: Double?)

fun DamFeed.hours(): List<HourRow> = hourly?.rows?.mapNotNull { r ->
    runCatching {
        fun d(i: Int) = r.getOrNull(i)?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toDoubleOrNull() }
        HourRow(OffsetDateTime.parse((r[0] as kotlinx.serialization.json.JsonPrimitive).content), d(1), d(2), d(3), d(4), d(5), d(6))
    }.getOrNull()
} ?: emptyList()

/** The last 48 hours, with hours the feed doesn't have kept as gaps, so 40 readings are never "the last 48 hours". The Corps posts
 *  an hour or two late, so they end at the newest reading, until that is late itself: then they end at the last full hour, and the
 *  hours since that reading are gaps too. Same rule as `lastHours` on the web and `last48` in the Apple apps. */
fun DamFeed.last48(now: Instant = Clock.now()): List<HourRow> {
    val got = hours().takeLast(48)
    var end = got.lastOrNull()?.start ?: return emptyList()
    if (now.toEpochMilli() - end.toInstant().toEpochMilli() > (60 + FeedCheck.LATE_MIN) * 60_000L) {
        end = now.truncatedTo(ChronoUnit.HOURS).minus(1, ChronoUnit.HOURS).atOffset(end.offset)
    }
    val byHour = got.associateBy { it.start.toInstant() }
    return List(48) { i -> end.minusHours(47L - i).let { byHour[it.toInstant()] ?: HourRow(it, null, null, null, null, null, null) } }
}

fun fmt(v: Double?, digits: Int = 0): String =
    if (v == null || v.isNaN()) "–" else String.format(Locale.US, "%,.${digits}f", v)

fun pct(p: Double?): String = if (p == null) "–" else "${(p * 100).roundToInt()}%"

fun ago(iso: String?): String {
    if (iso == null) return ""
    val t = runCatching { OffsetDateTime.parse(iso).toInstant() }.getOrNull() ?: return ""
    val m = ((Clock.now().toEpochMilli() - t.toEpochMilli()) / 60_000).coerceAtLeast(0)
    return when { m < 1 -> "just now"; m < 60 -> "$m min ago"; m < 48 * 60 -> "${m / 60} hr ago"; else -> "${m / 1440} days ago" }
}

fun DamFeed.usace(): List<UsaceDay> = runCatching { FeedRepository.json.decodeFromJsonElement(kotlinx.serialization.builtins.ListSerializer(UsaceDay.serializer()), usaceReleaseForecast!!) }.getOrDefault(emptyList())
    .filter { !forecastAge(generatedAt).gone && it.date >= Clock.today().toString() }
fun DamFeed.rain(): List<RainDay> = runCatching { FeedRepository.json.decodeFromJsonElement(kotlinx.serialization.builtins.ListSerializer(RainDay.serializer()), rainForecast!!) }.getOrDefault(emptyList())
    .filter { !forecastAge(generatedAt).gone && it.date >= Clock.today().toString() }
fun DamFeed.meta(): ForecastMeta = runCatching { FeedRepository.json.decodeFromJsonElement(ForecastMeta.serializer(), forecastMeta!!) }.getOrDefault(ForecastMeta())

fun timeLabel(iso: String?): String {
    if (iso == null) return "–"
    val t = runCatching { OffsetDateTime.parse(iso).atZoneSameInstant(CENTRAL) }.getOrNull() ?: return "–"
    return t.format(DateTimeFormatter.ofPattern("MMM d, h:mm a", Locale.US))
}

fun c2f(c: Double?): Double? = c?.let { it * 9 / 5 + 32 }

/** A saved spot remembers the water at that moment, so only a reading that is still current is saved with it. */
fun DamFeed.currentForPin(): Current? = current?.takeIf { genStatus() !in setOf(GenStatus.UNKNOWN, GenStatus.DELAYED) }
