package com.crcaldwell.tailwater.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The river map: what to draw, and where each name fits. The same rules as the web app's rivermap.js, in the same order,
 * so every version shows the same map (RiverChartTest compares the two). Change both together.
 *
 *  1. Symbols and names keep their size while you zoom; only the ground under them grows. Zooming in makes room.
 *  2. Everything is placed in order of importance. Whatever would touch something already placed waits until you zoom in.
 */
object RiverChart {
    const val MILE = 1609.344
    private const val CLOSE = 350.0

    data class P(val x: Double, val y: Double)
    data class Box(val x0: Double, val y0: Double, val x1: Double, val y1: Double)
    /** Middle of the screen in metres, and screen points per metre. */
    data class View(val x: Double, val y: Double, val s: Double)

    /** Smallest map scale (points per mile) at which a kind of place appears, its order of importance, and its radius. */
    data class Kind(val from: Double, val rank: Int, val r: Double)
    val KINDS = mapOf(
        "ramp" to Kind(0.0, 1, 11.0), "youth" to Kind(0.0, 2, 11.0), "walkin" to Kind(11.0, 3, 11.0), "dock" to Kind(22.0, 4, 10.0),
        "lodge" to Kind(22.0, 5, 10.0), "shoal" to Kind(22.0, 6, 6.0), "landmark" to Kind(45.0, 7, 4.0), "dam" to Kind(0.0, 0, 10.0),
    )

    enum class Font(val size: Double, val weight: Int, val serif: Boolean = false, val italic: Boolean = false) {
        PLACE(13.0, 600), MINOR(12.0, 500), DAM(14.0, 700), TOWN(14.0, 700, serif = true), CREEK(12.5, 500, true, true),
        RIVER(15.0, 600, true, true), LAKE(15.0, 600, true, true), AREA(12.0, 700), SHIELD(10.5, 700),
    }

    data class Place(val i: Int, val name: String, val type: String, val mile: Double?, val json: JsonObject, val at: P?) {
        val isMouth get() = type == "landmark" && name.endsWith(" mouth")
        /** The other dams along a river (Carpenter, Remmel) are landmarks in the feed; the map gives them the dam symbol. */
        val shown get() = if (type == "landmark" && name.endsWith(" Dam")) "dam" else type
    }
    data class Area(val name: String, val kind: String, val fromMile: Double, val toMile: Double, val json: JsonObject, val pts: List<P>) {
        val season get() = seasonOf(json)
    }
    data class Creek(val name: String, val mile: Double?, val miles: Double?, val side: String?, val pts: List<P>, val point: Place?)
    data class LabelSpot(val at: P, val room: Double)
    data class Lake(val name: String, val rings: List<List<P>>, val label: List<LabelSpot>)
    data class Road(val no: String, val kind: String, val lines: List<List<P>>)
    data class Town(val name: String, val off: Double, val at: P)
    data class Section(val name: String, val from: Double, val to: Double)

    class Scene(
        val lon0: Double, val lat0: Double, val riverName: String, val damLabel: String, val riverMiles: Double?,
        val river: List<P>, val banks: List<List<List<P>>>, val wide: List<List<P>>, val width: Double, val lakes: List<Lake>,
        val creeks: List<Creek>, val roads: List<Road>, val lanes: List<List<P>>, val towns: List<Town>, val areas: List<Area>,
        val dam: P?, val places: List<Place>, val points: List<Place>, val sections: List<Section>, val source: String?,
    ) {
        // Mouths with no creek line to tap still get a dot.
        val orphanMouths = points.filter { q -> q.isMouth && creeks.none { it.point?.i == q.i } }.map { it.i }.toSet()
        private val kx = 111320 * cos(lat0 * PI / 180)
        fun w(lon: Double, lat: Double) = P((lon - lon0) * kx, (lat0 - lat) * KY)
        fun lonLat(p: P) = (lon0 + p.x / kx) to (lat0 - p.y / KY)
    }
    private const val KY = 110540.0

    private fun num(e: JsonElement?) = (e as? JsonPrimitive)?.content?.toDoubleOrNull()
    private fun pair(e: JsonElement?): Pair<Double, Double>? { val a = e as? JsonArray ?: return null; return (num(a.getOrNull(0)) ?: return null) to (num(a.getOrNull(1)) ?: return null) }

    /** [m] = feed map (places, regulation areas), [g] = assets/rivers/<id>.json (setting). Works without [g], only plainer. */
    fun scene(m: JsonObject, g: JsonObject?): Scene? {
        val b = m.a("mapBbox").ifEmpty { m.a("bbox") }.mapNotNull { num(it) }
        if (b.size < 4) return null
        val lon0 = (b[0] + b[2]) / 2; val lat0 = (b[1] + b[3]) / 2
        val kx = 111320 * cos(lat0 * PI / 180)
        fun w(c: Pair<Double, Double>) = P((c.first - lon0) * kx, (lat0 - c.second) * KY)
        fun raw(e: JsonElement?) = e.arr().mapNotNull { pair(it) }.map { w(it) }
        fun line(e: JsonElement?): List<P> {
            var x = 0.0; var y = 0.0; val a = e.arr(); val out = ArrayList<P>(a.size / 2)
            for (i in 0 until a.size - 1 step 2) { x += num(a[i]) ?: 0.0; y += num(a[i + 1]) ?: 0.0; out += w(x / 1e5 to y / 1e5) }
            return out
        }
        val river = if (g != null) line(g["river"]) else raw(m["riverLine"])
        val places = m.a("points").objs().mapIndexed { i, p -> Place(i, p.s("name") ?: "", p.s("type") ?: "landmark", p.d("mile"), p, pair(p["coord"])?.let { w(it) }) }
        val main = m.s("damLabel") ?: "${m.s("name") ?: ""} Dam"
        // A creek with rules of its own (Dry Run Creek) is listed as the place to fish, and a tap on its line opens that entry.
        fun mouth(name: String) = places.firstOrNull { it.name == "$name mouth" } ?: places.firstOrNull { it.type == "youth" && it.name.startsWith(name) }
        val creeks = if (g != null) g.a("creeks").objs().map { c -> val n = c.s("name") ?: ""; Creek(n, c.d("mile"), c.d("miles"), c.s("side"), line(c["line"]), mouth(n)) }
            else m.o("creeks")?.map { (n, l) -> Creek(n, null, null, null, raw(l), mouth(n)) } ?: emptyList()
        return Scene(
            lon0, lat0, m.s("river") ?: "River", main, m.d("riverMiles"), river,
            g?.a("banks")?.map { r -> r.arr().map { line(it) } } ?: emptyList(), g?.a("wide")?.map { line(it) } ?: emptyList(), g?.d("width") ?: 60.0,
            if (g != null) g.a("lakes").objs().map { l -> Lake(l.s("name") ?: "", l.a("rings").map { line(it) }, l.a("label").mapNotNull { s -> pair(s)?.let { LabelSpot(w(it), num(s.arr().getOrNull(2)) ?: 0.0) } }) }
            else m.a("lake").map { Lake("", listOf(raw(it)), emptyList()) },
            creeks.filter { it.pts.isNotEmpty() },
            g?.a("roads")?.objs()?.map { r -> Road(r.s("no") ?: "", r.s("kind") ?: "", r.a("lines").map { line(it) }) } ?: emptyList(),
            g?.a("lanes")?.map { line(it) } ?: emptyList(),
            g?.a("towns")?.objs()?.mapNotNull { t -> pair(t["at"])?.let { Town(t.s("name") ?: "", t.d("off") ?: 0.0, w(it)) } } ?: emptyList(),
            (m.a("closures").objs().map { it to true } + m.a("areas").objs().map { it to false }).map { (it, shut) -> Area(it.s("name")?.ifEmpty { null } ?: if (shut) "Closed water" else "Special rules", if (shut) "closed" else it.s("kind") ?: "cr", it.d("fromMile") ?: 0.0, it.d("toMile") ?: 0.0, it, along(river, raw(it["line"]))) },
            pair(m["dam"])?.let { w(it) }, places, places.filter { it.at != null && !(it.shown == "dam" && it.name == main) },
            g?.a("sections")?.objs()?.map { Section(it.s("name") ?: "", it.d("from") ?: 0.0, it.d("to") ?: 0.0) } ?: emptyList(), g?.s("source"),
        )
    }

    private class Near(val d: Double, val i: Int, val t: Double)
    private fun nearestOn(line: List<P>, p: P): Near {
        var best = Near(Double.POSITIVE_INFINITY, 0, 0.0)
        for (i in 0 until line.size - 1) {
            val a = line[i]; val dx = line[i + 1].x - a.x; val dy = line[i + 1].y - a.y; val l2 = dx * dx + dy * dy
            val t = if (l2 != 0.0) (((p.x - a.x) * dx + (p.y - a.y) * dy) / l2).coerceIn(0.0, 1.0) else 0.0
            val d = hypot(a.x + t * dx - p.x, a.y + t * dy - p.y)
            if (d < best.d) best = Near(d, i, t)
        }
        return best
    }
    private fun pointOn(l: List<P>, n: Near) = P(l[n.i].x + (l[n.i + 1].x - l[n.i].x) * n.t, l[n.i].y + (l[n.i + 1].y - l[n.i].y) * n.t)

    /** The stretch of the detailed river between the two ends the feed gives for a regulation area. */
    private fun along(river: List<P>, part: List<P>): List<P> {
        if (river.size < 2 || part.size < 2) return part
        var a = nearestOn(river, part.first()); var b = nearestOn(river, part.last())
        if (a.d > 400 || b.d > 400) return part   // not on this river: draw exactly what the feed says
        if (a.i > b.i || (a.i == b.i && a.t > b.t)) { val c = a; a = b; b = c }
        return listOf(pointOn(river, a)) + river.subList(a.i + 1, b.i + 1) + pointOn(river, b)
    }

    /** River line between two river miles (for the "Dam to Cotter" buttons), measured the way the feed counts miles. */
    fun stretch(scene: Scene, from: Double, to: Double): List<P> {
        val l = scene.river; val cum = DoubleArray(l.size)
        for (i in 1 until l.size) cum[i] = cum[i - 1] + hypot(l[i].x - l[i - 1].x, l[i].y - l[i - 1].y)
        val k = (scene.riverMiles ?: (cum.last() / MILE)) / cum.last()
        return l.filterIndexed { i, _ -> cum[i] * k >= from - 0.05 && cum[i] * k <= to + 0.05 }
    }

    fun fit(pts: List<P>, w: Double, h: Double, pad: Double = 46.0): View {
        if (pts.isEmpty()) return View(0.0, 0.0, 0.01)
        val x0 = pts.minOf { it.x }; val x1 = pts.maxOf { it.x }; val y0 = pts.minOf { it.y }; val y1 = pts.maxOf { it.y }
        val px = min(pad, w * .14); val py = min(pad, h * .14)
        fun view(r: Double): View { val s = min((w - r - 2 * px) / max(x1 - x0, 400.0), (h - 2 * py) / max(y1 - y0, 400.0)); return View((x0 + x1) / 2 + r / 2 / s, (y0 + y1) / 2, s) }
        // The map's buttons stand down the right side. When they would cover part of it (Norfork Dam), it is drawn beside them instead.
        val v = view(0.0)
        return if (pts.any { (it.x - v.x) * v.s + w / 2 > w - BUTTONS_W - 12 && (it.y - v.y) * v.s + h / 2 < BUTTONS_H }) view(BUTTONS_W - px / 2) else v
    }
    /** The room the map's buttons take in its upper right corner. */
    const val BUTTONS_W = 58.0
    const val BUTTONS_H = 292.0

    // ---------- seasons ----------
    /** Today as "MM-DD" on the river, in Central time, wherever the reader is. */
    fun riverDay(now: java.time.Instant = java.time.Instant.now()): String = java.time.format.DateTimeFormatter.ofPattern("MM-dd", java.util.Locale.US).format(now.atZone(java.time.ZoneId.of("America/Chicago")))
    private val DAYS = intArrayOf(31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
    private fun isDay(d: String) = Regex("[0-9]{2}-[0-9]{2}").matches(d) && d.drop(3).toInt() in 1..(DAYS.getOrNull(d.take(2).toInt() - 1) ?: 0)
    /** Dates that can't be read count as none, so the rule shows all year instead of vanishing. */
    fun seasonOf(a: JsonObject): Pair<String, String>? { val l = a.a("season").mapNotNull { (it as? JsonPrimitive)?.content }; return if (l.size == 2 && a.a("season").size == 2 && l.all { isDay(it) }) l[0] to l[1] else null }
    /** The feed gives dates for this rule, but they can't be read. */
    fun undated(a: Area) = a.season == null && "season" in a.json
    /** Water closed for a season, today: it is announced above the map, since from far out its band is only a speck. */
    fun closedNow(scene: Scene, day: String) = scene.areas.filter { it.kind == "closed" && (undated(it) || (it.season != null && inSeason(it.season, day))) }
    /** Is this place's coordinate our own reading off the river line, rather than a published one? */
    fun estimated(p: Place) = p.json["approx"]?.toString() == "true" || p.json["fromMile"]?.toString() == "true"
    /** "35.51110, -91.99590", the way phones, GPS units and map searches take it. */
    fun gps(lon: Double, lat: Double): String = String.format(java.util.Locale.US, "%.5f, %.5f", lat, lon)
    /** Milliseconds until the date changes on the river. Never more than an hour, so a clock change in between can't make it late. */
    fun untilMidnight(now: java.time.Instant): Long {
        val at = now.atZone(java.time.ZoneId.of("America/Chicago"))
        return java.time.Duration.between(now, at.toLocalDate().plusDays(1).atStartOfDay(at.zone)).toMillis().coerceIn(1L, 3_600_000L)
    }
    /** Is this area's rule in force on that day? Both dates count, and a season may run past New Year. No season = all year. */
    fun inSeason(season: Pair<String, String>?, day: String): Boolean {
        val (from, to) = season ?: return true
        return if (from <= to) day >= from && day <= to else day >= from || day <= to
    }
    /** Areas that share water with this one in another season. */
    fun otherSeasons(scene: Scene, a: Area) = scene.areas.filter { o -> o !== a && o.season != null && a.season != null && o.fromMile < a.toMile - 0.05 && o.toMile > a.fromMile + 0.05 }
    /** Areas in force that day that begin where this one ends, or overlap it: a tap near the line between them must lead to both. */
    fun nextTo(scene: Scene, a: Area, day: String): List<Area> {
        val other = otherSeasons(scene, a)
        return scene.areas.filter { o -> o !== a && "toMile" in o.json && "toMile" in a.json && inSeason(o.season, day) && o !in other && o.fromMile <= a.toMile + 0.05 && o.toMile >= a.fromMile - 0.05 }
    }
    /** The bands to draw that day: where two seasons share the water, only the one in force. */
    fun areasOn(scene: Scene, day: String) = scene.areas.filter { a -> inSeason(a.season, day) || otherSeasons(scene, a).none { inSeason(it.season, day) } }

    // ---------- placing symbols and names ----------
    private fun hits(a: Box, b: Box) = a.x0 < b.x1 && a.x1 > b.x0 && a.y0 < b.y1 && a.y1 > b.y0
    private fun around(x: Double, y: Double, r: Double) = Box(x - r, y - r, x + r, y + r)
    private val DATES = Regex("^(.*\\S)\\s*(\\((?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) .*\\))$")

    /** Two balanced lines for a long name, as on a printed map. Dates in a regulation area's name always show, on their
     *  own line: the same water can be open, catch-and-release or closed. */
    fun wrap(name: String, max: Int = 17): List<String> {
        DATES.find(name)?.let { return wrap(it.groupValues[1], max) + it.groupValues[2] }
        if (name.length <= max) return listOf(name)
        var worst = Int.MAX_VALUE; var at = -1; var i = name.indexOf(' ')
        while (i > 0) { val w = max(i, name.length - i - 1); if (w < worst) { worst = w; at = i }; i = name.indexOf(' ', i + 1) }
        return if (at < 0) listOf(name) else listOf(name.substring(0, at), name.substring(at + 1))
    }

    /** Evenly spaced screen points along a line, only where it is on (or just off) the screen. */
    private fun sample(pts: List<P>, v: View, w: Double, h: Double, step: Double, out: MutableList<P> = ArrayList()): MutableList<P> {
        var prev: P? = null; var carry = 0.0
        for (p in pts) {
            val q = P((p.x - v.x) * v.s + w / 2, (p.y - v.y) * v.s + h / 2)
            val o = prev
            if (o != null) {
                val len = hypot(q.x - o.x, q.y - o.y)
                if (max(o.x, q.x) < -20 || min(o.x, q.x) > w + 20 || max(o.y, q.y) < -20 || min(o.y, q.y) > h + 20) carry = 0.0
                else {
                    var d = step - carry
                    while (d <= len) { out += P(o.x + ((q.x - o.x) * d) / len, o.y + ((q.y - o.y) * d) / len); d += step }
                    carry = len - (d - step)
                }
            }
            prev = q
        }
        return out
    }

    data class Marker(val kind: String, val x: Double, val y: Double, val r: Double, val place: Place? = null, val sel: Boolean = false)
    /** [box] for a level name (x is its left, right or middle by [anchor]); [angle] in radians for one written along the water. */
    data class Label(
        val lines: List<String>, val font: Font, val x: Double, val y: Double, val anchor: String = "middle", val lh: Double = 0.0,
        val leader: DoubleArray? = null, val box: Box? = null, val angle: Double? = null,
        val place: Place? = null, val creek: String? = null, val area: String? = null, val areaKind: String? = null, val sel: Boolean = false,
    )
    data class Shield(val x: Double, val y: Double, val w: Double, val no: String, val us: Boolean)
    data class TownDot(val x: Double, val y: Double, val name: String)
    data class Selected(val point: String? = null, val creek: String? = null, val area: String? = null)
    class Layout(val markers: List<Marker>, val labels: List<Label>, val shields: List<Shield>, val towns: List<TownDot>, val hidden: Int, val ppm: Double, val half: Double, val areas: List<Area>)

    private class Tag(val place: Place? = null, val creek: String? = null, val area: String? = null, val areaKind: String? = null, val sel: Boolean = false)

    /** Decide what shows at this view, in screen points (dp). [measure] gives a text's width; [keepClear] holds boxes used by buttons. */
    fun layout(scene: Scene, view: View, w: Double, h: Double, selected: Selected = Selected(), keepClear: List<Box> = emptyList(), day: String = riverDay(), measure: (String, Font) -> Double): Layout {
        fun sx(p: P) = (p.x - view.x) * view.s + w / 2
        fun sy(p: P) = (p.y - view.y) * view.s + h / 2
        val ppm = view.s * MILE; val areas = areasOn(scene, day)
        val taken = ArrayList(keepClear); val markers = ArrayList<Marker>(); val labels = ArrayList<Label>()
        val shields = ArrayList<Shield>(); val towns = ArrayList<TownDot>()
        fun on(x: Double, y: Double, m: Double = 0.0) = x > -m && x < w + m && y > -m && y < h + m
        val small = if (ppm < 11) 0.65 else if (ppm < 20) 0.8 else 1.0
        val far = ppm >= 11   // on a phone showing 90 miles, only the names that sit right beside their symbol
        val half = max(2.5, (scene.width * view.s) / 2)

        // 1. Symbols. The dam first, then by kind; one that would sit on a more important one waits for a closer look.
        scene.dam?.let { val x = sx(it); val y = sy(it); if (on(x, y, 10.0)) { markers += Marker("dam", x, y, 10.0); taken += around(x, y, 10.0) } }
        var hidden = 0
        class Q(val p: Place, val k: Kind, val sel: Boolean)
        val inOrder = scene.points.filter { !it.isMouth || it.i in scene.orphanMouths }.map { Q(it, KINDS[it.shown] ?: KINDS["landmark"]!!, it.name == selected.point) }
            .sortedWith(compareByDescending<Q> { it.sel }.thenBy { it.k.rank }.thenBy { it.p.mile ?: 0.0 })
        for (q in inOrder) {
            var x = sx(q.p.at!!); var y = sy(q.p.at)
            if (!on(x, y, 4.0)) continue
            val r = if (q.sel) 20.0 else q.k.r * small
            fun clash(px: Double, py: Double) = markers.any { hypot(it.x - px, it.y - py) < (it.r + r) * 0.8 }
            if (!q.sel && ppm < q.k.from) { hidden++; continue }
            if (!q.sel && clash(x, y)) {
                // Two places at one spot (Wallace Bluff and Parker Bend Access): close in, the second steps aside.
                val step = if (ppm < CLOSE) null else listOf(1 to 0, -1 to 0, 0 to 1, 0 to -1, 1 to 1, -1 to -1).map { (dx, dy) -> P(x + dx * (r + 12), y + dy * (r + 12)) }.firstOrNull { !clash(it.x, it.y) }
                if (step == null) { hidden++; continue }
                x = step.x; y = step.y
            }
            markers += Marker(q.p.shown, x, y, r, q.p, q.sel); taken += around(x, y, r)
        }
        for (t in scene.towns) {
            val x = sx(t.at); val y = sy(t.at)
            if (!on(x, y) || (ppm < 20 && t.off > 8) || markers.any { hypot(it.x - x, it.y - y) < it.r + 4 }) continue
            towns += TownDot(x, y, t.name); taken += around(x, y, 4.0)
        }

        // 2. The river itself: names stay off it, unless it is so wide on screen that they can sit in it.
        val line = ArrayList<Box>()
        if (half <= 14) sample(scene.river, view, w, h, 7.0).forEach { line += around(it.x, it.y, half + 1) }
        for (a in areas) sample(a.pts, view, w, h, 7.0).forEach { line += around(it.x, it.y, half + 5) }
        fun free(b: Box): Boolean {
            if (!(b.x0 >= 4 && b.y0 >= 4 && b.x1 <= w - 4 && b.y1 <= h - 4) || taken.any { hits(b, it) }) return false
            val c = Box(b.x0 + 1, b.y0 + 2, b.x1 - 1, b.y1 - 2)
            if (line.any { hits(c, it) }) return false
            // From far out, names also keep a little air between them.
            val air = Box(b.x0 - 5, b.y0 - 6, b.x1 + 5, b.y1 + 6)
            return far || labels.none { l -> l.box != null && hits(air, l.box) }
        }

        /** A name beside its symbol: right, left, corners, above, below; then further out with a thin leader. */
        fun name(text: String, x: Double, y: Double, r: Double, font: Font, tag: Tag = Tag(), force: Boolean = false, leaders: Boolean = far, avoid: List<Box> = emptyList(), search: Double = 0.0): Boolean {
            val lines = wrap(text); val lh = font.size * 1.12
            val tw = lines.maxOf { measure(it, font) } + 2; val th = lh * lines.size
            // The thin leader from symbol to name, as small boxes: it may cross the river, never another name or symbol.
            fun string(b: Box): List<Box> {
                val ex = max(b.x0, min(x, b.x1)); val ey = max(b.y0, min(y, b.y1)); val d = hypot(ex - x, ey - y); val out = ArrayList<Box>()
                var t = r * 1.42 + 2
                while (t < d - 1) { out += around(x + ((ex - x) * t) / d, y + ((ey - y) * t) / d, 1.0); t += 4 }
                return out
            }
            fun put(b: Box, anchor: String, lead: Boolean): Boolean {
                if (lead) taken += string(b)
                taken += Box(b.x0 - 3, b.y0 - 1, b.x1 + 3, b.y1 + 1)
                val ex = max(b.x0, min(x, b.x1)); val ey = max(b.y0, min(y, b.y1)); val d = hypot(ex - x, ey - y).let { if (it == 0.0) 1.0 else it }
                labels += Label(lines, font, if (anchor == "start") b.x0 else if (anchor == "end") b.x1 else (b.x0 + b.x1) / 2, b.y0, anchor, lh,
                    if (lead) doubleArrayOf(x + ((ex - x) * r) / d, y + ((ey - y) * r) / d, ex, ey) else null, b, null, tag.place, tag.creek, tag.area, tag.areaKind, tag.sel)
                return true
            }
            val tries = listOf(r + 4 to false) + if (leaders || force) listOf(r + 18 to true, r + 32 to true, r + 50 to true) else emptyList()
            var worst: Triple<Box, String, Boolean>? = null
            for ((g, lead) in tries) {
                val c = g * 0.72
                val spots = listOf(
                    Triple(x + g, y - th / 2, "start"), Triple(x - g - tw, y - th / 2, "end"), Triple(x + c, y - c - th, "start"), Triple(x + c, y + c, "start"),
                    Triple(x - c - tw, y - c - th, "end"), Triple(x - c - tw, y + c, "end"), Triple(x - tw / 2, y - g - th, "middle"), Triple(x - tw / 2, y + g, "middle"),
                )
                for ((bx, by, anchor) in spots) {
                    val b = Box(bx, by, bx + tw, by + th)
                    if (free(b) && (!lead || string(b).none { s -> taken.any { hits(s, it) } }) && string(b).none { s -> avoid.any { hits(s, it) } }) return put(b, anchor, lead)
                    if (force && worst == null && b.x0 >= 2 && b.y0 >= 2 && b.x1 <= w - 2 && b.y1 <= h - 2) worst = Triple(b, anchor, lead)
                }
            }
            // Too tight beside it: the nearest open ground within [search], still tied to it by its leader.
            if (search > 0) {
                val open = ArrayList<Pair<Double, Box>>(); var dx = -search - tw
                while (dx <= search) {
                    var dy = -search - th
                    while (dy <= search) {
                        val b = Box(x + dx, y + dy, x + dx + tw, y + dy + th)
                        val d = hypot(max(max(b.x0 - x, 0.0), x - b.x1), max(max(b.y0 - y, 0.0), y - b.y1))
                        if (d > r && d <= search && free(b)) open += d to b
                        dy += 9
                    }
                    dx += 9
                }
                for ((_, b) in open.sortedBy { it.first }) {
                    val s = string(b)
                    if (s.none { o -> taken.any { hits(o, it) } || avoid.any { hits(o, it) } }) return put(b, if (b.x1 < x) "end" else if (b.x0 > x) "start" else "middle", true)
                }
            }
            return worst?.let { put(it.first, it.second, it.third) } ?: false
        }

        /** A name written along a creek or the river, on the straightest stretch that has room. */
        fun follow(text: String, pts: List<P>, font: Font, gap: Double, tag: Tag, count: Int, first: Int): Boolean {
            val tw = measure(text, font) + 4; val q = sample(pts, view, w, h, 6.0)
            for (n in 0 until count) {
                val i = Math.round((first + n * 30) / 6.0).toInt(); val j = i + Math.round(tw / 6).toInt()
                if (j >= q.size) break
                val a = q[i]; val b = q[j]; val len = hypot(b.x - a.x, b.y - a.y)
                if (len < tw * 0.9) continue                        // the line doubles back here, or left the screen
                val nx = -(b.y - a.y) / len; val ny = (b.x - a.x) / len
                var lo = 0.0; var hi = 0.0
                for (k in i..j) { val e = (q[k].x - a.x) * nx + (q[k].y - a.y) * ny; lo = min(lo, e); hi = max(hi, e) }
                if (hi - lo > 13) continue
                for (side in listOf(-1, 1)) {
                    val o = if (side < 0) lo - gap - font.size / 2 else hi + gap + font.size / 2
                    val cx = (a.x + b.x) / 2 + nx * o; val cy = (a.y + b.y) / 2 + ny * o; val ux = (b.x - a.x) / len; val uy = (b.y - a.y) / len
                    val boxes = ArrayList<Box>(); var k = -tw / 2
                    while (k <= tw / 2 + 1) { boxes += around(cx + ux * k, cy + uy * k, font.size * 0.52); k += tw / ceil(tw / font.size) }
                    if (!boxes.all { free(it) }) continue
                    taken += boxes
                    var angle = atan2(uy, ux); if (angle > PI / 2) angle -= PI; if (angle < -PI / 2) angle += PI
                    labels += Label(listOf(text), font, cx, cy, angle = angle, creek = tag.creek, sel = tag.sel)
                    return true
                }
            }
            return false
        }

        // 3. Names, most important first.
        fun label(mk: Marker, force: Boolean = false) { val p = mk.place ?: return; name(p.name, mk.x, mk.y, mk.r, if (mk.kind in MINOR) Font.MINOR else Font.PLACE, Tag(place = p, sel = mk.sel), force) }
        val chosen = markers.firstOrNull { it.sel }; chosen?.let { label(it, force = true) }
        markers.firstOrNull { it.kind == "dam" && it.place == null }?.let { name(scene.damLabel, it.x, it.y, it.r, Font.DAM, force = chosen == null) }
        // Regulation areas are named before any access point, so a colored band is not left unexplained.
        fun nameArea(a: Area, search: Double): Boolean {
            if (ppm < 30 || a.pts.isEmpty() || (a.toMile - a.fromMile) * ppm < 12) return true   // the 100 yards below a dam are named close in; until then a tap names them
            // Its leader never crosses another area's band: red "catch-and-release" must not seem to name the orange water.
            val others = ArrayList<Box>(); areas.forEach { o -> if (o !== a) sample(o.pts, view, w, h, 7.0).forEach { others += around(it.x, it.y, half + 5) } }
            // The middle of the band first, then other spots along it, until the name fits.
            for (f in listOf(0.5, 0.35, 0.65, 0.2, 0.8, 0.1, 0.9)) {
                val p = a.pts[((a.pts.size - 1) * f).toInt()]; val x = sx(p); val y = sy(p)
                if (on(x, y) && name(a.name, x, y, half + 5, Font.AREA, Tag(area = a.name, areaKind = a.kind), avoid = others, search = search)) return true
            }
            return false
        }
        // Closed water first: of all the names here it is the one that must not be missing.
        areas.filter { it.kind == "closed" }.forEach { nameArea(it, 150.0) }
        areas.filter { it.kind != "closed" && !nameArea(it, 0.0) }.forEach { nameArea(it, 150.0) }
        // "Wildcat Shoals" right beside "Wildcat Shoals Access" says the same thing twice: the shoal keeps its symbol, and its name waits until closer in.
        fun twice(k: Marker) = ppm < CLOSE && (k.kind == "shoal" || k.kind == "landmark") && markers.any { o -> o !== k && o.place != null && o.place.name.startsWith(k.place!!.name.removeSuffix("s")) && hypot(o.x - k.x, o.y - k.y) < 60 }
        val picked = markers.filter { it.place != null && !it.sel && !twice(it) }
        // Youth water before ramps: its name is a rule, not only a place.
        picked.filter { it.kind == "youth" }.forEach { label(it) }
        picked.filter { it.kind == "dam" || it.kind == "ramp" }.forEach { label(it) }
        /** On a line too crooked to write along, the name goes level beside it. */
        fun beside(text: String, pts: List<P>, font: Font, tag: Tag, from: Int) {
            val q = sample(pts, view, w, h, 16.0); var i = from
            while (i < q.size && i < from + 40) { if (name(text, q[i].x, q[i].y, 1.0, font, tag, leaders = false)) return; i += 3 }
        }
        var written = 0
        for (at in listOf(60, 1000, 2000)) if (follow(scene.riverName, scene.river, Font.RIVER, half + 3, Tag(), 26, at)) written++
        if (written == 0) beside(scene.riverName, scene.river, Font.RIVER, Tag(), 8)
        for (t in towns) name(t.name, t.x, t.y, 3.0, Font.TOWN, leaders = false)
        for (l in scene.lakes) {
            if (l.name.isEmpty()) continue
            val tw = measure(l.name, Font.LAKE)
            for (s in l.label) {
                val x = sx(s.at); val y = sy(s.at); val b = Box(x - tw / 2, y - 9, x + tw / 2, y + 9)
                if (s.room * view.s < 2.5 || !free(b)) continue
                taken += b; labels += Label(listOf(l.name), Font.LAKE, x, y, angle = 0.0); break
            }
        }
        val creeks = scene.creeks.sortedWith(compareByDescending<Creek> { it.name == selected.creek }.thenByDescending { it.miles ?: 99.0 })
        fun creekNames(list: List<Creek>) = list.forEach { c ->
            val tag = Tag(creek = c.name, sel = c.name == selected.creek)
            if (!follow(c.name, c.pts, Font.CREEK, 2.0, tag, 14, 12) && (tag.sel || (c.miles ?: 99.0) >= 10)) beside(c.name, c.pts, Font.CREEK, tag, 3)
        }
        creekNames(creeks.filter { it.name == selected.creek || (it.miles ?: 99.0) >= 10 })
        picked.filter { it.kind == "walkin" }.forEach { label(it) }
        val most = max(4, Math.round((w * h) / 45000).toInt())
        for (r in scene.roads) {
            if (shields.size >= most) break
            val done = ArrayList<P>()
            for (p in r.lines.flatMap { sample(it, view, w, h, 24.0) }) {
                val wd = max(20.0, measure(r.no, Font.SHIELD) + 11); val b = Box(p.x - wd / 2 - 3, p.y - 11, p.x + wd / 2 + 3, p.y + 11)
                if (done.any { hypot(it.x - p.x, it.y - p.y) < 260 } || !free(b)) continue
                done += p; taken += b; shields += Shield(p.x, p.y, wd, r.no, r.kind == "us")
            }
        }
        picked.filter { it.kind == "dock" || it.kind == "lodge" || it.kind == "shoal" }.forEach { label(it) }
        if (ppm >= 11) creekNames(creeks.filter { it.name != selected.creek && (it.miles ?: 99.0) < 10 })
        picked.filter { it.kind == "landmark" }.forEach { label(it) }
        return Layout(markers, labels, shields, towns, hidden, ppm, half, areas)
    }
    private val MINOR = setOf("landmark", "shoal", "dock", "lodge")

    // ---------- what a tap means ----------
    /** The place, creek or regulation area under a tap: symbols first, then written names, then the lines themselves. */
    fun hit(scene: Scene, view: View, w: Double, h: Double, lay: Layout, x: Double, y: Double): Selected? {
        var best: Marker? = null; var bd = 24.0
        for (k in lay.markers) { val d = hypot(k.x - x, k.y - y); if (k.place != null && d < bd) { bd = d; best = k } }
        val place = best?.place?.let { Selected(point = it.name) }
        if (place != null && bd < 14) return place
        for (l in lay.labels) {
            val b = l.box
            if (b != null) {
                if (x > b.x0 - 3 && x < b.x1 + 3 && y > b.y0 - 4 && y < b.y1 + 4) {
                    l.place?.let { return Selected(point = it.name) }; l.area?.let { return Selected(area = it) }; l.creek?.let { return Selected(creek = it) }
                }
            } else if (l.creek != null && hypot(l.x - x, l.y - y) < 40) {
                val a = l.angle ?: 0.0
                if (abs(-sin(a) * (x - l.x) + cos(a) * (y - l.y)) < 12) return Selected(creek = l.creek)
            }
        }
        if (place != null) return place
        val p = P((x - w / 2) / view.s + view.x, (y - h / 2) / view.s + view.y)
        // The nearest band; where two are about as near, the stricter one: closed all year, closed for a season, then the rest.
        val bands = lay.areas.filter { it.pts.size > 1 }.map { it to nearestOn(it.pts, p).d * view.s }.filter { it.second < max(13.0, lay.half + 5) }
        if (bands.isNotEmpty()) {
            val closest = bands.minOf { it.second }
            return Selected(area = bands.filter { it.second <= closest + 6 }.minWith(compareBy({ if (it.first.kind != "closed") 2 else if (it.first.season != null) 1 else 0 }, { it.second })).first.name)
        }
        var near: String? = null; var nd = 13.0
        for (c in scene.creeks) { val d = nearestOn(c.pts, p).d * view.s; if (d < nd) { nd = d; near = c.name } }
        return near?.let { Selected(creek = it) }
    }

    // ---------- what the card says ----------
    /** Public access just above and below a river mile, for a place, a creek mouth or a regulation area. */
    fun nearestAccess(scene: Scene, mile: Double?, not: String? = null): Pair<Place?, Place?> {
        if (mile == null) return null to null
        val list = scene.places.filter { (it.type == "ramp" || it.type == "walkin") && it.mile != null && it.name != not }.sortedBy { it.mile }
        return list.lastOrNull { it.mile!! <= mile } to list.firstOrNull { it.mile!! > mile }
    }
    class At(val area: Area, val edge: Boolean, val now: Boolean)
    /** Regulation areas at a river mile, those in force that day first. Miles are approximate, so a place close to either end is `edge`, never plainly in or out. */
    fun areasAt(scene: Scene, mile: Double?, day: String = riverDay()): List<At> = if (mile == null) emptyList() else scene.areas
        .filter { mile >= it.fromMile - 0.25 && mile <= it.toMile + 0.25 }
        .map { At(it, mile < it.fromMile + 0.1 || mile > it.toMile - 0.1, inSeason(it.season, day)) }.sortedByDescending { it.now }
}
