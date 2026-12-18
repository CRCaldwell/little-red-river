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

/** Generation logic, ported line for line from the web app (gen.js), which was ported from the Apple apps. */

val CENTRAL: ZoneId = ZoneId.of("America/Chicago")

/** Clock seam so screenshot tests can freeze time at the feed's timestamp. */
object Clock {
    @Volatile var now: () -> Instant = { Instant.now() }
    fun central(): ZonedDateTime = now().atZone(CENTRAL)
    fun today(): LocalDate = central().toLocalDate()
    fun hour(): Int = central().hour
}

enum class GenStatus(val text: String, val short: String) {
    ON("Generating", "Generating"),
    MINIMUM("Minimum flow only", "Min flow"),
    SOON("Generation later today", "Later today"),
    OFF("Not generating", "Off"),
}

data class NextGen(
    val date: LocalDate, val start: Int, val end: Int, val scheduled: Boolean,
    val units: Int? = null, val p: Double? = null,
)

fun DamFeed.isGenerating(): Boolean = (current?.genMwh ?: 0.0) > 0 || (current?.unitsEquiv ?: 0.0) > 0.05

private fun firstRun(on: List<Boolean>, start: Int): Pair<Int, Int>? {
    var s = -1
    for (i in start until on.size) if (on[i]) { s = i; break }
    if (s < 0) return null
    var e = s
    while (e + 1 < on.size && on[e + 1]) e++
    return s to e
}

fun DamFeed.scheduleFor(date: LocalDate): ScheduleDay? = schedule.firstOrNull { it.date == date.toString() }
fun DamFeed.forecastFor(date: LocalDate): ForecastDay? = forecast.firstOrNull { it.date == date.toString() }

/** Next stretch of generation: SWPA's schedule when posted, otherwise our forecast. */
fun DamFeed.nextGeneration(threshold: Double = 0.5): NextGen? {
    val today = Clock.today()
    val hour = Clock.hour()
    for (off in 0 until 7) {
        val date = today.plusDays(off.toLong())
        val first = if (off == 0) hour else 0
        val sched = scheduleFor(date)?.scheduledMw
        if (sched?.size == 24) {
            val half = dam.unitMw / 2
            val w = firstRun(sched.map { it >= half }, first)
            if (w != null) {
                val peak = sched.subList(w.first, w.second + 1).max()
                return NextGen(date, w.first, w.second, true, units = max(1, (peak / dam.unitMw).roundToInt()))
            }
            continue
        }
        val fc = forecastFor(date)
        val lu = fc?.likelyUnits
        if (lu?.size == 24) {
            val w = firstRun(lu.map { it > 0 }, first)
            if (w != null) {
                val p = fc.hourlyP?.takeIf { it.size == 24 }?.subList(w.first, w.second + 1)?.max()
                return NextGen(date, w.first, w.second, false, units = lu.subList(w.first, w.second + 1).max(), p = p)
            }
            continue
        }
        val hp = fc?.hourlyP
        if (hp?.size == 24) {
            val w = firstRun(hp.map { it >= threshold }, first)
            if (w != null) return NextGen(date, w.first, w.second, false, p = hp.subList(w.first, w.second + 1).max())
        }
    }
    return null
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

fun windowSummary(w: NextGen?): String {
    if (w == null) return "None planned or likely in the next 7 days"
    val running = w.scheduled && w.date == Clock.today() && w.start <= Clock.hour()
    val base = if (running) "Scheduled until ${hourLabel(w.end + 1)}" else "${dayLabel(w.date)} ${hourLabel(w.start)}–${hourLabel(w.end + 1)}"
    val u = w.units?.let { "$it unit${if (it == 1) "" else "s"}" } ?: ""
    return when {
        w.scheduled -> base + if (u.isNotEmpty()) " · $u" else ""
        w.units != null -> "$base · likely $u"
        else -> base + (w.p?.let { " (${(it * 100).roundToInt()}%)" } ?: "")
    }
}

/** on | minimum | soon | off, as on the Apple home screen. */
fun DamFeed.genStatus(): GenStatus {
    if (isGenerating()) return if ((current?.unitsEquiv ?: 1.0) < 0.5) GenStatus.MINIMUM else GenStatus.ON
    val w = nextGeneration()
    if (w != null && w.date == Clock.today()) return GenStatus.SOON
    return GenStatus.OFF
}

/** One hour in the two-day strip: units running, and whether that comes from SWPA's schedule or our forecast. */
data class HourCell(val units: Int, val scheduled: Boolean, val past: Boolean, val now: Boolean)

fun DamFeed.twoDayCells(): List<HourCell> {
    val today = Clock.today()
    val hour = Clock.hour()
    fun day(date: LocalDate): List<Pair<Int, Boolean>> {
        val s = scheduleFor(date)?.scheduledMw
        if (s?.size == 24) return s.map { mw -> (if (mw >= dam.unitMw / 2) max(1, (mw / dam.unitMw).roundToInt()) else 0) to true }
        val lu = forecastFor(date)?.likelyUnits
        if (lu?.size == 24) return lu.map { it to false }
        return List(24) { 0 to false }
    }
    return (day(today) + day(today.plusDays(1))).mapIndexed { i, (u, s) -> HourCell(u, s, i < hour, i == hour) }
}

/** Outlook line for one forecast day (web: outlookLine). */
fun ForecastDay.outlookLine(): String {
    val w = genWindow
    if (w != null && (unitHours ?: 0.0) > 0) return "Likely ${w.maxUnits} unit${if (w.maxUnits == 1) "" else "s"}, ${hourLabel(w.startHour)}–${hourLabel(w.endHour % 24)}"
    if (likelyUnits != null) return "Likely no generation"
    return when { pGenerate >= 0.5 -> "Generation likely"; pGenerate >= 0.2 -> "Possible generation"; else -> "Likely calm" }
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
    val low = st == GenStatus.OFF || st == GenStatus.MINIMUM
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
