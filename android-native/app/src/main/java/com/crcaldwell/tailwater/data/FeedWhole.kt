package com.crcaldwell.tailwater.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.time.LocalDate

/**
 * Whether a downloaded file may replace the saved copy. This looks at the file as it arrived, before [FeedCheck] cleans it
 * for display: a damaged file can often still be shown, but it is never good enough to save.
 *
 * The rule: everything backend/collect.py always writes must be there and have the right shape. A reading may be null,
 * because that is how the collector says "unknown". A reading that is missing, negative or not a number is damage. Every kind
 * of file must also say when it was published, or nothing could tell an old copy from a new one, and hold as many parts as were written.
 */
object FeedWhole {
    val DAMS = setOf("greers_ferry", "bull_shoals", "norfork", "beaver")
    val WATERS = setOf("ouachita", "spring_river")

    /** [path] is the feed path ("maps/norfork.json"). [rivers] are the rivers the list of rivers must name. A kind of file
     *  this doesn't know is never whole, so a new one can't be saved unchecked. */
    fun check(path: String, e: JsonElement, rivers: Set<String> = DAMS + WATERS): Boolean = (e as? JsonObject)?.time("generated_at") == true && sealed(e) &&
        ("river" in e || !path.startsWith("weather/")) && complete(path, e, rivers)

    /** How many named values and list entries [e] holds at every depth. backend/seal.py writes this number as `parts`. */
    private fun size(e: JsonElement): Int = when (e) {
        is JsonObject -> e.entries.sumOf { (k, v) -> if (k == "parts") 0 else 1 + size(v) }
        is JsonArray -> e.sumOf { 1 + size(it) }
        else -> 0
    }
    /** Whether nothing was lost: a file, or its fishing rules, holds exactly as many parts as it says. */
    private fun sealed(o: JsonObject) = o["parts"].num() == size(o).toDouble()

    /** Every part is there and sound. A copy saved by an earlier version of the app can be complete and still have no time and
     *  no number of parts. */
    fun complete(path: String, e: JsonElement, rivers: Set<String> = DAMS + WATERS): Boolean {
        val f = e as? JsonObject ?: return false
        if ("parts" in f && !sealed(f)) return false
        val id = path.substringAfterLast('/').removeSuffix(".json")
        return when (path.substringBefore('/', "")) {
            "" -> when {
                id == "index" -> index(f, rivers)
                id.endsWith("_history") -> history(f, id.removeSuffix("_history"))
                else -> dam(f, id)
            }
            "maps" -> map(f, id)
            "weather" -> ours(path, f) && weather(f)
            "water_temp" -> f.text("river") == id && f.list("sites") { s -> s.text("usgs") != null && s.text("name") != null && normals(s["normal_by_doy"]) }
            "gauges" -> f.text("site") == id &&
                (f["series"] as? JsonObject).let { s -> !s.isNullOrEmpty() && s.values.all { l -> l is JsonArray && l.isNotEmpty() && l.all { pair(it) } } }
            "fishing" -> fishingId(f) == id && rules(f["regulations"])
            "local" -> f.text("river") == id && (f["emergency"] as? JsonObject)?.text("call_first") != null && texts((f["safety"] as? JsonObject)?.get("tips"))
            "hatches" -> f.text("river") == id && f.list("hatches") { h -> h.text("name") != null && (h["months"] as? JsonArray)?.all { it.num() != null } == true }
            "guides" -> f.text("dam_id") == id && f.list("entries") { it.text("name") != null }
            else -> false
        }
    }

    /** Whether a file is for the river or gauge in its name. One that isn't, or that isn't an object, is no answer at all. */
    fun ours(path: String, e: JsonElement?): Boolean {
        val f = e as? JsonObject ?: return false
        val id = path.substringAfterLast('/').removeSuffix(".json")
        return when (path.substringBefore('/', "")) {
            "" -> when { id in DAMS -> fishingId(f) == id; id.endsWith("_history") -> f.text("dam") == id.removeSuffix("_history"); else -> true }
            "maps" -> f.text("id") == id
            "gauges" -> f.text("site") == id
            "fishing" -> fishingId(f) == id
            "guides" -> f.text("dam_id") == id
            "local", "hatches", "water_temp" -> f.text("river") == id
            "weather" -> "river" !in f || f.text("river") == id // older weather files don't name it
            else -> true
        }
    }

    /** The river a file of readings or fishing rules is for. */
    fun fishingId(f: JsonObject): String? = ((f["dam"] ?: f["water"]) as? JsonObject)?.text("id")

    private fun JsonElement?.num(): Double? =
        (this as? JsonPrimitive)?.takeIf { !it.isString && it !is JsonNull && it.booleanOrNull == null }?.content?.toDoubleOrNull()?.takeIf { it.isFinite() }
    private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun JsonObject.text(k: String) = this[k].str()?.takeIf { it.isNotBlank() }
    private fun JsonObject.time(k: String) = FeedCheck.time(this[k].str()) != null
    private fun JsonObject.day(k: String) = runCatching { LocalDate.parse(this[k].str()) }.isSuccess
    private fun JsonObject.above0(k: String) = (this[k].num() ?: 0.0) > 0

    /** Written, and either null or accepted by [ok]. A key that isn't there is not the same as null. */
    private fun JsonObject.nullOr(k: String, ok: (JsonElement) -> Boolean) = this[k].let { it != null && (it is JsonNull || ok(it)) }
    /** As [nullOr], for the few fields that a feed from before R1 doesn't have. */
    private fun JsonObject.absentOr(k: String, ok: (JsonElement) -> Boolean) = this[k].let { it == null || it is JsonNull || ok(it) }
    private fun number(e: JsonElement) = e.num() != null
    private fun atLeast0(e: JsonElement) = (e.num() ?: -1.0) >= 0
    private fun chance(e: JsonElement) = (e.num() ?: -1.0) in 0.0..1.0
    private fun isTime(e: JsonElement) = FeedCheck.time(e.str()) != null

    /** A list with something in it, of objects that all pass. */
    private fun JsonObject.list(k: String, ok: (JsonObject) -> Boolean) = (this[k] as? JsonArray).let { l -> !l.isNullOrEmpty() && l.all { it is JsonObject && ok(it) } }
    /** 24 clock hours, each null or accepted by [ok]. */
    private fun JsonObject.hours(k: String, ok: (JsonElement) -> Boolean) = (this[k] as? JsonArray).let { l -> l?.size == 24 && l.all { it is JsonNull || ok(it) } }
    private fun pair(e: JsonElement?) = e is JsonArray && e.size >= 2 && e.all { number(it) }

    private val COLUMNS = listOf("hour_start", "gen_mwh", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "tailwater_ft")

    /** One river's readings, schedule, odds and history. The lists of days and hours may be empty, because the collector
     *  writes that when a source gives it nothing, but every entry in them has to be sound. */
    private fun dam(f: JsonObject, id: String): Boolean {
        val dam = f["dam"] as? JsonObject ?: return false
        val now = f["current"] as? JsonObject ?: return false // the collector always writes it, with nulls inside when nothing is known
        val days = f["schedule"] as? JsonArray ?: return false
        val odds = f["forecast"] as? JsonArray ?: return false
        val hourly = f["hourly"] as? JsonObject ?: return false
        val rows = hourly["rows"] as? JsonArray ?: return false
        val checked = FeedCheck.check(f, id) ?: return false // another river
        return listOf("id", "name", "river").all { dam.text(it) != null } && listOf("units", "unit_mw", "unit_cfs").all { dam.above0(it) } &&
            now.nullOr("hour_start", ::isTime) && now.nullOr("lake_at", ::isTime) && now.nullOr("lake_vs_top_conservation_ft", ::number) &&
            listOf("gen_mwh", "units_equiv", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "tailwater_ft").all { now.nullOr(it, ::atLeast0) } &&
            now.absentOr("release_source") { it.str() in listOf("reported", "calculated") } &&
            days.all { d -> d is JsonObject && d.day("date") && d.hours("scheduled_mw", ::atLeast0) && d.hours("actual_mwh", ::number) && d.absentOr("fetched_at", ::isTime) && d.absentOr("checked_at", ::isTime) } &&
            odds.all { d -> d is JsonObject && d.day("date") && d.nullOr("p_generate", ::chance) && d.hours("hourly_p", ::chance) && (d["likely_units"] == null || d.hours("likely_units", ::atLeast0)) } &&
            (hourly["columns"] as? JsonArray)?.map { it.str() } == COLUMNS &&
            // One odd value from the Corps would stay in the 30 days of history for 30 days, so a negative one here is shown as
            // unknown and does not stop every update until it is gone.
            rows.all { r -> r is JsonArray && r.size == COLUMNS.size && isTime(r[0]) && r.drop(1).all { it is JsonNull || number(it) } } &&
            f.nullOr("regulations", ::rules) && listOf("fly_report", "river_report", "research").all { k -> f.nullOr(k) { it is JsonObject } } &&
            f["flies"] is JsonArray && f.nullOr("rain_forecast") { l -> l is JsonArray && l.all { it is JsonObject } } &&
            runCatching { FeedRepository.json.decodeFromJsonElement(DamFeed.serializer(), checked) }.isSuccess
    }

    private fun index(f: JsonObject, rivers: Set<String>): Boolean {
        val named = { it: JsonObject -> it.text("id") != null && it.text("name") != null }
        val ids = listOf("dams", "trout_waters").flatMap { k -> (f[k] as? JsonArray).orEmpty().mapNotNull { (it as? JsonObject)?.text("id") } }
        return f.list("dams") { named(it) && it.text("river") != null } && (f["trout_waters"] as? JsonArray)?.all { it is JsonObject && named(it) } == true &&
            ids.containsAll(rivers) && ids.size == ids.toSet().size
    }

    /** backend/collect.py publishes a map only with more than 10 river points and at least one place on it. The closed water and
     *  special-regulation areas are part of it: a map that lost them would show closed water as open. Every dam has both (the 100
     *  yards below it are always closed); a river without any says so with an empty list. */
    private fun map(f: JsonObject, id: String): Boolean =
        f.text("id") == id && f.text("river") != null && pair(f["dam"]) && listOf("bbox", "mapBbox").all { k -> (f[k] as? JsonArray).let { b -> b?.size == 4 && b.all { number(it) } } } &&
            (f["riverLine"] as? JsonArray).let { l -> l != null && l.size > 10 && l.all { pair(it) } } &&
            listOf("lake", "lakeOutline").all { k -> (f[k] as? JsonArray)?.all { l -> l is JsonArray && l.all { pair(it) } } == true } &&
            listOf("areas", "closures").all { k -> (f[k] as? JsonArray).let { l -> l != null && (l.isNotEmpty() || id !in DAMS) && l.all { it is JsonObject && area(it) } } } &&
            f.list("points") { it.text("name") != null && pair(it["coord"]) } &&
            (f["gauges"] == null || (f["gauges"] as? JsonArray)?.all { it is JsonObject && it.text("usgs") != null } == true)

    private fun weather(f: JsonObject): Boolean {
        val period = { p: JsonObject -> p.time("startTime") && p.nullOr("temperature", ::number) && p["shortForecast"].str() != null }
        return f.nullOr("station") { it is JsonObject } && f.list("hourly", period) && f.list("daily", period) &&
            f.nullOr("observation") { o -> o is JsonObject && (o["temperature"] == null || o.nullOr("temperature") { t -> t is JsonObject && t.nullOr("value", ::number) }) }
    }

    /** Normal water temperature: one entry for each day of the year, or null for a gauge without enough years. */
    private fun normals(e: JsonElement?) = e is JsonNull || (e is JsonArray && e.size >= 365 && e.all { d -> d is JsonNull || (d is JsonArray && d.size >= 3 && d.all { number(it) }) })

    private fun history(f: JsonObject, id: String): Boolean =
        f.text("dam") == id && (f["rows"] as? JsonArray).let { l -> !l.isNullOrEmpty() && l.all { r -> r is JsonArray && r.size == 3 && runCatching { LocalDate.parse(r[0].str()) }.isSuccess && r.drop(1).all { it is JsonNull || number(it) } } }

    /** A stretch of river with its own rule: what it is, where it runs, its line on the map, and its dates if it has any. */
    private fun area(a: JsonObject) = a.text("name") != null && a.text("kind") != null && a["fromMile"].num() != null && a["toMile"].num() != null &&
        (a["line"] as? JsonArray).let { l -> l != null && l.size > 1 && l.all { pair(it) } } &&
        a.absentOr("season") { s -> s is JsonArray && s.size == 2 && s.all { it.str()?.matches(Regex("\\d\\d-\\d\\d")) == true } }

    private fun texts(e: JsonElement?) = e is JsonArray && e.isNotEmpty() && e.all { !it.str().isNullOrBlank() }

    /** A river's fishing rules: all that was written, with a summary, and sections that each have a name and at least one rule. */
    fun rules(e: JsonElement?) = e is JsonObject && sealed(e) && e.text("summary") != null && e.list("sections") { it.text("name") != null && texts(it["rules"]) }
}
