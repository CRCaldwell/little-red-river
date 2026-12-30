package com.crcaldwell.tailwater.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.temporal.ChronoUnit
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.round

/**
 * The data check every feed goes through before any screen sees it: a port of docs/app/js/check.js, tested on the same
 * cases (src/test/resources/parity/cases.json). Rule: a value that is missing, malformed or impossible becomes null
 * ("unknown"). It never becomes zero, "off" or "calm".
 */
object FeedCheck {
    const val LATE_MIN = 180L // a reading more than 3 hours old is "delayed" (owner's decision, 12/22/2026)
    const val HALF_UNIT = 0.5

    private fun JsonElement?.num(): Double? =
        (this as? JsonPrimitive)?.takeIf { !it.isString && it !is JsonNull && it.booleanOrNull == null }?.content?.toDoubleOrNull()?.takeIf { it.isFinite() }
    private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun atLeast0(e: JsonElement?) = e.num()?.takeIf { it >= 0 }
    private fun above0(e: JsonElement?) = e.num()?.takeIf { it > 0 }
    private fun chance(e: JsonElement?) = e.num()?.takeIf { it in 0.0..1.0 }
    fun time(s: String?): Instant? = s?.let { runCatching { OffsetDateTime.parse(it).toInstant() }.getOrNull() }
    private fun day(e: JsonElement?): String? = e.str()?.takeIf { runCatching { LocalDate.parse(it) }.isSuccess }
    private fun js(v: Double?): JsonElement = if (v == null) JsonNull else JsonPrimitive(v)
    private fun js(v: String?): JsonElement = if (v == null) JsonNull else JsonPrimitive(v)

    /** Always 24 entries, one per clock hour. A list of any other length can't be matched to hours, so all are unknown. */
    private fun hours24(e: JsonElement?, ok: (JsonElement?) -> Double?): List<Double?> {
        val a = (e as? JsonArray)?.takeIf { it.size == 24 }
        return List(24) { h -> a?.let { ok(it[h]) } }
    }
    private fun arr(l: List<Double?>) = JsonArray(l.map { js(it) })

    data class Release(val cfs: Double?, val source: String?)

    /** Total release for one hour. Same rule as backend/release.py: turbine + spillway when no total is posted (both must
     *  be known), and a posted total more than 10% (at least 50 cfs) below its known parts is not used. */
    fun totalRelease(total: Double?, turbine: Double?, spill: Double?): Release {
        val parts = (turbine ?: 0.0) + (spill ?: 0.0)
        if (total != null && total >= parts - max(50.0, parts * 0.1)) return Release(total, "reported")
        if (turbine != null && spill != null) return Release(round(turbine + spill), "calculated")
        return Release(null, null)
    }

    private fun current(raw: JsonObject?, unitMw: Double?, latest: Instant): JsonObject {
        var gen = atLeast0(raw?.get("gen_mwh"))
        var units = atLeast0(raw?.get("units_equiv"))
        val turbine = atLeast0(raw?.get("turbine_cfs"))
        val spill = atLeast0(raw?.get("spill_cfs"))
        var release = atLeast0(raw?.get("release_cfs"))
        var source = raw?.get("release_source").str()?.takeIf { it == "reported" || it == "calculated" }
        // The Corps posts turbine flow before spillway flow, so a total without a spillway figure is only the turbine
        // part. A feed without `release_source` (before R1 Batch 2) counted a missing spillway as zero.
        if (release != null && spill == null && (source == "calculated" || (source == null && turbine != null && abs(release - turbine) <= 1))) release = null
        val total = totalRelease(release, turbine, spill)
        if (total.source != "reported") source = total.source // a feed that doesn't say where its total came from stays unlabelled
        release = total.cfs
        val start = raw?.get("hour_start").str()?.takeIf { s -> time(s)?.let { it <= latest } == true }
        // units_equiv is only MWh divided by one unit's size and rounded, so near zero it proves nothing without the MWh.
        val idle = units != null && units < 0.05
        if (gen == null && idle) units = null
        if (gen == 0.0 && units != null && !idle) { gen = null; units = null } // the two disagree
        if (gen != null && units == null && unitMw != null) units = round(gen / unitMw * 100) / 100
        return JsonObject((raw ?: emptyMap()) + mapOf(
            "hour_start" to js(start), "gen_mwh" to js(gen), "units_equiv" to js(units), "turbine_cfs" to js(turbine), "spill_cfs" to js(spill),
            "release_cfs" to js(release), "release_source" to js(source), "lake_ft" to js(above0(raw?.get("lake_ft"))),
            "tailwater_ft" to js(above0(raw?.get("tailwater_ft"))), "lake_vs_top_conservation_ft" to js(raw?.get("lake_vs_top_conservation_ft").num()),
        ))
    }

    /** When the lake and the tailwater level were measured, for [levels] to judge. The history says when each was last there, and
     *  a time in the feed itself counts too: the older of the two is believed. */
    private fun dateLevels(c: JsonObject, rows: JsonArray, latest: Instant): JsonObject {
        fun at(key: String, col: Int): JsonElement {
            val row = rows.lastOrNull { (it as JsonArray)[col].num() != null }?.let { time((it as JsonArray)[0].str()) }
            return js(listOfNotNull(row, time(c[key].str())).filter { it <= latest }.minOrNull()?.toString())
        }
        return JsonObject(c + mapOf("lake_at" to at("lake_at", 5), "tailwater_at" to at("tailwater_at", 6)))
    }

    /** Whether a whole file should take the place of the good copy [saved]: not when it was made earlier, as when a server in
     *  between hands out an old copy, and not when it doesn't say when it was made. A saved copy without a time comes from an
     *  earlier version of the app; a saved time in the future comes from a wrong clock. Neither holds anything back. */
    fun replaces(answer: JsonElement, saved: JsonElement?): Boolean = notOlder(answer, saved)

    /** The same for a screen that has nothing whole to show: a damaged file may still take the place of a damaged one that is
     *  [shown], but never of one that was made later, and never without saying when it was made. */
    fun notOlder(answer: JsonElement?, shown: JsonElement?): Boolean {
        val a = made(answer); val b = made(shown)
        return a != null && (b == null || a >= b || b > Clock.now().plusSeconds(300))
    }
    private fun made(e: JsonElement?) = time((e as? JsonObject)?.get("generated_at").str())

    /** Whether a gauge reading is too old, or too far ahead, to stand for the water now. */
    fun gaugeLate(t: Instant): Boolean = (Clock.now().toEpochMilli() - t.toEpochMilli()).let { it > LATE_MIN * 60_000L || it < -5 * 60_000L }

    /** Hour-by-hour history with every missing hour put back as a row of nulls. */
    private fun rows(raw: JsonElement?, latest: Instant): JsonArray {
        val at = sortedMapOf<Long, List<Double?>>()
        (raw as? JsonArray).orEmpty().forEach { e ->
            val r = e as? JsonArray ?: return@forEach
            val t = time(r.getOrNull(0).str())?.takeIf { it <= latest } ?: return@forEach
            val v = (1..4).map { atLeast0(r.getOrNull(it)) } + (5..6).map { above0(r.getOrNull(it)) }
            val hour = Math.floorDiv(t.epochSecond, 3600L)
            at[hour] = at[hour]?.let { old -> v.mapIndexed { i, x -> x ?: old[i] } } ?: v
        }
        if (at.isEmpty()) return JsonArray(emptyList())
        // An hour never says where its total came from. One that only repeats the turbine flow, with no spillway figure, is
        // no proof of the total. Two rows for the same hour can each hold half of it, so this looks at the finished hour.
        for ((h, v) in at) { // generation, turbine, spillway, total, lake, tailwater
            val turbine = v[1]; val total = v[3]
            if (total != null && turbine != null && v[2] == null && abs(total - turbine) <= 1) at[h] = v.mapIndexed { i, x -> if (i == 3) null else x }
        }
        val newest = at.lastKey()
        return JsonArray((max(at.firstKey(), newest - 45 * 24)..newest).map { h ->
            JsonArray(listOf(JsonPrimitive(Instant.ofEpochSecond(h * 3600).toString())) + (at[h] ?: List(6) { null }).map { js(it) })
        })
    }

    private fun JsonElement?.objects() = (this as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }

    /** A checked copy of one river's feed file, or null when the file isn't for the river that was asked for. */
    fun check(raw: JsonElement?, id: String? = null): JsonObject? {
        val f = raw as? JsonObject ?: return null
        val dam = f["dam"] as? JsonObject ?: return null
        if (id != null && dam["id"].str() != id) return null
        // The dam and river names must not contradict the ID. A feed that leaves one out is still accepted.
        for ((key, want) in IDENTITY[id].orEmpty()) if (dam[key].let { it != null && it !is JsonNull && it.str() != want }) return null
        val made = time(f["generated_at"].str())
        val latest = made?.plus(1, ChronoUnit.HOURS) ?: Instant.MAX // nothing can be measured after the feed was made
        val unitMw = above0(dam["unit_mw"])
        val hourly = f["hourly"] as? JsonObject
        val rows = rows(hourly?.get("rows"), latest)
        return JsonObject(f + mapOf(
            "generated_at" to js(f["generated_at"].str()),
            "dam" to JsonObject(dam + mapOf("units" to js(above0(dam["units"])), "unit_mw" to js(unitMw), "unit_cfs" to js(above0(dam["unit_cfs"])), "top_conservation_ft" to js(above0(dam["top_conservation_ft"])))),
            "current" to dateLevels(current(f["current"] as? JsonObject, unitMw, latest), rows, latest),
            "schedule" to JsonArray(f["schedule"].objects().filter { day(it["date"]) != null }.map { d ->
                val mw = hours24(d["scheduled_mw"], ::atLeast0)
                // When SWPA's page was last read successfully. A feed from before R1 Batch 3 only says when this version was first
                // seen. A check that is later than the feed itself never happened, so an earlier one counts instead.
                val checked = listOf("checked_at", "fetched_at").mapNotNull { time(d[it].str()) }.filter { it <= (made ?: Clock.now()) }.maxOrNull()
                JsonObject(d + mapOf("checked" to js(checked?.toString()), "scheduled_mw" to arr(mw), "scheduled_mwh" to js(if (mw.all { it != null }) mw.sumOf { it!! } else null), "actual_mwh" to arr(hours24(d["actual_mwh"], ::atLeast0))))
            }),
            "forecast" to JsonArray(f["forecast"].objects().filter { day(it["date"]) != null }.map { d ->
                JsonObject(d + mapOf("p_generate" to js(chance(d["p_generate"])), "hourly_p" to arr(hours24(d["hourly_p"], ::chance)),
                    "likely_units" to arr(hours24(d["likely_units"], ::atLeast0)), "expected_mwh" to js(atLeast0(d["expected_mwh"])), "basis" to js(d["basis"].str())))
            }),
            "rain_forecast" to JsonArray(f["rain_forecast"].objects().filter { it["rain_in"].num() != null && it["pop"].num() != null }),
            "hourly" to JsonObject(hourly.orEmpty() + ("rows" to rows)),
        ))
    }

    private val CORE = setOf("generated_at", "dam", "current", "schedule", "forecast", "hourly", "regulations")
    private val DAY = setOf("date", "scheduled_mw", "scheduled_mwh", "actual_mwh", "p_generate", "hourly_p", "likely_units", "expected_mwh", "checked", "basis")

    /** One river's feed file, checked. Throws when it isn't JSON or isn't that river. Damage in an optional part (flies,
     *  the forecast's summary) drops the optional parts, never the readings. */
    fun parse(text: String, id: String? = null): DamFeed {
        val f = check(FeedRepository.json.parseToJsonElement(text), id) ?: error("The feed returned the wrong river.")
        return runCatching { FeedRepository.json.decodeFromJsonElement(DamFeed.serializer(), f) }.getOrElse {
            val days = { k: String -> JsonArray(f[k].objects().map { d -> JsonObject(d.filterKeys { it in DAY }) }) }
            FeedRepository.json.decodeFromJsonElement(DamFeed.serializer(), JsonObject(f.filterKeys { it in CORE } + mapOf("schedule" to days("schedule"), "forecast" to days("forecast"))))
        }
    }

    /** As in backend/dams.json. */
    private val IDENTITY = mapOf(
        "greers_ferry" to mapOf("name" to "Greers Ferry", "river" to "Little Red River"),
        "bull_shoals" to mapOf("name" to "Bull Shoals", "river" to "White River"),
        "norfork" to mapOf("name" to "Norfork", "river" to "North Fork River"),
        "beaver" to mapOf("name" to "Beaver", "river" to "White River (Beaver tailwater)"),
    )
    val RIVERS = IDENTITY.map { (id, n) -> DamRef(id, n.getValue("name"), n.getValue("river")) }
}

enum class Reading { RUNNING, ZERO, UNKNOWN }

/** What the newest reading proves: running, a measured zero, or nothing. */
fun DamFeed.reading(): Reading {
    val c = current
    return when {
        c?.hourStart == null -> Reading.UNKNOWN
        (c.genMwh ?: 0.0) > 0 || (c.unitsEquiv ?: 0.0) > 0 -> Reading.RUNNING
        c.genMwh == 0.0 -> Reading.ZERO
        else -> Reading.UNKNOWN
    }
}

data class Observed(val end: Instant, val minutes: Long, val late: Boolean)

/** When the newest generation reading was measured. Null if there is none, or if it lies in this phone's future (then
 *  the clock or the stamp is wrong and no age can be trusted). */
fun DamFeed.observed(now: Instant = Clock.now()): Observed? {
    if (reading() == Reading.UNKNOWN) return null
    val end = FeedCheck.time(current?.hourStart)?.plus(1, ChronoUnit.HOURS) ?: return null
    val age = now.toEpochMilli() - end.toEpochMilli()
    return if (age < -5 * 60_000L) null else Observed(end, max(0, Math.floorDiv(age, 60_000L)), age > FeedCheck.LATE_MIN * 60_000L)
}

data class LastRelease(val end: Instant, val cfs: Double, val source: String?)

/** The newest hour with a believable total, for when the current hour has none yet. */
fun DamFeed.lastRelease(now: Instant = Clock.now()): LastRelease? {
    for (r in hours().asReversed()) {
        val end = r.start.toInstant().plus(1, ChronoUnit.HOURS)
        if (now.toEpochMilli() - end.toEpochMilli() > FeedCheck.LATE_MIN * 60_000L) return null
        val total = FeedCheck.totalRelease(r.release, r.turbine, r.spill)
        if (total.cfs != null && end <= now) return LastRelease(end, total.cfs, total.source)
    }
    return null
}

/** One status for every screen and the widget. None of them means the river is safe. */
enum class GenStatus(val text: String, val short: String) {
    ON("Generating", "Generating"),
    LOW("Generating at low output", "Low output"),
    RELEASE("No generation observed", "None observed"),
    DUE("Scheduled to be running now", "Scheduled now"),
    RAN("Scheduled since the last reading", "May have run"),
    SOON("Generation later today", "Later today"),
    OFF("No generation observed", "None observed"),
    DELAYED("Data delayed", "Unknown or delayed"),
    UNKNOWN("Generation status unknown", "Unknown or delayed"),
}

fun DamFeed.genStatus(): GenStatus {
    val o = observed() ?: return GenStatus.UNKNOWN
    if (o.late) return GenStatus.DELAYED
    val c = current!!
    if (reading() == Reading.RUNNING) return if (c.unitsEquiv != null && c.unitsEquiv < FeedCheck.HALF_UNIT) GenStatus.LOW else GenStatus.ON
    // A tenth of one unit: in the year to Dec 2026 the routine release with no generation never passed 207 cfs (Norfork).
    // It marks out a substantial release; staying under it does not make the river safe. Without a total, the known parts count.
    val flow = c.releaseCfs ?: ((c.turbineCfs ?: 0.0) + (c.spillCfs ?: 0.0))
    if (flow > (dam.unitCfs ?: 3000.0) * 0.1) return GenStatus.RELEASE
    val cells = dayHours(Clock.today())
    val hour = Clock.hour()
    if (cells[hour].on && cells[hour].scheduled) return GenStatus.DUE
    if (ranSince().isNotEmpty()) return GenStatus.RAN
    return if (cells.drop(hour).any { it.on }) GenStatus.SOON else GenStatus.OFF
}

/** The hours between the newest reading and this one that SWPA scheduled a run for. Nothing has been observed for them yet,
 *  so a zero from before them says nothing about the water now. */
fun DamFeed.ranSince(): List<HourCell> {
    val end = observed()?.end ?: return emptyList()
    val thisHour = Clock.now().truncatedTo(ChronoUnit.HOURS)
    return generateSequence(end) { it.plus(1, ChronoUnit.HOURS) }.takeWhile { it < thisHour }
        .map { it.atZone(CENTRAL) }.map { dayHours(it.toLocalDate())[it.hour] }.filter { it.on && it.scheduled }.toList()
}

/** Was this day's schedule read from SWPA in the last 3 hours? An older copy may have been changed since. A check that
 *  lies in this phone's future proves nothing (5 minutes are allowed for a slow clock, as for readings). */
fun ScheduleDay.verified(now: Instant = Clock.now()): Boolean {
    val age = now.toEpochMilli() - (FeedCheck.time(checked) ?: return false).toEpochMilli()
    return age >= -5 * 60_000L && age <= FeedCheck.LATE_MIN * 60_000L
}

/** One hour of a day. [units] is null when unknown; [scheduled] = SWPA's schedule; [old] = that schedule was not rechecked
 *  in the last 3 hours; [unknown] = nobody has told us; [chance] = only our forecast covers this hour, and it doesn't
 *  expect a run (a forecast is never "off"); [low] = scheduled under half a unit. */
data class HourCell(val on: Boolean, val low: Boolean, val units: Int?, val mw: Double?, val p: Double?, val scheduled: Boolean, val old: Boolean, val unknown: Boolean, val chance: Boolean)

/** SWPA's hours always win. An hour missing from a posted schedule can still be "likely on" from our forecast, but a
 *  forecast of "off" does not fill the hole: that hour stays unknown. */
fun DamFeed.dayHours(date: LocalDate, threshold: Double = 0.5): List<HourCell> {
    val s = scheduleFor(date)
    val fc = forecastFor(date)
    val posted = s?.scheduledMw.orEmpty().any { it != null }
    val old = posted && !s!!.verified()
    val unit = dam.unitMw
    return List(24) { h ->
        val mw = s?.scheduledMw?.getOrNull(h)
        val lu = fc?.likelyUnits?.getOrNull(h)
        val p = fc?.hourlyP?.getOrNull(h)
        if (mw != null) {
            // Without the size of one unit we can't tell a small run from a large one, so any output counts.
            val on = if (unit != null) mw >= unit * FeedCheck.HALF_UNIT else mw > 0
            HourCell(on, mw > 0 && !on, if (!on) 0 else unit?.let { max(1, Math.round(mw / it).toInt()) }, mw, p, scheduled = true, old = old, unknown = false, chance = false)
        } else {
            val likely = if (lu != null) lu > 0 else p != null && p >= threshold
            HourCell(likely, false, if (likely) lu?.let { Math.round(it).toInt() } else 0, null, p, scheduled = false, old = false,
                unknown = !likely && (posted || (lu == null && p == null)), chance = !likely && !posted && (lu != null || p != null))
        }
    }
}

/** Longest daylight run (5am to 8pm) with nothing on a verified SWPA schedule, where our forecast agrees: first and last
 *  hour, or null. A forecast alone never makes such a run. */
fun DamFeed.calmHours(date: LocalDate): Pair<Int, Int>? {
    val fc = forecastFor(date) ?: return null
    if (fc.hourlyP.count { it != null } < 24) return null // a missing hour is not a calm hour
    var best: Pair<Int, Int>? = null
    var start: Int? = null
    dayHours(date).forEachIndexed { h, c ->
        if (h !in 5..20) return@forEachIndexed
        if (c.scheduled && !c.old && c.mw == 0.0 && c.p!! < 0.15 && (fc.likelyUnits.getOrNull(h) ?: 0.0) <= 0) {
            val s = start ?: h.also { start = it }
            if (best == null || h - s > best!!.second - best!!.first) best = s to h
        } else start = null
    }
    return best?.takeIf { it.second - it.first >= 2 }
}
