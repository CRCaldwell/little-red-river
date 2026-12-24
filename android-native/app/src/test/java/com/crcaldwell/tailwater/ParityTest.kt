package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.*
import kotlinx.serialization.json.*
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** M-01: the Android app must reach the web app's conclusion on every shared case (tests/parity/generate.mjs). */
class ParityTest {
    private val cases = Json.parseToJsonElement(javaClass.classLoader!!.getResource("parity/cases.json")!!.readText()).jsonObject["cases"]!!.jsonArray.map { it.jsonObject }

    @After fun clock() { Clock.now = { Instant.now() } }

    private fun JsonObject.text(k: String) = getValue(k).jsonPrimitive.content
    private fun JsonObject.number(k: String) = getValue(k).jsonPrimitive.doubleOrNull
    private fun cells(l: List<HourCell>) = l.map { listOf(it.on, it.low, it.units, it.scheduled, it.unknown, it.chance).joinToString(",") }
    private fun cells(e: JsonElement) = e.jsonArray.map { h -> h.jsonArray.joinToString(",") { it.jsonPrimitive.content } }

    @Test fun sameConclusionsAsTheWeb() {
        assertTrue(cases.size > 70)
        val wrong = cases.mapNotNull { c -> runCatching { check(c) }.exceptionOrNull()?.let { "${c.text("name")}: ${it.message}" } }
        assertEquals("", wrong.joinToString("\n"))
    }

    private fun check(c: JsonObject) {
        Clock.now = { Instant.parse(c.text("now")) }
        val f = runCatching { FeedCheck.parse(c.text("feed"), c.text("id")) }.getOrNull()
        val e = c.getValue("expect") as? JsonObject ?: return assertNull("must be refused", f)
        f!!
        val st = f.genStatus()
        val rel = f.releaseInfo()
        assertEquals(e.text("status"), st.name.lowercase())
        assertEquals(e.text("text"), st.text)
        assertEquals(e.text("observed"), f.observedText())
        assertEquals(e.text("caution"), f.caution())
        assertEquals("release", e.number("release"), rel.cfs)
        assertEquals(e.text("releaseSub"), rel.sub)
        assertEquals(e.text("releaseParts"), rel.parts)
        for ((k, v) in mapOf("gen" to f.current?.genMwh, "units" to f.current?.unitsEquiv, "lake" to f.levels().lake, "vsFull" to f.levels().vsFull, "tailwater" to f.levels().tailwater)) assertEquals(k, e.number(k), v)
        assertEquals(e.text("lakeNote"), f.levels().lakeNote)
        assertEquals(e.text("next"), windowSummary(f.nextGeneration()))
        assertEquals("low water", e.getValue("lowWater").jsonPrimitive.booleanOrNull, f.lowWater(st))
        val today = java.time.LocalDate.parse("2026-12-22")
        assertEquals("today", cells(e.getValue("today")), cells(f.dayHours(today)))
        assertEquals("tomorrow", cells(e.getValue("tomorrow")), cells(f.dayHours(today.plusDays(1))))
        assertEquals("calm", e.getValue("calm").jsonArray.map { (it as? JsonArray)?.map { h -> h.jsonPrimitive.int } }, listOf(0L, 1L).map { n -> f.calmHours(today.plusDays(n))?.toList() })
        assertEquals(e.getValue("outlook").jsonArray.map { it.jsonPrimitive.content }, f.outlookDays().take(4).map { f.outlookLine(it) })
        fun list(k: String) = e.getValue(k).jsonArray.map { it.jsonPrimitive.contentOrNull }
        assertEquals(list("gaps"), listOf(0L, 1L).map { f.dayGap(today.plusDays(it)) })
        assertEquals(list("check"), listOf(0L, 1L).map { f.scheduleCheck(today.plusDays(it))?.text })
        assertEquals(e.text("oldSchedule"), f.oldScheduleNote())
        assertEquals(list("strip"), f.stripNotes())
        assertEquals(e.text("missing"), genGaps(f.hours().map { it.start.toInstant().toEpochMilli() to it.gen }, true).let { if (it.isEmpty()) "" else gapText(it, true) })
        assertEquals("history", e.text("historyHours") + "/" + e.text("historyKnown"), "${f.hours().size}/${f.hours().count { it.gen != null }}")
    }
}
