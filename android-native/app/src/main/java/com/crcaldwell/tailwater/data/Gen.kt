package com.crcaldwell.tailwater.data

import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max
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

/** The next stretch of generation, or why there is none to name. [noData] = days ahead nobody has told us about;
 *  [partial] = days with some hours missing; [odds] = the likeliest day we only have odds for. */
data class NextGen(
    val date: LocalDate? = null, val start: Int = 0, val end: Int = 0, val scheduled: Boolean = false,
    val units: Int? = null, val p: Double? = null,
    val low: Boolean = false, val odds: Pair<LocalDate, Double>? = null,
    val noData: List<LocalDate> = emptyList(), val partial: List<LocalDate> = emptyList(),
)

fun DamFeed.scheduleFor(date: LocalDate): ScheduleDay? = schedule.firstOrNull { it.date == date.toString() }
fun DamFeed.forecastFor(date: LocalDate): ForecastDay? = forecast.firstOrNull { it.date == date.toString() }

/** Next stretch of generation: SWPA's schedule when posted, otherwise our forecast (web: nextGeneration). */
fun DamFeed.nextGeneration(threshold: Double = 0.5): NextGen {
    val today = Clock.today()
    val noData = mutableListOf<LocalDate>()
    val partial = mutableListOf<LocalDate>()
    var odds: Pair<LocalDate, Double>? = null
    var low = false
    for (off in 0 until 7) {
        val date = today.plusDays(off.toLong())
        val first = if (off == 0) Clock.hour() else 0
        val cells = dayHours(date, threshold)
        val ahead = cells.drop(first)
        if (ahead.all { it.unknown }) { noData += date; continue }
        if (ahead.any { it.unknown }) partial += date
        if (ahead.any { it.low }) low = true
        val s = (first until 24).firstOrNull { cells[it].on }
        if (s == null) {
            if (ahead.any { it.chance }) {
                // Today's daily chance includes hours already gone, so today only the hours left count.
                val day = if (off > 0) forecastFor(date)?.pGenerate ?: 0.0 else 0.0
                val p = max(day, ahead.maxOf { if (it.chance) it.p ?: 0.0 else 0.0 })
                if (p >= 0.2 && (odds == null || p > odds.second)) odds = date to p // 20% = "Possible generation" in the outlook
            }
            continue
        }
        var e = s
        while (e + 1 < 24 && cells[e + 1].on && cells[e + 1].scheduled == cells[s].scheduled) e++
        val run = cells.subList(s, e + 1)
        return NextGen(date, s, e, run[0].scheduled, units = run.maxOf { it.units ?: 0 }.takeIf { it > 0 },
            p = if (run[0].scheduled) null else run.mapNotNull { it.p }.maxOrNull(), noData = noData, partial = partial)
    }
    return NextGen(low = low, odds = odds, noData = noData, partial = partial)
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

/** Text for nextGeneration(). "None planned" is only said when every hour of the 7 days has a schedule or a forecast. */
fun windowSummary(w: NextGen): String {
    val days = { a: List<LocalDate> -> a.joinToString(", ") { dayLabel(it) } }
    if (w.date == null) {
        w.odds?.let { return "Hours not known · ${pct(it.second)} chance of generation ${dayLabel(it.first)}" }
        if (w.noData.size == 7) return "Schedule unavailable · forecast unavailable"
        val gaps = listOfNotNull(w.noData.takeIf { it.isNotEmpty() }?.let { "no schedule or forecast for ${days(it)}" }, w.partial.takeIf { it.isNotEmpty() }?.let { "incomplete schedule or forecast for ${days(it)}" })
        if (gaps.isNotEmpty()) return "Unknown · ${gaps.joinToString(" · ")}"
        return if (w.low) "Only low output (under half a unit) scheduled in the next 7 days" else "None planned or likely in the next 7 days"
    }
    val running = w.scheduled && w.date == Clock.today() && w.start <= Clock.hour()
    val base = if (running) "Scheduled until ${hourLabel(w.end + 1)}" else "${dayLabel(w.date)} ${hourLabel(w.start)}–${hourLabel(w.end + 1)}"
    val gap = (if (w.noData.isNotEmpty()) " · no data for ${days(w.noData)}" else "") + (if (w.partial.isNotEmpty()) " · some hours missing for ${days(w.partial)}" else "")
    return when {
        w.scheduled -> base + (w.units?.let { " · ${units(it)}" } ?: "") + gap
        w.units != null -> "$base · likely ${units(w.units)}$gap"
        else -> base + (w.p?.let { " (${pct(it)})" } ?: "") + gap
    }
}

const val UNKNOWN_NOTE = "Current water conditions cannot be verified."

/** "4:00 PM", "noon", or "Dec 21, 4:00 PM" when it wasn't today. */
fun clock(t: Instant): String {
    val d = t.atZone(CENTRAL)
    val at = if (d.minute != 0 || d.hour % 12 != 0) d.format(DateTimeFormatter.ofPattern("h:mm a", Locale.US)) else if (d.hour == 0) "midnight" else "noon"
    return if (d.toLocalDate() == Clock.today()) at else "${d.format(DateTimeFormatter.ofPattern("MMM d", Locale.US))}, $at"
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
    GenStatus.DUE, GenStatus.SOON -> "No generation in the last hour observed."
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

/** What the two-day strip can't show as bars: missing hours, and hours we only have odds for. */
fun DamFeed.stripNotes(): List<String> {
    val cells = twoDayCells()
    val days = listOf("today" to cells.take(24), "tomorrow" to cells.drop(24))
    val none = days.filter { (_, c) -> c.all { it.unknown } }.map { it.first }
    val some = days.filter { (_, c) -> c.any { it.unknown } && !c.all { it.unknown } }.map { it.first }
    return buildList {
        if (none.isNotEmpty()) add("Schedule and forecast unavailable for ${none.joinToString(" or ")}.")
        if (some.isNotEmpty()) add("Some hours of the schedule or forecast are missing for ${some.joinToString(" or ")}.")
        days.forEach { (name, c) ->
            val ahead = if (name == "today") c.drop(Clock.hour()) else c
            if (ahead.any { it.chance }) add("Only the odds are known for $name: up to ${pct(ahead.mapNotNull { it.p }.max())} in ${if (name == "today") "any remaining" else "any"} hour.")
        }
    }
}

/** Clock hours as separate stretches: [6,7,16,17] is "6am–8am, 4pm–6pm". The gaps are never swallowed. */
fun stretches(hrs: List<Int>): String {
    val runs = mutableListOf<Pair<Int, Int>>()
    hrs.forEach { h -> if (runs.lastOrNull()?.second == h) runs[runs.size - 1] = runs.last().first to h + 1 else runs += h to h + 1 }
    return runs.joinToString(", ") { "${hourLabel(it.first)}–${hourLabel(it.second)}" }
}

/** One line for a forecast day (web: outlookLine). The posted schedule outranks our forecast, and a missing summary
 *  field never turns the hourly units into "no generation". */
fun DamFeed.outlookLine(d: ForecastDay): String {
    val cells = dayHours(d.localDate())
    fun say(list: List<Int>) = list.max().let { n -> if (n == 0) "" else " ${if (list.any { it != n }) "up to " else ""}${units(n)}" }
    val run = (0..23).filter { cells[it].scheduled && cells[it].on }
    if (run.isNotEmpty()) return "Scheduled${say(run.map { cells[it].units ?: 0 })}, ${stretches(run)}"
    if (cells.any { it.low }) return "Low output scheduled"
    val on = d.likelyUnits.indices.filter { (d.likelyUnits[it] ?: 0.0) > 0 }
    if (on.isNotEmpty()) return "Likely${say(on.map { d.likelyUnits[it]!!.roundToInt() })}, ${stretches(on)}"
    if (d.likelyUnits.count { it != null } == 24) return "Likely no generation"
    val day = d.pGenerate ?: return "Forecast unavailable"
    val p = max(day, d.hourlyP.maxOfOrNull { it ?: 0.0 } ?: 0.0)
    if (p < 0.2 && d.hourlyP.count { it != null } < 24) return "Low chance, but hourly forecast is incomplete"
    return if (p >= 0.5) "Generation likely" else if (p >= 0.2) "Possible generation" else "Likely calm"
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
fun DamFeed.rain(): List<RainDay> = runCatching { FeedRepository.json.decodeFromJsonElement(kotlinx.serialization.builtins.ListSerializer(RainDay.serializer()), rainForecast!!) }.getOrDefault(emptyList())
fun DamFeed.meta(): ForecastMeta = runCatching { FeedRepository.json.decodeFromJsonElement(ForecastMeta.serializer(), forecastMeta!!) }.getOrDefault(ForecastMeta())

fun timeLabel(iso: String?): String {
    if (iso == null) return "–"
    val t = runCatching { OffsetDateTime.parse(iso).atZoneSameInstant(CENTRAL) }.getOrNull() ?: return "–"
    return t.format(DateTimeFormatter.ofPattern("MMM d, h:mm a", Locale.US))
}

fun c2f(c: Double?): Double? = c?.let { it * 9 / 5 + 32 }

/** A saved spot remembers the water at that moment, so only a reading that is still current is saved with it. */
fun DamFeed.currentForPin(): Current? = current?.takeIf { genStatus() !in setOf(GenStatus.UNKNOWN, GenStatus.DELAYED) }
