package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.*
import com.crcaldwell.tailwater.widget.widgetLine
import kotlinx.serialization.json.*
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

/** What the home-screen widget says for the shared cases. */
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
        assertEquals("Data delayed · last reading noon", line("stale zero"))
        assertEquals("Generation status unknown", line("every reading null"))
        assertEquals("Water being released · observed 4:00 PM", line("turbine 20, spillway 2000, no total"))
    }
}
