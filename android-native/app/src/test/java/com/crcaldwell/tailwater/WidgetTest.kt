package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.*
import com.crcaldwell.tailwater.widget.Content
import com.crcaldwell.tailwater.widget.widgetLine
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.appwidget.testing.unit.runGlanceAppWidgetUnitTest
import androidx.glance.testing.unit.hasText
import kotlinx.serialization.json.*
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.time.Instant

/** What the home-screen widget says for the shared cases. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class WidgetTest {
    @After fun clock() { Clock.now = { Instant.now() } }

    private fun line(name: String): String {
        val c = Json.parseToJsonElement(javaClass.classLoader!!.getResource("parity/cases.json")!!.readText()).jsonObject["cases"]!!.jsonArray
            .map { it.jsonObject }.first { it["name"]!!.jsonPrimitive.content == name }
        Clock.now = { Instant.parse(c["now"]!!.jsonPrimitive.content) }
        val f = FeedCheck.parse(c["feed"]!!.jsonPrimitive.content, c["id"]!!.jsonPrimitive.content)
        return widgetLine(f, f.genStatus())
    }

    @Test fun lines() {
        assertEquals("No generation observed · observed 4:00 PM", line("fresh zero"))
        assertEquals("Delayed · 5h old · last reading noon", line("stale zero"))
        assertEquals("Generation status unknown", line("every reading null"))
        assertEquals("Water being released · observed 4:00 PM", line("turbine 20, spillway 2000, no total"))
    }

    private fun feed(name: String): DamFeed {
        val c = Json.parseToJsonElement(javaClass.classLoader!!.getResource("parity/cases.json")!!.readText()).jsonObject["cases"]!!.jsonArray
            .map { it.jsonObject }.first { it["name"]!!.jsonPrimitive.content == name }
        Clock.now = { Instant.parse(c["now"]!!.jsonPrimitive.content) }
        return FeedCheck.parse(c["feed"]!!.jsonPrimitive.content, c["id"]!!.jsonPrimitive.content)
    }

    private fun draws(rivers: List<Pair<DamRef, DamFeed?>>, has: List<String>, never: List<String>) = runGlanceAppWidgetUnitTest {
        setAppWidgetSize(DpSize(250.dp, 110.dp))
        provideComposable { Content(rivers, "5:00 PM") }
        has.forEach { onNode(hasText(it)).assertExists() }
        never.forEach { onNode(hasText(it)).assertDoesNotExist() }
    }

    /** S-10 A: a reading from noon, drawn at 5 PM. Its number is not shown, because it reads as the present. */
    @Test fun oldReadingIsNotCurrent() {
        val f = feed("stale zero")
        draws(listOf(DamRef("greers_ferry", "Greers Ferry", "Little Red River") to f), listOf("Little Red", "Delayed · 5h old", "As of 5:00 PM"), listOf("No generation", " cfs", "Updated"))
    }

    /** S-10 B: nothing saved and no network, for the whole list or for one river. */
    @Test fun nothingSavedIsUnavailable() {
        draws(emptyList(), listOf("unavailable"), listOf(" cfs", "No generation"))
        draws(listOf(DamRef("greers_ferry", "Greers Ferry", "Little Red River") to null), listOf("Little Red", "Readings unavailable"), listOf(" cfs", "No generation"))
    }
}
