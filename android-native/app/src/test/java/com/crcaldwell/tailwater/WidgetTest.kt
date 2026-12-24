package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.*
import com.crcaldwell.tailwater.widget.Content
import com.crcaldwell.tailwater.widget.WidgetRiver
import com.crcaldwell.tailwater.widget.widgetLine
import com.crcaldwell.tailwater.widget.widgetTime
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
        return widgetLine(f, f.genStatus()) + (widgetTime(f)?.let { " | $it" } ?: "")
    }

    @Test fun lines() {
        assertEquals("No generation observed | at Tue 4:00 PM", line("fresh zero"))
        assertEquals("Delayed · 5h old | at Tue noon", line("stale zero"))
        assertEquals("Generation status unknown", line("every reading null"))
        assertEquals("Water being released | at Tue 4:00 PM", line("turbine 20, spillway 2000, no total"))
    }

    private fun feed(name: String): DamFeed {
        val c = Json.parseToJsonElement(javaClass.classLoader!!.getResource("parity/cases.json")!!.readText()).jsonObject["cases"]!!.jsonArray
            .map { it.jsonObject }.first { it["name"]!!.jsonPrimitive.content == name }
        Clock.now = { Instant.parse(c["now"]!!.jsonPrimitive.content) }
        return FeedCheck.parse(c["feed"]!!.jsonPrimitive.content, c["id"]!!.jsonPrimitive.content)
    }

    private fun draws(rivers: List<WidgetRiver>, has: List<String>, never: List<String>) = runGlanceAppWidgetUnitTest {
        setAppWidgetSize(DpSize(250.dp, 110.dp))
        provideComposable { Content(rivers, "Tue 5:00 PM") }
        has.forEach { onNode(hasText(it)).assertExists() }
        never.forEach { onNode(hasText(it)).assertDoesNotExist() }
    }

    /** S-10 A: a reading from noon, drawn at 5 PM. Its number is not shown, because it reads as the present. */
    @Test fun oldReadingIsNotCurrent() {
        val f = feed("stale zero")
        draws(listOf(WidgetRiver(GF, f)), listOf("Little Red", "Delayed · 5h old", "As of Tue 5:00 PM"), listOf("No generation", " cfs", "Updated"))
    }

    /** S-10 B: nothing saved and no network, for the whole list or for one river. */
    @Test fun nothingSavedIsUnavailable() {
        draws(emptyList(), listOf("unavailable"), listOf(" cfs", "No generation"))
        draws(listOf(WidgetRiver(GF, null)), listOf("Little Red", "Readings unavailable"), listOf(" cfs", "No generation"))
    }

    /** B4-AND-03: a saved copy says so beside the river it belongs to, and only there. */
    @Test fun savedCopyIsMarked() {
        val f = feed("fresh zero")
        draws(listOf(WidgetRiver(GF, f, saved = true)), listOf("Little Red", "Saved, update failed", "No generation observed", "at Tue 4:00 PM"), emptyList())
        draws(listOf(WidgetRiver(GF, f)), listOf("No generation observed", "at Tue 4:00 PM"), listOf("Saved"))
    }

    private companion object { val GF = DamRef("greers_ferry", "Greers Ferry", "Little Red River") }
}
