package com.crcaldwell.tailwater

import androidx.compose.foundation.layout.Column
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableIntStateOf
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.ui.LocalRefresh
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.tabs.GaugesPanel
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import java.nio.file.Files
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.ui.tabs.RADAR_NONE
import com.crcaldwell.tailwater.ui.tabs.RadarView
import com.crcaldwell.tailwater.ui.tabs.radarFetch
import com.crcaldwell.tailwater.ui.tabs.radarLabel
import com.crcaldwell.tailwater.ui.theme.TailwatersTheme
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList

/** A radar picture that is missing or old must never look like a clear sky right now. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class RadarTest {
    @get:Rule val compose = createComposeRule()
    private val realFetch = radarFetch
    private val now = Instant.parse("2026-12-22T22:10:00Z")
    @After fun reset() { radarFetch = realFetch; Clock.now = { Instant.now() } }

    private val png = android.util.Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", 0)
    private fun list(vararg t: String) = """<Extent name="time" default="x">${t.joinToString(",")}</Extent>""".toByteArray()
    private fun open() = compose.setContent { TailwatersTheme { Column { RadarView(RiverMap(bbox = listOf(-92.1, 35.3, -91.7, 35.6))) } } }
    private fun shows(text: String) { compose.waitUntil(10_000) { runCatching { compose.onNodeWithText(text).assertIsDisplayed() }.isSuccess } }

    @Test fun failedPictureSaysSoAndIsAskedForAgain() {
        Clock.now = { now }
        val asked = CopyOnWriteArrayList<String>()
        var works = false
        radarFetch = { u -> if ("GetCapabilities" in u) list("2026-12-22T22:08:00.000Z") else { asked += u; if (works) png else null } }
        open()
        shows(RADAR_NONE)
        val before = asked.size
        works = true
        compose.mainClock.advanceTimeBy(16_000)
        compose.waitUntil(10_000) { asked.size > before && runCatching { compose.onNodeWithText(RADAR_NONE).assertDoesNotExist() }.isSuccess }
        compose.onNodeWithText("Latest · 4:08 PM").assertIsDisplayed()
    }

    @Test fun newTimesArriveWhileThePageIsOpen() {
        Clock.now = { now }
        var times = arrayOf("2026-12-22T22:08:00.000Z")
        val asked = CopyOnWriteArrayList<String>()
        radarFetch = { u -> asked += u; if ("GetCapabilities" in u) list(*times) else png }
        open()
        shows("Latest · 4:08 PM")
        times = arrayOf("2026-12-22T22:08:00.000Z", "2026-12-22T22:18:00.000Z")
        compose.mainClock.advanceTimeBy(5 * 60_000L + 1000)
        shows("Latest · 4:18 PM")
        compose.waitUntil(10_000) { asked.any { "22%3A18" in it } }
        assertTrue(asked.count { "GetCapabilities" in it } == 2)
    }

    @Test fun anOldPictureIsNotCalledLatest() {
        val at = Instant.parse("2026-12-22T22:08:00Z").epochSecond
        fun label(min: Long, newest: Boolean = true) = radarLabel(at, newest, Instant.ofEpochSecond(at + min * 60))
        assertEquals("Latest · 4:08 PM", label(30))
        assertEquals("4:08 PM · 31 min old", label(31))
        assertEquals("4:08 PM · 3 h old", label(200))
        assertEquals("4:08 PM", label(3, newest = false))
    }

    /** The refresh button on a river page also asks for new gauge readings, even when the saved ones are only minutes old. */
    @Test fun refreshAsksForNewGaugeReadings() {
        val asked = CopyOnWriteArrayList<String>()
        val repo = FeedRepository(Files.createTempDirectory("feed").toFile(), { u -> asked += u; """{"site":"07359002","series":{}}""" }, { "{}" })
        val refresh = mutableIntStateOf(0)
        val gauges = listOf(Json.parseToJsonElement("""{"usgs":"07359002","name":"Ouachita River at Remmel Dam"}""").jsonObject)
        compose.setContent { TailwatersTheme { CompositionLocalProvider(LocalRepo provides repo, LocalRefresh provides refresh.intValue) { Column { GaugesPanel(gauges) } } } }
        compose.waitUntil(10_000) { asked.size == 1 }
        compose.runOnIdle { refresh.intValue++ }
        // Without moving the test's clock, or the ten-minute timer would ask as well.
        repeat(100) { if (asked.size < 2) { compose.waitForIdle(); Thread.sleep(50) } }
        assertEquals(2, asked.size)
        assertTrue(asked.all { it.endsWith("gauges/07359002.json") })
    }
}
