package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.RiverChart
import kotlinx.serialization.json.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import kotlin.math.abs

/** The river map must show the same symbols, names and tap results as the web app's (parity/rivermap.mjs writes the cases). */
class RiverChartTest {
    private fun res(p: String) = Json.parseToJsonElement(javaClass.classLoader!!.getResource(p)!!.readText())
    private fun feed(id: String) = res("feed/maps/$id.json").jsonObject
    private fun setting(id: String) = Json.parseToJsonElement(File("src/main/assets/rivers/$id.json").readText()).jsonObject
    private fun JsonObject.strings(k: String) = getValue(k).jsonArray.map { it.jsonPrimitive.content }

    /** Same words, and numbers within 0.2 of a point (the two languages round the last digit differently). */
    private fun same(what: String, web: List<String>, mine: List<String>) {
        fun ok(a: String, b: String): Boolean {
            val x = a.split("|"); val y = b.split("|")
            return x.size == y.size && x.indices.all { i -> x[i] == y[i] || (x[i].toDoubleOrNull() ?: return@all false).let { v -> abs(v - (y[i].toDoubleOrNull() ?: return@all false)) < 0.2 } }
        }
        if (web.size == mine.size && web.indices.all { ok(web[it], mine[it]) }) return
        val i = (0 until maxOf(web.size, mine.size)).first { web.getOrNull(it) == null || mine.getOrNull(it) == null || !ok(web[it], mine[it]) }
        throw AssertionError("$what $i: web ${web.getOrNull(i)}, here ${mine.getOrNull(i)}")
    }

    @Test fun sameMapAsTheWeb() {
        val cases = res("parity/rivermap.json").jsonArray.map { it.jsonObject }
        assertTrue(cases.size > 60)
        val scenes = HashMap<String, RiverChart.Scene>()
        val wrong = cases.mapNotNull { c ->
            val id = c.getValue("id").jsonPrimitive.content; val full = c.getValue("setting").jsonPrimitive.boolean
            val w = c.getValue("W").jsonPrimitive.double; val h = c.getValue("H").jsonPrimitive.double; val day = c.getValue("day").jsonPrimitive.content
            runCatching {
                val s = scenes.getOrPut("$id$full") { RiverChart.scene(feed(id), if (full) setting(id) else null)!! }
                val v = c.getValue("view").jsonArray.map { it.jsonPrimitive.double }.let { RiverChart.View(it[0], it[1], it[2]) }
                val l = RiverChart.layout(s, v, w, h, RiverChart.Selected(point = c.getValue("selected").jsonPrimitive.contentOrNull), listOf(RiverChart.Box(w - 54, h - 150, w, h)), day) { t, f -> t.length * f.size * 0.52 }
                same("areas", c.strings("areas"), l.areas.map { it.name })
                same("markers", c.strings("markers"), l.markers.map { "${it.kind}|${it.place?.name ?: ""}|${it.x}|${it.y}|${it.r}" })
                same("labels", c.strings("labels"), l.labels.map { "${it.font.name.lowercase()}|${it.lines.joinToString("/")}|${it.anchor}|${it.x}|${it.y}|${if (it.leader != null) 1 else 0}" })
                same("shields", c.strings("shields"), l.shields.map { "${it.no}|${it.x}|${it.y}" })
                same("towns", c.strings("towns"), l.towns.map { it.name })
                assertEquals(c.getValue("hidden").jsonPrimitive.int, l.hidden)
                val taps = ArrayList<String>(); var x = 15.0
                while (x < w) { var y = 15.0; while (y < h) { val t = RiverChart.hit(s, v, w, h, l, x, y); taps += t?.point?.let { "p:$it" } ?: t?.area?.let { "a:$it" } ?: t?.creek?.let { "c:$it" } ?: "-"; y += 53 }; x += 61 }
                same("taps", c.strings("taps"), taps)
            }.exceptionOrNull()?.let { "$id setting=$full ${c["name"]} $w $day: ${it.message}" }
        }
        assertEquals("", wrong.joinToString("\n"))
    }

    @Test fun winterClosureFollowsTheCalendarOnTheRiver() {
        val s = RiverChart.scene(feed("bull_shoals"), setting("bull_shoals"))!!
        fun closed(day: String) = RiverChart.areasOn(s, day).any { it.kind == "closed" && it.season != null }
        assertEquals(listOf(false, true, true, true, true, false), listOf("10-31", "11-01", "12-31", "01-01", "01-31", "02-01").map { closed(it) })
        for (d in listOf("11-01", "01-31")) RiverChart.areasAt(s, 0.8, d).let { assertEquals("closed", it.first().area.kind); assertTrue(it.first().now) }
        // Still October 31 in Arkansas when it is already November in London.
        assertEquals("10-31", RiverChart.riverDay(Instant.parse("2026-11-01T03:00:00Z")))
    }

    @Test fun aSeasonThatCannotBeReadShowsItsRuleAllYearAndAnAreaWithoutALineIsStillListed() {
        fun area(season: String) = Json.parseToJsonElement("""{"name":"x","kind":"closed"$season}""").jsonObject
        for (bad in listOf("", ""","season":null""", ""","season":["11-01"]""", ""","season":["11-01","13-01"]""", ""","season":["Nov 1","Jan 31"]""", ""","season":["02-30","02-31"]""", ""","season":["04-31","11-01"]""", ""","season":["00-10","11-01"]""", ""","season":"11-01"""")) assertEquals(bad, null, RiverChart.seasonOf(area(bad)))
        assertEquals("11-01" to "01-31", RiverChart.seasonOf(area(""","season":["11-01","01-31"]""")))
        val m = JsonObject(feed("norfork") + ("closures" to Json.parseToJsonElement("""[{"name":"x","kind":"closed"}]""")))
        assertTrue(RiverChart.scene(m, setting("norfork"))!!.areas.any { it.name == "x" })
    }

    @Test fun aClosureWithImpossibleDatesStaysInForce() {
        val m = JsonObject(feed("norfork") + ("closures" to Json.parseToJsonElement("""[{"name":"x","kind":"closed","fromMile":0,"toMile":1,"season":["02-30","02-31"]}]""")))
        val s = RiverChart.scene(m, setting("norfork"))!!; val a = s.areas.first { it.name == "x" }
        assertTrue(RiverChart.undated(a)); assertTrue(RiverChart.closedNow(s, "06-15").contains(a))
    }

    @Test fun aTapOnTheYearRoundClosureNeverOpensTheSeasonalOne() {
        for (id in listOf("bull_shoals", "norfork", "greers_ferry", "beaver")) {
            val s = RiverChart.scene(feed(id), setting(id))!!; val a = s.areas.first { it.kind == "closed" && it.season == null }; val p = a.pts[a.pts.size / 2]
            for (scale in listOf(0.02, 0.07, 0.2, 0.4)) {
                val v = RiverChart.View(p.x, p.y, scale); val l = RiverChart.layout(s, v, 400.0, 500.0, RiverChart.Selected(), emptyList(), "12-25") { t, f -> t.length * f.size * 0.52 }
                RiverChart.hit(s, v, 400.0, 500.0, l, 200.0, 250.0)?.area?.let { assertEquals("$id $scale", a.name, it) }
            }
        }
        val s = RiverChart.scene(feed("bull_shoals"), setting("bull_shoals"))!!; val year = s.areas.first { it.kind == "closed" && it.season == null }
        assertTrue(RiverChart.nextTo(s, year, "12-25").any { it.season != null && it.kind == "closed" })
    }

    @Test fun aDamagedClosureNeitherBreaksTheMapNorLosesItsClosedStatus() {
        for (bad in listOf("""[null,{"name":"x"}]""", """[{"kind":"cr","line":[null,["a",1]]}]""", """[{"name":null,"line":5}]""")) {
            val s = RiverChart.scene(JsonObject(feed("norfork") + ("closures" to Json.parseToJsonElement(bad))), setting("norfork"))!!
            assertTrue(bad, s.areas.any { it.kind == "closed" && it.name.isNotEmpty() })
        }
    }

    @Test fun midnightOnTheRiver() {
        fun ms(t: String) = RiverChart.untilMidnight(Instant.parse(t))
        assertEquals(1000L, ms("2027-02-01T05:59:59Z")); assertEquals(3_600_000L, ms("2027-02-01T06:00:00Z")); assertEquals(1000L, ms("2026-07-02T04:59:59Z"))
    }

    @Test fun everyPlaceHasAMileAndCoordinates() {
        for (id in listOf("beaver", "bull_shoals", "greers_ferry", "norfork", "ouachita", "spring_river")) RiverChart.scene(feed(id), setting(id))!!.places.forEach { assertTrue("$id ${it.name}", it.mile != null && it.at != null) }
        assertEquals("35.51110, -91.99590", RiverChart.gps(-91.9959, 35.5111))
    }
}
