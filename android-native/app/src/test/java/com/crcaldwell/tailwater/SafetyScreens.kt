package com.crcaldwell.tailwater

import android.content.Context
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ApplicationProvider
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.toArgb
import com.crcaldwell.tailwater.data.Alerts
import com.crcaldwell.tailwater.data.observed
import com.crcaldwell.tailwater.data.outlookDays
import com.crcaldwell.tailwater.data.SAFETY
import com.crcaldwell.tailwater.data.UNKNOWN_NOTE
import com.crcaldwell.tailwater.ui.SAVED
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedCheck
import com.crcaldwell.tailwater.data.FeedWhole
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.data.genStatus
import com.crcaldwell.tailwater.data.scheduleFor
import com.crcaldwell.tailwater.ui.tabs.DayChart
import com.crcaldwell.tailwater.ui.tabs.GenBars
import com.crcaldwell.tailwater.ui.tabs.Pt
import com.crcaldwell.tailwater.ui.tabs.shareText
import com.crcaldwell.tailwater.ui.theme.Tw
import com.crcaldwell.tailwater.ui.theme.riskColor
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.ui.App
import com.crcaldwell.tailwater.ui.theme.TailwatersTheme
import com.github.takahirom.roborazzi.captureRoboImage
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.nio.file.Files
import java.time.Instant

/**
 * M-04: the whole app, fed simulated TEST files (never published) and network failures, with the directive's clock:
 * December 22, 2026, 5:00 PM Central.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w412dp-h2400dp-night-xxhdpi")
class SafetyScreens {
    @get:Rule(order = 0) val inPlace = InPlace()
    @get:Rule(order = 1) val compose = createComposeRule()

    private val cases = Json.parseToJsonElement(resource("parity/cases.json")!!).jsonObject["cases"]!!.jsonArray
        .associate { c -> c.jsonObject.let { it["name"]!!.jsonPrimitive.content to it["feed"]!!.jsonPrimitive.content } }
    private var now = Instant.parse("2026-12-22T23:00:00Z")
    private val served = mutableMapOf<String, String>()
    private var online = true
    private var alerts: () -> String = { "{\"features\":[]}" }
    private val cache = Files.createTempDirectory("feed").toFile()

    private fun resource(p: String) = javaClass.classLoader!!.getResource(p)?.readText()
    /** A shared case with the parts the collector always writes and the cases leave out, because no conclusion depends on them. */
    private fun case(name: String) = seal((cases[name] ?: error("no test case $name"))
        .replaceFirst("\"schema\":1,", "\"schema\":1,\"regulations\":null,\"research\":null,\"fly_report\":null,\"river_report\":null,")
        .replaceFirst("\"current\":{", "\"current\":{\"lake_at\":null,")
        .replaceFirst("\"hourly\":{\"rows\"", "\"hourly\":{\"columns\":[\"hour_start\",\"gen_mwh\",\"turbine_cfs\",\"spill_cfs\",\"release_cfs\",\"lake_ft\",\"tailwater_ft\"],\"rows\""))

    /** The app's feed reader on this test's files, for a list of just the test's rivers. A second one on the same folder is a restart. */
    private fun repo(vararg rivers: String = arrayOf("greers_ferry")) =
        FeedRepository(cache, { url -> served[url.removePrefix(FeedRepository.BASE)] ?: error("HTTP 404") }, { alerts() }, rivers.toSet())
    private fun <T> now(f: suspend () -> T): T = kotlinx.coroutines.runBlocking { f() }

    @Before fun setUp() {
        Clock.now = { now }
        served["index.json"] = seal("""{"schema":1,"generated_at":"2026-12-22T22:50:00+00:00","dams":[{"id":"greers_ferry","name":"Greers Ferry","river":"Little Red River"}],"trout_waters":[]}""")
    }

    @After fun clock() { Clock.now = { Instant.now() } }

    private fun open(rivers: Set<String> = setOf("greers_ferry")) {
        val repo = FeedRepository(cache, { url ->
            val path = url.removePrefix(FeedRepository.BASE)
            if (!online) error("timeout")
            served[path] ?: (if (path.startsWith("maps/")) resource("feed/$path") else null) ?: error("HTTP 404 for $path")
        }, { alerts() }, rivers)
        compose.setContent {
            TailwatersTheme {
                androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.LocalRepo provides repo) {
                    Surface(color = MaterialTheme.colorScheme.surface) { App(repo) }
                }
            }
        }
    }

    private fun sees(text: String, ms: Long = 15_000) = try {
        compose.waitUntil("\"$text\" on screen", ms) { compose.onAllNodes(hasText(text, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
        val there = compose.onAllNodes(androidx.compose.ui.test.SemanticsMatcher.keyIsDefined(androidx.compose.ui.semantics.SemanticsProperties.Text)).fetchSemanticsNodes()
            .flatMap { it.config[androidx.compose.ui.semantics.SemanticsProperties.Text] }.joinToString(" | ") { it.text }
        throw AssertionError("\"$text\" is not on the screen, which says: $there", e)
    }
    private fun never(vararg text: String) = text.forEach { compose.onAllNodes(hasText(it, substring = true)).assertCountEquals(0) }
    private fun shot(name: String) = compose.onRoot().captureRoboImage("build/outputs/roborazzi/safety_$name.png")
    private fun openRiver() { sees("Little Red River"); compose.onAllNodesWithText("Little Red River").onFirst().performClick(); sees("Today and tomorrow") }
    private val calm = arrayOf("Not generating", "Minimum flow only", "No generation observed", "None planned")

    @Test fun missingReadingsAreUnknown() {
        served["greers_ferry.json"] = case("every reading null")
        open()
        sees("Generation status unknown")
        never(*calm, "0 cfs", "20 cfs")
        sees("Schedule unavailable")
        shot("missing_home")
        openRiver()
        never(*calm)
        shot("missing_now")
    }

    @Test fun emptyHistoryIsNotAQuietRiver() {
        served["greers_ferry.json"] = case("sections missing")
        open()
        sees("Generation status unknown")
        openRiver()
        sees("No generation readings available")
        never(*calm, "No generation in the last 48 hours")
        shot("no_history_now")
    }

    @Test fun anotherRiversFileIsRefused() {
        served["greers_ferry.json"] = case("wrong river")
        open()
        sees("Generation status unknown")
        never(*calm, "455.2")
        shot("wrong_river_home")
    }

    /** B2-AND-01: the ID and dam name are right, but the file says it is for another river. */
    @Test fun aFileThatNamesAnotherRiverIsRefused() {
        served["greers_ferry.json"] = case("right id and name, wrong river")
        open()
        sees("Generation status unknown")
        never(*calm, "20 cfs", "455.2")
        shot("wrong_river_name_home")
    }

    @Test fun missingFileIsUnknown() {
        open()
        sees("Generation status unknown")
        never(*calm)
    }

    @Test fun brokenFileIsUnknown() {
        served["greers_ferry.json"] = """{"schema":1,"dam":{"id":"greers_ferry","na"""
        open()
        sees("Generation status unknown")
        never(*calm)
    }

    @Test fun oldReadingIsDelayedNotCurrent() {
        served["greers_ferry.json"] = case("stale zero")
        open()
        sees("Data delayed · observed at noon (5 hours ago)")
        never(*calm.take(3).toTypedArray())
        shot("delayed_home")
        openRiver()
        shot("delayed_now")
    }

    /** B1: the app stays open with no signal; the reading must go from current to delayed by itself. */
    @Test fun readingAgesWhileTheAppStaysOpen() {
        served["greers_ferry.json"] = case("fresh zero")
        open()
        sees("No generation observed")
        sees("60 min ago")
        openRiver()
        online = false
        now = now.plusSeconds(121 * 60)
        compose.mainClock.advanceTimeBy(61_000)
        sees("Data delayed")
        never("No generation observed")
    }

    @Test fun waterReleasedWithoutGenerationIsNotCalm() {
        served["greers_ferry.json"] = case("turbine 20, spillway 2000, no total")
        open()
        sees("Water is being released without generation.")
        sees("2,020")
        never("Not generating", "Minimum flow only")
        shot("release_home")
        openRiver()
        shot("release_now")
    }

    @Test fun turbineFlowIsNotCalledTheRelease() {
        served["greers_ferry.json"] = case("old feed: turbine flow passed off as the total")
        open()
        sees("No generation observed")
        openRiver()
        sees("Turbine 20 cfs")
        sees("unavailable")
        shot("no_total_now")
    }

    /** B2-R06: a spot saved on a map that was already open keeps the newest reading, not the one from when it opened. */
    @Test fun spotSavedAfterARefreshHasTheNewReading() {
        served["greers_ferry.json"] = case("fresh zero")
        open()
        sees("No generation observed")
        openRiver()
        compose.onAllNodes(hasScrollToIndexAction()).onFirst().performScrollToIndex(8)
        compose.onAllNodesWithText("Maps").onFirst().performClick()
        val map = hasContentDescription("map. The places", substring = true)
        compose.waitUntil(15_000) { compose.onAllNodes(map).fetchSemanticsNodes().isNotEmpty() }
        served["greers_ferry.json"] = case("fresh, generating")
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees("Generating")
        compose.onNode(map).performTouchInput { longClick(androidx.compose.ui.geometry.Offset(width / 2f, 60 * density), 900) }
        val saved = { ApplicationProvider.getApplicationContext<Context>().getSharedPreferences("pins", Context.MODE_PRIVATE).getString("greers_ferry", null) }
        compose.waitUntil(5_000) { saved() != null }
        val pin = Json.parseToJsonElement(saved()!!).jsonArray.last().jsonObject
        assertEquals("6820.0", pin["release"].toString().toDouble().toString())
    }

    @Test fun savedCopyWithoutSignalStillAges() {
        served["greers_ferry.json"] = case("fresh zero")
        val repo = repo()
        kotlinx.coroutines.runBlocking { repo.index(); repo.dam("greers_ferry") }
        online = false
        cache.listFiles()!!.forEach { assertTrue(it.setLastModified(System.currentTimeMillis() - 3600_000L)) }
        now = now.plusSeconds(5 * 3600)
        open()
        sees(SAVED)
        sees("Data delayed · observed at 4:00 PM (6 hours ago)")
        never("No generation observed", "Not generating")
        shot("offline_home")
    }

    private fun tab(name: String, index: Int) {
        compose.onAllNodes(hasScrollToIndexAction()).onFirst().performScrollToIndex(index)
        compose.onAllNodesWithText(name).onFirst().performClick()
    }
    private val quiet = arrayOf("Likely calm", "Likely no generation", "None planned", "Nothing planned")

    /** S-07 and B3-WEB-01: a schedule last checked yesterday says so everywhere; a check later than the feed is no check. */
    @Test fun anOldScheduleSaysSo() {
        val old = "Previously published schedule — verification unavailable. Last verified: Dec 21, 5:00 PM."
        served["greers_ferry.json"] = case("schedule check later than the feed")
        open()
        sees(old)
        sees("Today 6pm–7pm · 1 unit · schedule not verified")
        shot("old_schedule_home")
        openRiver()
        sees(old)
        sees("The schedule has not been verified.")
        sees("Scheduled 1 unit, 6pm–7pm (not verified)")
        never("Checked with SWPA", "No generation scheduled", *quiet)
        shot("old_schedule_now")
        tab("Schedule", 2)
        sees("Hour by hour")
        sees(old)
        never("Checked with SWPA", "5:30")
        shot("old_schedule_schedule")
    }

    /** S-07: the app stays open with no signal; the schedule stops counting as checked by itself. */
    @Test fun scheduleAgesWhileTheAppStaysOpen() {
        served["greers_ferry.json"] = case("old schedule, rechecked now")
        open()
        openRiver()
        never("verification unavailable")
        tab("Schedule", 2)
        sees("Checked with SWPA: 4:50 PM")
        online = false
        now = now.plusSeconds(171 * 60) // 7:51 PM, one minute past three hours
        compose.mainClock.advanceTimeBy(61_000)
        sees("verification unavailable. Last verified: 4:50 PM.")
        never("Checked with SWPA")
    }

    /** S-08 and B3-WEB-02: the day's odds are the daily figure, a likelier hour is named as an hour, and neither is "calm". */
    @Test fun forecastIsNeverAQuietDay() {
        served["greers_ferry.json"] = case("20% for the day, 40% in one hour")
        open()
        val gap = "Tomorrow: schedule unavailable; forecast generation probability 20% (highest hour 40%)"
        sees(gap)
        openRiver()
        sees(gap)
        sees("Possible generation · no confirmed schedule · highest hour 40%")
        sees("No schedule: height = chance of generation")
        assertTrue("the strip in words", compose.onAllNodes(hasContentDescription("Tomorrow: no schedule, only a chance of generation all day", substring = true)).fetchSemanticsNodes().isNotEmpty())
        never("forecast generation probability 40%", *quiet)
        shot("odds_now")
        tab("Generation", 3)
        sees(gap)
        never(*quiet)
        shot("odds_generation")
    }

    /** 0 units in every hour beside a real chance: the day's card keeps the chance and never says that nothing is predicted. */
    @Test fun noExpectedHoursKeepsTheChance() {
        served["greers_ferry.json"] = edit(case("20% for the day, 40% in one hour")) { f ->
            f["forecast"] = JsonArray(f["forecast"]!!.jsonArray.map { JsonObject(it.jsonObject + ("likely_units" to json(List(24) { 0 }.toString()))) })
        }
        open()
        openRiver()
        tab("Generation", 3)
        sees("No particular hours predicted. Chance of generation: 20% (highest hour 40%)")
        never("No hours of generation", *quiet)
        shot("no_hours_generation")
    }

    /** One unit scheduled today from 6 PM, and a forecast for today with these likely units. */
    private fun scheduledToday(basis: String, p: Double, units: (Int) -> Int) = edit(case("old schedule, rechecked now")) { f ->
        val today = f["schedule"]!!.jsonArray[0].jsonObject
        fun hours(v: (Int) -> Any) = json(List(24, v).toString())
        f["schedule"] = JsonArray(listOf(JsonObject(today + ("scheduled_mw" to hours { if (it >= 18) 48 else 0 }))))
        f["forecast"] = JsonArray(listOf(JsonObject(mapOf("date" to today["date"]!!, "p_generate" to json("$p"), "expected_mwh" to json("288"),
            "hourly_p" to hours { p / 2 }, "likely_units" to hours(units), "basis" to json("\"$basis\"")))))
    }

    /** A day that starts from SWPA's schedule says so, and never that the schedule beats it. A day from the model still does. */
    @Test fun aDayFromTheScheduleSaysSo() {
        val beats = "it beats this forecast"; val from = "From SWPA's posted schedule, which can change without notice."
        served["greers_ferry.json"] = scheduledToday("schedule", p = 0.97) { if (it >= 18) 1 else 0 }
        open()
        openRiver()
        tab("Generation", 3)
        sees(from)
        sees("Days that SWPA has posted start from its schedule.")
        never(beats, "Based on the recent pattern")
        shot("schedule_day_generation")
    }

    /** A scheduled run too small to show as a unit is still pointed to. */
    @Test fun aSmallScheduledRunIsStillNamed() {
        served["greers_ferry.json"] = scheduledToday("schedule", p = 0.97) { 0 }
        open()
        openRiver()
        tab("Generation", 3)
        sees("SWPA has generation scheduled this day. See the Schedule tab; it beats this forecast.")
        never("No particular hours")
    }

    @Test fun aDayFromTheModelYieldsToTheSchedule() {
        served["greers_ferry.json"] = scheduledToday("model", p = 0.4) { 0 }
        open()
        openRiver()
        tab("Generation", 3)
        sees("SWPA has generation scheduled this day. See the Schedule tab; it beats this forecast.")
        sees("Based on the recent pattern")
        never("From SWPA's posted schedule", "No particular hours")
    }

    @Test fun sharedTextLeadsWithAnUnverifiedSchedule() {
        val today = java.time.LocalDate.parse("2026-12-22")
        fun text(name: String) = FeedCheck.parse(case(name), "greers_ferry").let { f -> shareText(f, today, f.scheduleFor(today)!!.scheduledMw) }
        assertEquals("Greers Ferry Dam (Little Red River), Tuesday, December 22: Previously published schedule — verification unavailable. Last verified: Dec 21, 5:00 PM. It showed generation 6pm–7pm (1 units). SWPA schedule, via Arkansas Tailwaters.", text("schedule last checked yesterday"))
        assertEquals("Greers Ferry Dam (Little Red River), Tuesday, December 22: generation 6pm–7pm (1 units). Checked with SWPA: 4:50 PM. SWPA schedule, via Arkansas Tailwaters.", text("old schedule, rechecked now"))
    }

    /** Low odds don't make a river safe, so no odds are green. */
    @Test fun noOddsAreGreen() = (0..100).forEach { p -> riskColor(p / 100.0).let { c -> assertTrue("$p%: $c", c.green <= c.red || c.green <= c.blue) } }

    /** The simulated feeds leave the dam's location out; warnings need one. */
    private fun located(name: String) = case(name).replaceFirst("\"dam\":{", "\"dam\":{\"lat\":35.52,\"lon\":-91.99,")
    private val warning = """{"features":[{"properties":{"event":"Flash Flood Warning","headline":"Flash Flood Warning until 9 PM","description":"Heavy rain.","ends":"2026-12-22T21:00:00-06:00"}}]}"""

    /** S-09: "no warnings" needs an answer. Anything else says that alerts are unavailable. */
    @Test fun failedAlertCheckIsNotNoWarnings() {
        served["greers_ferry.json"] = located("fresh zero")
        val repo = FeedRepository(cache, { error("unused") }, { alerts() })
        val ask = { kotlinx.coroutines.runBlocking { repo.alerts(35.52, -91.99) } }
        assertEquals(Alerts(true, now), ask())
        for (bad in listOf<() -> String>({ error("HTTP 503") }, { "" }, { "<html>" }, { "[]" }, { "{}" }, { """{"title":"Not found"}""" }, { """{"features":null}""" }, { """{"features":[{"properties":{}}]}""" }, { """{"features":[{}]}""" })) {
            alerts = bad
            assertTrue(runCatching { bad() }.toString(), !ask().current)
        }
        assertTrue("no location", !kotlinx.coroutines.runBlocking { repo.alerts(null, -91.99) }.current)
        alerts = { error("timeout") }
        open()
        openRiver()
        sees("Weather alerts unavailable. There may be warnings this page can't show.")
        never("No active warnings")
        shot("alerts_failed_now")
    }

    /** S-09: a warning seen earlier stays, marked as not verified, until it ends; the next good answer clears it. */
    @Test fun savedWarningIsKeptAndMarked() {
        served["greers_ferry.json"] = located("fresh zero")
        alerts = { warning }
        open()
        openRiver()
        shot("alerts_now")
        sees("Flash Flood Warning until 9 PM")
        never("not currently verified", "Weather alerts unavailable", "No active warnings")
        alerts = { error("timeout") }
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees("Weather alerts unavailable. The saved warnings below may be out of date.")
        sees("Saved 5:00 PM · not currently verified")
        sees("Flash Flood Warning until 9 PM")
        shot("alerts_saved_now")
        now = now.plusSeconds(4 * 3600 + 60)
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees("There may be warnings this page can't show.")
        never("Flash Flood Warning until 9 PM")
        alerts = { "{\"features\":[]}" }
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees("No active warnings reported. National Weather Service, 9:01 PM")
        never("Weather alerts unavailable")
    }

    /** B3-AND-01: an answer that isn't proper JSON, or has a field of the wrong type, is a failed check. It neither reads as
     *  "no warnings" nor replaces the saved warning. */
    @Test fun damagedAnswerKeepsTheSavedWarning() {
        val repo = FeedRepository(cache, { error("unused") }, { alerts() })
        val ask = { kotlinx.coroutines.runBlocking { repo.alerts(35.52, -91.99) } }
        alerts = { warning }
        val good = ask()
        assertTrue(good.current && good.list.single().event == "Flash Flood Warning")
        for (bad in listOf("{features:[]}", """{"features":[{"properties":{"event":42}}]}""", """{'features':[]}""", """{"features":[]""", """{"features":[],}""", """{"features":[]} x""",
            """{"features":[],"title":oops}""", """{"features":[{"properties":{"event":Flood}}]}""", """{"features":[{"properties":{"event":null}}]}""", """{"features":[{"properties":{"event":true}}]}""",
            """{"features":[{"properties":{"event":"Flood Warning","headline":42}}]}""", """{"features":[{"properties":{"event":"Flood Warning","ends":42}}]}""", """{"features":[{"properties":[]}]}""",
            """{"features":[42]}""", """{"features":[null]}""", """{"features":{}}""", """{"features":"none"}""")) {
            alerts = { bad }
            assertEquals(bad, good.copy(current = false), ask())
        }
        alerts = { """{"@context":["x",{"v":1.5e3}],"type":"FeatureCollection","features":[],"title":null,"updated":true}""" }
        assertEquals("a good answer clears it", Alerts(true, now), ask())

        served["greers_ferry.json"] = located("fresh zero")
        alerts = { warning }
        ask()
        alerts = { "{features:[]}" }
        open()
        openRiver()
        sees("Weather alerts unavailable. The saved warnings below may be out of date.")
        sees("Saved 5:00 PM · not currently verified")
        sees("Flash Flood Warning until 9 PM")
        never("No active warnings")
    }

    private val good670 get() = case("fresh zero").replaceFirst(Regex("\"turbine_cfs\":[0-9.]+"), "\"turbine_cfs\":670").replaceFirst(Regex("\"spill_cfs\":[0-9.]+"), "\"spill_cfs\":0").replaceFirst(Regex("\"release_cfs\":[0-9.]+"), "\"release_cfs\":670")

    /** R-04: answers with HTTP 200 that must not replace the saved copy. */
    private fun damaged() = mapOf(
        "not JSON" to "<html>Bad gateway</html>", "empty" to "", "cut off" to good670.dropLast(40), "bare keys" to "{dam:{id:greers_ferry}}", "text after the end" to "$good670 x", "bare word" to good670.replaceFirst("670", "oops"),
        "null" to "null", "list" to "[]", "empty object" to "{}", "error message" to """{"error":"unavailable"}""", "another river" to case("wrong river"),
        "only the dam" to """{"generated_at":"2026-12-22T22:50:00+00:00","dam":{"id":"greers_ferry"}}""", "text for a reading" to good670.replaceFirst("\"release_cfs\":670", "\"release_cfs\":\"670\""),
        "current is text" to good670.replaceFirst(Regex("\"current\":\\{[^}]*\\}"), "\"current\":\"none\""), "schedule is text" to good670.replaceFirst(Regex("\"schedule\":\\["), "\"schedule\":\"x\",\"other\":["),
    )

    /** R-04: 670 cfs at 4 PM is saved. A damaged answer leaves the file as it was, byte for byte, and a later good one replaces it. */
    @Test fun damagedFileNeverReplacesTheSavedOne() {
        val repo = repo()
        val ask = { kotlinx.coroutines.runBlocking { repo.dam("greers_ferry") } }
        val saved = java.io.File(cache, "greers_ferry.json")
        for ((name, bad) in damaged()) {
            assertTrue(name, bad != good670)
            served["greers_ferry.json"] = good670
            assertTrue(name, ask().let { !it.offline && it.value.current?.releaseCfs == 670.0 })
            served["greers_ferry.json"] = bad
            val r = ask()
            assertTrue(name, r.offline)
            assertEquals(name, 670.0, r.value.current?.releaseCfs)
            assertEquals(name, "2026-12-22T22:00:00Z", r.value.observed()?.end.toString())
            assertEquals(name, good670, saved.readText())
        }
        served["greers_ferry.json"] = edit(case("every reading null")) { it["schedule"] = json("[]"); it["forecast"] = json("[]") } // whole, and says "unknown": it does replace the old reading
        assertTrue(ask().let { !it.offline && it.value.current?.releaseCfs == null })
        assertEquals("no leftovers", listOf("greers_ferry.json"), cache.list()!!.toList())
        val list = served["index.json"]!!
        now { repo.index() }
        for (bad in listOf("{", "{}", """{"dams":[]}""", """{dams:[{id:x}]}""")) {
            served["index.json"] = bad
            assertTrue(bad, now { repo.index() }.let { it.offline && it.value.dams.size == 1 })
            assertEquals(list, java.io.File(cache, "index.json").readText())
        }
    }

    /** Every real feed file in the tests is whole, so none of them would be refused. */
    @Test fun realFeedsAreWhole() {
        val dir = java.io.File(javaClass.classLoader!!.getResource("feed/index.json")!!.toURI()).parentFile!!
        val files = dir.walkTopDown().filter { it.extension == "json" }.map { it.relativeTo(dir).path }.toList()
        assertTrue("${files.size}", files.size > 25)
        for (path in files) assertTrue(path, FeedWhole.check(path, Json.parseToJsonElement(java.io.File(dir, path).readText())))
        assertTrue(FeedWhole.check("gauges/07359002.json", Json.parseToJsonElement(gauge)))
        assertTrue(FeedWhole.check("norfork_history.json", Json.parseToJsonElement(history)))
    }

    /** As backend/gauges.py and backend/train.py write them. */
    private val gauge = seal("""{"site":"07359002","generated_at":"2026-12-22T22:50:00+00:00","source":"USGS","series":{"00060":[[1797976800,812.0],[1797977700,815.0]],"00010":[[1797977700,9.5]]}}""")
    private val history = seal("""{"dam":"norfork","columns":["date","lake_ft","gen_mwh"],"rows":[["2026-12-20",553.1,null],["2026-12-21",553.0,120.5]],"generated_at":"2026-12-22T09:00:00+00:00"}""")

    /** A change to a file that counts its parts is counted again, so that what the change damaged is what gets it refused. */
    private fun edit(text: String, f: (MutableMap<String, JsonElement>) -> Unit) = JsonObject(Json.parseToJsonElement(text).jsonObject.toMutableMap().also(f)).let { if ("parts" in it) seal(it) else it }.toString()
    private fun reading(text: String, f: (MutableMap<String, JsonElement>) -> Unit) = edit(text) { it["current"] = JsonObject(it["current"]!!.jsonObject.toMutableMap().also(f)) }
    private fun json(t: String) = Json.parseToJsonElement(t)

    /** B4-AND-01: right river, valid JSON, but a part is missing or broken inside. Each one used to be saved over the good copy. */
    @Test fun brokenPartsNeverReplaceTheSavedOne() {
        val day = Json.parseToJsonElement(good670).jsonObject["schedule"]!!.jsonArray[0].jsonObject
        val row = Json.parseToJsonElement(good670).jsonObject["hourly"]!!.jsonObject["rows"]!!.jsonArray[0].jsonArray
        val columns = Json.parseToJsonElement(good670).jsonObject["hourly"]!!.jsonObject["columns"]!!
        fun rows(r: String) = """{"columns":$columns,"rows":$r}"""
        val bad = mutableMapOf(
            "current {}" to edit(good670) { it["current"] = json("{}") },
            "current null" to edit(good670) { it["current"] = JsonNull },
            "no turbine, spillway and total" to reading(good670) { it -= setOf("turbine_cfs", "spill_cfs", "release_cfs") },
            "negative generation" to reading(good670) { it["gen_mwh"] = json("-4") },
            "hour is not a time" to reading(good670) { it["hour_start"] = json("\"4 PM\"") },
            "schedule [text]" to edit(good670) { it["schedule"] = json("""["broken"]""") },
            "schedule null" to edit(good670) { it["schedule"] = JsonNull },
            "schedule of 23 hours" to edit(good670) { it["schedule"] = JsonArray(listOf(JsonObject(day + ("scheduled_mw" to JsonArray(day["scheduled_mw"]!!.jsonArray.drop(1)))))) },
            "schedule without a date" to edit(good670) { it["schedule"] = JsonArray(listOf(JsonObject(day - "date"))) },
            "schedule without actuals" to edit(good670) { it["schedule"] = JsonArray(listOf(JsonObject(day - "actual_mwh"))) },
            "forecast [text]" to edit(good670) { it["forecast"] = json("""["broken"]""") },
            "forecast null" to edit(good670) { it["forecast"] = JsonNull },
            "odds of 1.7" to good670.replaceFirst(Regex("\"p_generate\":[0-9.]+"), "\"p_generate\":1.7"),
            "history rows is text" to edit(good670) { it["hourly"] = json(rows("\"broken\"")) },
            "history [text]" to edit(good670) { it["hourly"] = json(rows("[\"broken\"]")) },
            "history row cut short" to edit(good670) { it["hourly"] = json(rows(JsonArray(listOf(JsonArray(row.take(3)))).toString())) },
            "history columns moved" to edit(good670) { it["hourly"] = json(rows(JsonArray(listOf(row)).toString()).replaceFirst("\"gen_mwh\",\"turbine_cfs\"", "\"turbine_cfs\",\"gen_mwh\"")) },
            "regulations is text" to edit(good670) { it["regulations"] = json("\"broken\"") },
            "unit size is text" to good670.replaceFirst("\"unit_mw\":48", "\"unit_mw\":\"48\""),
        )
        for (k in listOf("hour_start", "gen_mwh", "units_equiv", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "lake_at", "tailwater_ft", "lake_vs_top_conservation_ft")) bad["current without $k"] = reading(good670) { it -= k }
        for (k in Json.parseToJsonElement(good670).jsonObject.keys - setOf("schema")) bad["no $k"] = edit(good670) { it -= k }
        val repo = repo()
        for ((name, text) in bad) {
            assertTrue(name, text != good670)
            served["greers_ferry.json"] = good670
            assertTrue(name, now { repo.dam("greers_ferry") }.let { !it.offline && it.value.current?.releaseCfs == 670.0 })
            served["greers_ferry.json"] = text
            assertTrue(name, now { repo.dam("greers_ferry") }.let { it.offline && it.value.current?.releaseCfs == 670.0 })
            assertEquals(name, good670, java.io.File(cache, "greers_ferry.json").readText())
        }
    }

    /** The worst of them: water released without generation, then a file that has lost the three flow figures. */
    @Test fun aLostFlowFigureDoesNotEndTheWarning() {
        val releasing = case("turbine 20, spillway 2000, no total")
        served["greers_ferry.json"] = releasing
        assertEquals(GenStatus.RELEASE, now { repo().dam("greers_ferry") }.value.genStatus())
        served["greers_ferry.json"] = reading(releasing) { it -= setOf("turbine_cfs", "spill_cfs", "release_cfs") }
        assertTrue(now { repo().dam("greers_ferry") }.let { it.offline && it.value.genStatus() == GenStatus.RELEASE })
        // The Corps' own way of saying "unknown" is a real answer and is saved.
        served["greers_ferry.json"] = reading(releasing) { m -> listOf("turbine_cfs", "spill_cfs", "release_cfs").forEach { m[it] = JsonNull } }
        assertTrue(now { repo().dam("greers_ferry") }.let { !it.offline && it.value.current?.turbineCfs == null })
    }

    /** B4-AND-02: the list of rivers and the other files, each with answers that lost something. */
    @Test fun otherFilesNeverLoseTheirSavedCopy() {
        val repo = repo(*(FeedWhole.DAMS + FeedWhole.WATERS).toTypedArray())
        val river = { d: JsonObject -> d["id"]!!.jsonPrimitive.content }
        fun check(path: String, good: String, vararg bad: String, ask: () -> FeedRepository.Read<*>?) {
            for (b in bad.toList() + listOf("{}", "[]", "null", "")) {
                served[path] = good
                assertTrue(path, ask()?.offline == false)
                served[path] = b
                java.io.File(cache, path.replace('/', '_')).setLastModified(1) // older than any limit, so the network is asked
                assertTrue("$path $b", ask()?.offline == true)
                assertEquals("$path $b", good, java.io.File(cache, path.replace('/', '_')).readText())
                served[path] = good
                assertTrue(path, java.io.File(cache, path.replace('/', '_')).setLastModified(1) && ask()?.offline == false)
            }
        }
        val index = resource("feed/index.json")!!
        check("index.json", index, """{"dams":[{"id":"greers_ferry"}]}""", edit(index) { i -> i["dams"] = JsonArray(i["dams"]!!.jsonArray.filter { river(it.jsonObject) != "norfork" }) },
            edit(index) { i -> i["dams"] = JsonArray(i["dams"]!!.jsonArray.map { JsonObject(it.jsonObject - "name") }) }, edit(index) { it -= "trout_waters" }) { now { repo.index() } }
        assertEquals(4, now { repo.index() }.value.dams.size)
        val map = resource("feed/maps/greers_ferry.json")!!
        check("maps/greers_ferry.json", map, resource("feed/maps/norfork.json")!!, edit(map) { it -= "riverLine" }, edit(map) { it["riverLine"] = json("[[1,2],[3,4]]") }, edit(map) { it["points"] = json("[]") }, edit(map) { it["bbox"] = json("[1]") }) { now { repo.jsonFile("maps/greers_ferry.json") } }
        assertEquals(412, now { repo.map("greers_ferry") }!!.riverLine.size)
        val wx = resource("feed/weather/greers_ferry.json")!!
        check("weather/greers_ferry.json", wx, edit(wx) { it -= "observation" }, edit(wx) { it["hourly"] = json("[]") }, edit(wx) { it["daily"] = json("""["broken"]""") }) { now { repo.weather("greers_ferry") } }
        check("gauges/07359002.json", gauge, gauge.replace("07359002", "07076000"), edit(gauge) { it["series"] = json("{}") }, edit(gauge) { it["series"] = json("""{"00060":[["x",1]]}""") }) { now { repo.gauge("07359002") } }
        val wt = resource("feed/water_temp/greers_ferry.json")!!
        check("water_temp/greers_ferry.json", wt, edit(wt) { it["sites"] = json("[]") }, resource("feed/water_temp/norfork.json")!!) { now { repo.waterTemp("greers_ferry") } }
        for ((path, part) in listOf("fishing/ouachita.json" to "regulations", "local/greers_ferry.json" to "emergency", "hatches/greers_ferry.json" to "hatches", "guides/greers_ferry.json" to "entries")) {
            val good = resource("feed/$path")!!
            check(path, good, edit(good) { it -= part }, edit(good) { it[part] = json("[]") }) { now { repo.jsonFile(path) } }
        }
        check("norfork_history.json", history, edit(history) { it["rows"] = json("[]") }, edit(history) { it["rows"] = json("""["broken"]""") }) { now { repo.jsonFile("norfork_history.json") } }
    }

    /** B4-AND-03: the failed update is still known after a restart inside the ten minutes in which the saved copy is opened
     *  without asking the network, which is also how the widget reads. A good answer clears it, for good. */
    @Test fun aFailedUpdateIsRememberedAfterARestart() {
        served["greers_ferry.json"] = good670
        served["gauges/07359002.json"] = gauge
        now { repo().index(); repo().dam("greers_ferry"); repo().gauge("07359002") }
        assertTrue(!now { repo().dam("greers_ferry", preferCache = true) }.offline)
        for (bad in listOf<String?>("{}", null)) {
            listOf("index.json", "greers_ferry.json").forEach { if (bad == null) served -= it else served[it] = bad }
            now { repo().index(); repo().dam("greers_ferry") }
            assertTrue("$bad", now { repo().index(preferCache = true) }.offline)
            assertTrue("$bad", now { repo().dam("greers_ferry", preferCache = true) }.let { it.offline && it.value.current?.releaseCfs == 670.0 })
            assertTrue("$bad: another file is not marked", !now { repo().gauge("07359002") }!!.offline)
        }
        served["greers_ferry.json"] = good670
        assertTrue(!now { repo().dam("greers_ferry") }.offline)
        assertTrue(!now { repo().dam("greers_ferry", preferCache = true) }.offline)
    }

    /** The same restart on the home screen. */
    @Test fun restartRightAfterAFailedUpdateSaysSaved() {
        served["greers_ferry.json"] = good670
        now { repo().index(); repo().dam("greers_ferry") }
        val index = served["index.json"]!!
        served["greers_ferry.json"] = "{}"
        now { repo().dam("greers_ferry") }
        served["index.json"] = index
        open()
        sees("670")
        sees(SAVED)
    }

    /** The other displays with readings: a river gauge and the weather whose own update failed. */
    @Test fun savedGaugeAndWeatherAreMarked() {
        served["gauges/07359002.json"] = gauge
        served["weather/greers_ferry.json"] = resource("feed/weather/greers_ferry.json")!!
        val r = repo()
        now { r.gauge("07359002"); r.weather("greers_ferry") }
        served.keys.removeAll { it.startsWith("gauges/") || it.startsWith("weather/") }
        cache.listFiles()!!.forEach { it.setLastModified(1) }
        compose.setContent {
            TailwatersTheme {
                androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.LocalRepo provides r) {
                    Surface(color = MaterialTheme.colorScheme.surface) {
                        Column {
                            com.crcaldwell.tailwater.ui.tabs.GaugesPanel(listOf(Json.parseToJsonElement("""{"usgs":"07359002","name":"Ouachita River at Remmel Dam"}""").jsonObject))
                            com.crcaldwell.tailwater.ui.tabs.WeatherTab("greers_ferry", null, null)
                        }
                    }
                }
            }
        }
        sees("815")
        sees("Next 7 days")
        compose.onAllNodes(hasText(SAVED)).assertCountEquals(2)
        shot("saved_gauge_and_weather")
    }

    /** Home card and panels of the waters without a schedule: every gauge value shows when it was measured, and an old one is marked. */
    private fun waters(newest: Long) {
        val file = com.crcaldwell.tailwater.data.GaugeFile(mapOf("00060" to listOf(listOf(newest.toDouble(), 815.0)), "00010" to listOf(listOf(newest.toDouble(), 9.5))))
        served["gauges/07359002.json"] = gauge.replace("1797977700", "$newest").replace("1797976800", "${newest - 900}")
        served["water_temp/ouachita.json"] = resource("feed/water_temp/ouachita.json")!!.replace(Regex("\"usgs\": ?\"[0-9]+\""), "\"usgs\":\"07359002\"")
        val r = repo()
        compose.setContent {
            TailwatersTheme {
                androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.LocalRepo provides r) {
                    Surface(color = MaterialTheme.colorScheme.surface) {
                        Column {
                            com.crcaldwell.tailwater.ui.TroutCard(com.crcaldwell.tailwater.data.TroutWater("ouachita", "Ouachita River", "Remmel Dam tailwater"), null, listOf(file), {})
                            com.crcaldwell.tailwater.ui.tabs.GaugesPanel(listOf(Json.parseToJsonElement("""{"usgs":"07359002","name":"Ouachita River at Remmel Dam"}""").jsonObject))
                            com.crcaldwell.tailwater.ui.tabs.WaterTempPanel("ouachita")
                        }
                    }
                }
            }
        }
    }
    @Test fun gaugeReadingsShowTheirTime() {
        waters(1797977700)
        sees("Measured 4:15 PM"); sees("Now"); never("Data delayed")
        shot("gauges_fresh")
    }
    @Test fun oldGaugeReadingsAreDelayed() {
        waters(1797977700 - 26 * 3600)
        sees("Data delayed · measured Dec 21, 2:15 PM"); sees("Last reading"); never("Now")
        assertTrue(compose.onAllNodes(hasText("Data delayed", substring = true)).fetchSemanticsNodes().size >= 3)
        shot("gauges_old")
    }

    /** A server in between can hand out an older copy; it never replaces a newer one. A saved time in the future holds nothing back. */
    @Test fun anOlderAnswerDoesNotReplaceANewerOne() {
        val repo = repo()
        fun made(t: String) = edit(good670) { it["generated_at"] = json("\"$t\"") }
        served["greers_ferry.json"] = good670
        now { repo.dam("greers_ferry") }
        served["greers_ferry.json"] = made("2026-12-22T22:20:00+00:00").replace("670", "9670")
        assertTrue(now { repo.dam("greers_ferry") }.let { it.offline && it.value.current?.releaseCfs == 670.0 })
        served["greers_ferry.json"] = made("2027-12-22T22:20:00+00:00")
        now { repo.dam("greers_ferry") }
        served["greers_ferry.json"] = good670
        assertTrue(!now { repo.dam("greers_ferry") }.offline)
        assertEquals(good670, java.io.File(cache, "greers_ferry.json").readText())
    }

    /** Levels are judged by the clock, each on its own: the reading is from 3 PM, the tailwater from noon and the lake from yesterday. */
    @Test fun oldLevelsDoNotStandBesideACurrentReading() {
        served["greers_ferry.json"] = case("5 PM: reading from 3 PM, tailwater from noon, lake from yesterday 3 PM")
        open()
        sees("No generation observed")
        never("455.2", "vs full")
        openRiver()
        never("455.24", "266.34", "vs. full pool")
        compose.onAllNodes(hasText("No recent reading")).assertCountEquals(2)
        shot("levels_old_now")
    }
    @Test fun aLateLakeLevelShowsItsTime() {
        served["greers_ferry.json"] = case("lake measured at 1 PM")
        open()
        sees("Data delayed · measured 1:00 PM")
        shot("levels_late_home")
        openRiver()
        sees("vs. full pool · Data delayed · measured 1:00 PM"); sees("266.34"); sees("Stage below the dam · Measured")
        shot("levels_late_now")
        now = Instant.parse("2026-12-23T00:01:00Z") // 6:01 PM: the screen changes by itself, without a new file
        compose.mainClock.advanceTimeBy(61_000L)
        sees("No recent reading"); never("266.34")
    }

    /** A saved weather report never passes for the present, and hours that are over are gone. */
    @Test fun savedWeatherSaysHowOldItIs() {
        fun at(h: Long) = now.plusSeconds(h * 3600)
        val wx = { seen: Long, made: Long? -> com.crcaldwell.tailwater.data.Weather(generatedAt = made?.let { at(-it).toString() }, observation = com.crcaldwell.tailwater.data.Observation(at(-seen).toString(), "Fair", com.crcaldwell.tailwater.data.Measure(10.0)),
            hourly = (-3L..0L).map { com.crcaldwell.tailwater.data.Period(startTime = at(it).toString(), temperature = 40, shortForecast = if (it < 0) "Past hour" else "Coming hour") },
            daily = listOf(-20L to "Yesterday", -8L to "Today", 4L to "Tonight").map { (h, n) -> com.crcaldwell.tailwater.data.Period(n, at(h).toString(), n != "Tonight", 40, "Clear") }) }
        var shown by androidx.compose.runtime.mutableStateOf(wx(1, 0))
        compose.setContent { TailwatersTheme { Column { com.crcaldwell.tailwater.ui.tabs.WeatherBody(shown, "greers_ferry", null) } } }
        sees("Right now"); sees("50°"); sees("Measured 4:00 PM"); sees("Coming hour"); never("Past hour", "Yesterday")
        shown = wx(5, 0)
        sees("Last observation"); sees("50°"); sees("Data delayed · measured noon"); never("Right now")
        shot("weather_old")
        shown = wx(30, 0)
        sees("No recent observation"); never("50°")
        // The forecast has an age of its own: when the report was made.
        shown = wx(1, 3)
        never("Data delayed · forecast from 2:00 PM")
        shown = wx(1, 5)
        sees("Right now"); sees("Coming hour"); compose.onAllNodesWithText("Data delayed · forecast from noon", substring = true).assertCountEquals(3)
        shot("forecast_old")
        for (made in listOf(25L, null)) { shown = wx(1, made); sees("50°"); sees("Forecast unavailable"); never("Coming hour", "Tonight", "Data delayed") }
    }

    /** Home and "Today and tomorrow" take figures and times from the forecast too. */
    @Test fun anOldForecastIsMarkedWhereverItIsUsed() {
        served["greers_ferry.json"] = case("forecast made 4 hours ago")
        open()
        sees("likely 1 unit · no confirmed schedule · delayed forecast from 1:00 PM")
        shot("forecast_old_home")
        openRiver()
        sees("(delayed forecast from 1:00 PM)")
        shot("forecast_old_now")
    }

    /** Our generation and rain forecast has an age of its own: when the feed was made. Days that are over are gone. */
    @Test fun theGenerationForecastSaysHowOldItIs() {
        val day = { d: String -> "{\"date\":\"$d\",\"p_generate\":0.8,\"likely_units\":[${(0..23).joinToString(",") { if (it == 19) "1" else "0" }}],\"p_on\":[${(0..23).joinToString(",") { "0.1" }}]}" }
        val dates = listOf("2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24")
        fun feed(hours: Long?) = edit(case("forecast made 4 hours ago")) {
            it["forecast"] = json(dates.map(day).toString())
            it["rain_forecast"] = json(dates.map { d -> "{\"date\":\"$d\",\"pop\":70,\"rain_in\":0.5}" }.toString())
            it["usace_release_forecast"] = json(dates.map { d -> "{\"date\":\"$d\",\"release_cfs\":4321,\"approx_unit_hours\":5}" }.toString())
            if (hours == null) it.remove("generated_at") else it["generated_at"] = json("\"${now.minusSeconds(hours * 3600)}\"")
        }.let { FeedCheck.parse(it, "greers_ferry") }
        var shown by androidx.compose.runtime.mutableStateOf(feed(1))
        compose.setContent { TailwatersTheme { Column(androidx.compose.ui.Modifier.verticalScroll(rememberScrollState())) { com.crcaldwell.tailwater.ui.tabs.GenerationTab(shown) } } }
        fun has(t: String) = compose.onAllNodes(hasText(t, substring = true)).fetchSemanticsNodes().isNotEmpty()
        assertTrue(has("70%")); assertTrue(has("4,321")); assertTrue(!has("Dec 21")); assertTrue(!has("Data delayed · forecast"))
        shown = feed(5); compose.waitForIdle()
        assertTrue(has("Data delayed · forecast from noon")); assertTrue(has("70%"))
        shot("generation_forecast_old")
        for (h in listOf(25L, null)) { shown = feed(h); compose.waitForIdle(); assertTrue(!has("70%") && !has("4,321") && !has("forecast from")); assertTrue(shown.outlookDays().isEmpty()) }
    }

    /** Two loads overlap (the timer and the refresh button): the one that started first and ends last does not change the screen. */
    @Test fun anOverlappingOlderLoadDoesNotReachTheScreen() {
        inPlace.background()
        served["greers_ferry.json"] = good670
        val slow = java.util.concurrent.CompletableFuture<Unit>()
        var maps = 0
        val repo = FeedRepository(cache, { url ->
            val path = url.removePrefix(FeedRepository.BASE)
            if (path.startsWith("maps/") && maps++ == 0) slow.get(20, java.util.concurrent.TimeUnit.SECONDS) // the first load has the older reading and waits for its map
            served[path] ?: error("HTTP 404 for $path")
        }, { alerts() }, setOf("greers_ferry"))
        lateinit var refresh: () -> Unit
        lateinit var state: () -> Double?
        compose.setContent { val h = com.crcaldwell.tailwater.ui.rememberRiver(repo, "greers_ferry"); refresh = h.refresh; state = { h.state.value?.feed?.current?.releaseCfs } }
        compose.waitUntil(15_000) { maps == 1 }
        served["greers_ferry.json"] = edit(good670) { it["generated_at"] = json("\"2026-12-22T22:55:00+00:00\"") }.replace("670", "9670")
        compose.runOnIdle { refresh() }
        compose.waitUntil(15_000) { state() == 9670.0 }
        slow.complete(Unit)
        Thread.sleep(500); compose.waitForIdle()
        assertEquals(9670.0, state())
    }

    /** R-04 on the screens: saved reading with its own time and the label, then an offline restart, then a good answer. */
    @Test fun savedDataSurvivesADamagedAnswer() {
        served["greers_ferry.json"] = good670
        open()
        sees("670")
        never(SAVED)
        served["greers_ferry.json"] = "{\"dam\":"
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees(SAVED)
        sees("670")
        sees("Observed: 4:00 PM")
        shot("saved_home")
        openRiver()
        sees(SAVED)
        sees("670")
        shot("saved_now")
        served["greers_ferry.json"] = good670.replace("670", "680")
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees("680")
        never(SAVED)
    }

    private fun warned(big: String? = null) {
        sees(SAFETY)
        compose.onAllNodes(hasText(SAFETY)).onFirst().assertIsDisplayed()
        big?.let { sees(it) }
    }

    /** W-02: the warning is on Home and on the flow and generation tabs for a valid zero, an old and a missing reading; the last two get a second one. */
    private fun warnsEverywhere(feed: String, name: String, big: String?) {
        served["greers_ferry.json"] = case(feed)
        open()
        warned(big)
        if (big == null) never(UNKNOWN_NOTE)
        shot("w02_${name}_home")
        openRiver()
        warned(big)
        for ((t, i) in listOf("Schedule" to 2, "Generation" to 3, "Lake" to 4)) {
            tab(t, i)
            warned(big)
            if (big == null) never(UNKNOWN_NOTE)
            shot("w02_${name}_${t.lowercase()}")
        }
    }
    @Test fun validZeroHasTheSafetyWarning() = warnsEverywhere("fresh zero", "zero", null)
    @Test fun oldReadingHasTheSafetyWarning() = warnsEverywhere("stale zero", "stale", "These are the last readings received. $UNKNOWN_NOTE")
    @Test fun missingReadingHasTheSafetyWarning() = warnsEverywhere("every reading null", "missing", UNKNOWN_NOTE)

    /** W-02 when nothing at all could be loaded. */
    @Test fun nothingLoadedHasTheSafetyWarning() {
        online = false
        open()
        sees("Couldn't load river data")
        warned(UNKNOWN_NOTE)
        shot("w02_nothing_home")
    }

    /** W-02 when the river's own file never arrives: its card and its page both say so. */
    @Test fun riverThatFailsHasTheSafetyWarning() {
        open()
        warned(UNKNOWN_NOTE)
        compose.onAllNodesWithText("Little Red River").onFirst().performClick()
        sees("Couldn't load river data")
        warned(UNKNOWN_NOTE)
        shot("w02_failed_river")
    }

    /** One river's answer is damaged and the other's is good: only the damaged one is marked. */
    @Test fun onlyTheDamagedRiverIsMarked() {
        served["index.json"] = """{"schema":1,"generated_at":"2026-12-22T22:50:00+00:00","dams":[{"id":"greers_ferry","name":"Greers Ferry","river":"Little Red River"},{"id":"bull_shoals","name":"Bull Shoals","river":"White River"}],"trout_waters":[]}"""
        served["greers_ferry.json"] = good670
        served["bull_shoals.json"] = good670.replace("greers_ferry", "bull_shoals").replace("Greers Ferry", "Bull Shoals").replace("Little Red River", "White River").replace("670", "890")
        open(setOf("greers_ferry", "bull_shoals"))
        sees("890")
        never(SAVED)
        served["greers_ferry.json"] = "{}"
        compose.mainClock.advanceTimeBy(11 * 60_000L)
        sees(SAVED)
        compose.onAllNodes(hasText(SAVED)).assertCountEquals(1)
        sees("670")
        shot("saved_one_of_two_home")
    }

    @Test fun savedDataSurvivesAnOfflineRestart() {
        val before = repo()
        served["greers_ferry.json"] = good670
        kotlinx.coroutines.runBlocking { before.index(); before.dam("greers_ferry") }
        served["greers_ferry.json"] = "<html>"
        kotlinx.coroutines.runBlocking { before.dam("greers_ferry") }
        cache.listFiles()!!.forEach { it.setLastModified(System.currentTimeMillis() - 3600_000L) }
        online = false
        open()
        sees(SAVED)
        sees("670")
        sees("Observed: 4:00 PM")
        shot("saved_offline_home")
    }

    /** B2-APL-04 on Android: a missing hour is a grey block, a measured zero is not, and a scheduled run doesn't hide it. */
    @Test fun missingHoursAreGreyInTheCharts() {
        val f = FeedCheck.parse(case("fresh zero"), "greers_ferry")
        val day = java.time.LocalDate.parse("2026-12-21")
        val run = List(24) { if (it in 6..8) 96.0 else 0.0 }
        var chart by mutableStateOf<@Composable () -> Unit>({})
        compose.setContent { TailwatersTheme { Surface(color = MaterialTheme.colorScheme.surface) { chart() } } }
        /** Which parts of the width hold solid grey, from 0 to 1. */
        fun grey(name: String, c: @Composable () -> Unit): List<Float> {
            chart = c
            compose.waitForIdle()
            shot("chart_$name")
            val view = (compose.onRoot().fetchSemanticsNode().root as androidx.compose.ui.platform.ViewRootForTest).view
            val px = android.graphics.Bitmap.createBitmap(view.width, view.height, android.graphics.Bitmap.Config.ARGB_8888).also { view.draw(android.graphics.Canvas(it)) }
            return (0 until px.width).filter { x -> (0 until px.height).count { y -> px.getPixel(x, y) == Tw.missing.toArgb() } > 80 * 3 }.map { it.toFloat() / px.width }
        }
        val all = run
        assertEquals(emptyList<Float>(), grey("schedule_full") { DayChart(f, day, run, all, null) })
        val some = grey("schedule_missing") { DayChart(f, day, run, all.mapIndexed { h, v -> if (h == 5 || h == 7) null else v }, null) } // a zero hour and one under a full-height run
        assertTrue(some.toString(), some.any { it in 0.27f..0.36f } && some.any { it in 0.36f..0.44f } && some.all { it in 0.27f..0.44f })
        sees("2 hours have no metered reading (narrow grey bars). That does not mean zero.")
        assertTrue(grey("schedule_hole") { DayChart(f, day, run.mapIndexed { h, v -> if (h == 12) null else v }, all, null) }.isNotEmpty())
        val t0 = Instant.parse("2026-12-20T06:00:00Z").toEpochMilli()
        val pts = List(48) { Pt(t0 + it * 3_600_000L, 455.0, if (it == 30) 96.0 else 0.0) }
        assertEquals(emptyList<Float>(), grey("lake_full") { GenBars(pts, true) })
        for (absent in listOf(false, true)) {
            val gap = pts.mapIndexedNotNull { i, p -> if (i !in 12..23) p else if (absent) null else p.copy(gen = null) }
            assertTrue("absent $absent", grey("lake_missing_$absent") { Column { GenBars(gap, true) } }.let { it.first() in 0.25f..0.4f && it.last() in 0.45f..0.6f })
            sees("12 hours are missing a generation reading (shown grey): Dec 20 noon to Dec 21 12am. That does not mean zero.")
        }
    }
}
