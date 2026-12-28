package com.crcaldwell.tailwater

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.platform.ViewConfiguration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.test.junit4.StateRestorationTester
import com.crcaldwell.tailwater.ui.LocalTick
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.data.RiverChart
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import com.crcaldwell.tailwater.ui.RiverData
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.Loadable
import com.crcaldwell.tailwater.ui.RiverScreen
import com.crcaldwell.tailwater.ui.theme.TailwatersTheme
import com.github.takahirom.roborazzi.captureRoboImage
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.nio.file.Files
import java.time.Instant

/** The river map on the real screen: what shows, and what a tap, a list row, a drag and a saved spot do. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w412dp-h915dp-notnight-xhdpi")
class RiverMapScreens {
    @get:Rule(order = 0) val inPlace = InPlace()
    @get:Rule(order = 1) val compose = createComposeRule()
    private var change: (String, String) -> String = { _, t -> t }
    private val repo = FeedRepository(Files.createTempDirectory("feed").toFile(), { url -> change(url, load(url)) }, { "{\"features\":[]}" })
    private fun load(url: String) = javaClass.classLoader!!.getResource("feed/${url.removePrefix(FeedRepository.BASE)}")?.readText() ?: error("no fixture")
    @After fun clock() { Clock.now = { Instant.now() } }

    private var tick by mutableLongStateOf(0L)
    private val restore = StateRestorationTester(compose)
    /** A page on a real phone scrolls after 8 dp; the test phone waits for 16, which hides a map that gives its slides away. */
    private fun realFinger(c: ViewConfiguration) = object : ViewConfiguration by c { override val touchSlop = compose.density.run { 8.dp.toPx() } }
    private fun open(id: String = "bull_shoals", now: String = "2026-12-23T18:00:00Z", map: Boolean = true) {
        Clock.now = { Instant.parse(now) }
        val d = runBlocking { RiverData(repo.dam(id).value, repo.map(id)) }
        restore.setContent { TailwatersTheme { CompositionLocalProvider(LocalRepo provides repo, LocalTick provides tick, LocalViewConfiguration provides realFinger(LocalViewConfiguration.current)) { Surface(color = MaterialTheme.colorScheme.surface) { RiverScreen(id, "map", Loadable(d), {}, {}, {}) } } } }
        // Long, because the first test also starts the test phone, on a machine that builds the release app at the same time.
        if (map) compose.waitUntil(60_000) { compose.onAllNodesWithContentDescription("map. The places", substring = true).fetchSemanticsNodes().isNotEmpty() }
        settle()
    }
    private fun settle() { compose.mainClock.advanceTimeBy(1000); compose.waitForIdle() }
    private fun shot(n: String) = compose.onRoot().captureRoboImage("build/outputs/roborazzi/rivermap_$n.png")
    private val map get() = compose.onNodeWithContentDescription("map. The places", substring = true)
    private fun has(t: String) = compose.onAllNodesWithText(t, substring = true).fetchSemanticsNodes().isNotEmpty()

    @Test fun day() { open(); shot("day"); compose.onNodeWithText("Dam to Cotter").performClick(); settle(); shot("day_stretch") }
    @Test @Config(qualifiers = "w412dp-h915dp-night-xhdpi") fun night() { open(); compose.onNodeWithText("Dam to Cotter").performClick(); settle(); shot("night_stretch") }
    @Test @Config(qualifiers = "w820dp-h1180dp-notnight-xhdpi") fun tablet() { open(); row("State Park Trout Dock"); shot("tablet_card") }

    private fun row(name: String) { compose.onAllNodes(hasText(name) and hasClickAction()).onLast().performScrollTo().performClick(); settle() }

    @Test fun listRowOpensTheCardAndTheClosureIsStated() {
        open(); row("State Park Trout Dock"); shot("dock")
        assert(has("At or near the edge of, in force today")) { "closure missing on the dock's card" }
        compose.onAllNodes(hasText("Closed to fishing and wading (Nov 1-Jan 31)") and hasClickAction()).onFirst().performScrollTo().performClick(); settle(); shot("closure")
        assert(has("In force today, through January 31.")); assert(has("The same water at another time of year"))
        compose.onNodeWithContentDescription("Close").performClick(); settle()
        assert(!has("Seasonal closure"))
    }
    @Test fun summerShowsCatchAndReleaseInstead() {
        open(now = "2026-06-15T18:00:00Z"); compose.onAllNodes(hasText("Closed to fishing and wading (Nov 1-Jan 31)") and hasClickAction()).onLast().performScrollTo().performClick(); settle(); shot("summer")
        assert(has("Not in force today. Starts November 1."))
    }
    @Test fun dragAndPinchKeepTheMapAndEmptyTapCloses() {
        open(); row("Wildcat Shoals Access")
        map.performTouchInput { swipe(Offset(centerX, height * .2f), Offset(centerX - 200, height * .3f), 200) }; settle()
        map.performTouchInput { pinch(Offset(centerX - 40, height * .25f), Offset(centerX - 120, height * .25f), Offset(centerX + 40, height * .25f), Offset(centerX + 120, height * .25f), 300) }; settle(); shot("pinched")
        assert(has("Suggest a correction"))
        compose.onNodeWithContentDescription("Close").performClick(); compose.onNodeWithContentDescription("Show the whole river").performClick(); settle()
        assert(!has("Suggest a correction"))
    }
    @Test fun longPressSavesASpotAndFullScreenWorks() {
        open(); map.performTouchInput { longClick(Offset(centerX * .6f, height * .3f), 900) }; settle(); shot("pin")
        assert(has("Spot saved")); compose.onNodeWithText("Done").assertIsDisplayed().performClick(); settle(); assert(!has("Spot saved"))
        compose.onNodeWithContentDescription("Fill the screen").performClick(); settle(); compose.onNodeWithContentDescription("Leave full screen").performClick(); settle()
        compose.onNodeWithContentDescription("Fill the screen").assertExists()
    }
    @Test fun aMapLeftOpenPastMidnightShowsTheNewDaysRule() {
        open(now = "2027-02-01T05:58:00Z")
        compose.onNodeWithText("Closed today: about mile", substring = true).performClick(); settle()
        assert(has("In force today, through January 31."))
        Clock.now = { Instant.parse("2027-02-01T06:01:00Z") }; tick++; settle()
        assert(!has("Closed today")); assert(!has("In force today, through January 31.")); assert(has("Not in force today. Starts November 1."))
    }
    @Test fun turningThePhoneKeepsTheOpenCardAndCoordinatesCanBeCopied() {
        open(); row("Red's Landing Access"); shot("gps")
        assert(has("50.5 river miles below Bull Shoals Dam")); assert(has("36.16070, -92.25510"))
        compose.onNodeWithText("Copy").performScrollTo().performClick(); settle(); assert(has("Copied"))
        restore.emulateSavedInstanceStateRestore()
        compose.waitUntil(10_000) { has("36.16070, -92.25510") }
    }
    @Test fun theYearRoundClosureHasItsOwnCard() {
        open(); row("No fishing within 100 yards of the dam"); shot("year")
        assert(has("Closed all year")); assert(has("Right next to it, in force today"))
    }
    @Test @Config(qualifiers = "w820dp-h1180dp-notnight-xhdpi") fun closuresAtTheOtherDams() { open("greers_ferry"); row("No fishing within 100 yards of the dam"); shot("year_greers") }
    @Test @Config(qualifiers = "w820dp-h1180dp-notnight-xhdpi") fun closureAtNorfork() { open("norfork"); row("No fishing within 100 yards of the dam"); shot("year_norfork") }
    @Test fun winterClosureCloseUp() {
        open(); row("State Park Trout Dock"); repeat(4) { compose.onNodeWithContentDescription("Zoom in").performClick(); settle() }
        row("State Park Trout Dock"); shot("closeup")
    }
    @Test fun directionsOnlyToAPublishedPlaceYouCanDriveTo() {
        open(); row("State Park Trout Dock")
        assert(!has("Directions")); assert(has("No driving directions: this position is our estimate")); assert(has("· approximate"))
        compose.onNodeWithContentDescription("Close").performClick(); settle(); row("Red's Landing Access"); assert(has("Directions"))
    }
    @Test fun anotherRiversFileIsNoMap() {
        change = { url, t -> if (url.endsWith("maps/bull_shoals.json")) load(url.replace("bull_shoals", "norfork")) else t }
        open(map = false); compose.waitUntil(10_000) { has("Map unavailable right now.") }
    }
    @Test fun aClosureWithUnreadableDatesIsShownAsClosed() {
        change = { url, t -> if (url.endsWith("maps/bull_shoals.json")) t.replace(Regex("\"season\":\\s*\\[\\s*\"11-01\",\\s*\"01-31\"\\s*]"), "\"season\":[\"02-30\",\"02-31\"]") else t }
        open(now = "2026-06-15T18:00:00Z"); assert(has("We could not read its dates, so treat it as closed."))
    }
    @Test fun theClosureEndsAtMidnightItself() {
        open(now = "2027-02-01T05:59:58Z"); assert(has("Closed today"))
        Clock.now = { Instant.parse("2027-02-01T06:00:00Z") }; compose.mainClock.advanceTimeBy(3000); compose.waitForIdle(); assert(!has("Closed today"))
    }

    // ---------- real taps on the drawing itself ----------
    private fun chart(id: String): RiverChart.Scene {
        fun json(p: String) = Json.parseToJsonElement(javaClass.classLoader!!.getResource(p)!!.readText()).jsonObject
        return RiverChart.scene(json("feed/maps/$id.json"), Json.parseToJsonElement(java.io.File("src/main/assets/rivers/$id.json").readText()).jsonObject)!!
    }
    /** Where a spot of the river is drawn, in the map's own pixels, when a whole river or stretch is showing. */
    private fun drawn(s: RiverChart.Scene, p: RiverChart.P, line: List<RiverChart.P>): Offset {
        val box = map.fetchSemanticsNode().size; val d = compose.density.density; val w = box.width / d.toDouble(); val h = box.height / d.toDouble()
        val v = RiverChart.fit(line, w, h)
        return Offset((((p.x - v.x) * v.s + w / 2) * d).toFloat(), (((p.y - v.y) * v.s + h / 2) * d).toFloat())
    }
    /** As a person would: scroll until the map is on the screen, then touch it. */
    private fun tap(at: Offset) { map.performScrollTo(); settle(); map.performTouchInput { click(at) }; settle() }

    private fun card() = compose.onAllNodesWithContentDescription("Close").fetchSemanticsNodes().isNotEmpty()

    @Test fun aTapOnTheMapOpensWhatIsThereAndATapOnLandClosesIt() {
        open(); val s = chart("bull_shoals"); val part = s.sections.first { it.name == "Dam to Cotter" }; val line = RiverChart.stretch(s, part.from, part.to)
        compose.onNodeWithText("Dam to Cotter").performClick(); settle()
        val ramp = s.places.first { it.name == "Wildcat Shoals Access" }
        tap(drawn(s, ramp.at!!, line)); shot("tap_ramp"); assert(card() && has("Boat ramp ·") && has("Wildcat Shoals Access")) { "a tap on a ramp opened nothing" }
        val d = compose.density.density; tap(Offset(100 * d, 210 * d)); shot("tap_land"); assert(!card()) { "a tap on land did not close the card" }
        compose.onNodeWithText("Dam to Cotter").performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.OnClick); settle()   // it has scrolled out of sight by now
        val shut = s.areas.first { it.kind == "closed" && it.season != null }
        compose.onNodeWithContentDescription("Fill the screen").performScrollTo().performClick(); settle()   // on the page, ramps cover the whole band at this scale
        // Just below the dam, where neither a ramp's symbol nor the save button covers the band at this scale.
        val dam = drawn(s, s.dam!!, line); val band = shut.pts.map { drawn(s, it, line) }.first { (it - dam).getDistance() > 14 * d && it.y > 54 * d && s.places.none { p -> p.at?.let { a -> (drawn(s, a, line) - it).getDistance() < 20 * d } ?: false } }; map.performTouchInput { click(band) }; settle(); shot("tap_closure"); assert(card() && has("Seasonal closure ·") && has("In force today, through January 31.")) { "a tap on the closure opened nothing" }
    }
    private fun tapCreek(name: String) {
        val s = chart("norfork"); val pts = s.creeks.first { it.name == name }.pts; val box = s.river
        // The spot on the creek that is farthest from the river, inside the map and clear of its buttons.
        val at = pts.map { it to drawn(s, it, box) }.filter { (_, o) -> o.x > 30 && o.x < map.fetchSemanticsNode().size.width * 0.8f && o.y > 100 && o.y < map.fetchSemanticsNode().size.height * 0.9f }
            .maxBy { (p, _) -> s.river.minOf { kotlin.math.hypot(it.x - p.x, it.y - p.y) } }.second
        tap(at)
    }
    @Test fun aTapOnACreekOpensIt() { open("norfork"); tapCreek("Otter Creek"); shot("tap_creek"); assert(card() && has("Creek · meets the North Fork River")) { "a tap on a creek opened nothing" } }
    @Test fun aTapOnDryRunCreekShowsItsYouthRule() {
        open("norfork"); shot("norfork"); assert(compose.onAllNodesWithText("Dry Creek").fetchSemanticsNodes().isEmpty())
        tapCreek("Dry Run Creek"); shot("tap_dry_run"); assert(card() && has("Youth and mobility-impaired anglers only.") && has("Youth")) { "a tap on Dry Run Creek did not show its rule" }
    }
    @Test fun theClosedTodayNoteBringsTheClosureClose() {
        open(); assert(has("5 mi")); compose.onNodeWithText("Closed today:", substring = true).performClick(); settle(); shot("tap_closed_today")
        assert(card() && has("In force today, through January 31."))
        compose.onNodeWithContentDescription("Close").performClick(); settle(); assert(has("0.25 mi") || has("0.5 mi")) { "still showing the whole river" }
    }
    @Test fun aLongPressSavesTheSpotUnderTheFinger() {
        open(); val s = chart("bull_shoals"); val want = s.places.first { it.name == "Buffalo City Access" }.at!!
        map.performScrollTo(); settle(); map.performTouchInput { longClick(drawn(s, want, s.river), 900) }; settle()
        val ctx = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val pin = com.crcaldwell.tailwater.ui.tabs.loadPins(ctx, "bull_shoals").last(); val got = s.w(pin.lon, pin.lat)
        assert(kotlin.math.hypot(got.x - want.x, got.y - want.y) < 400) { "saved ${kotlin.math.hypot(got.x - want.x, got.y - want.y)} m from the finger" }
    }

    // ---------- saving a spot with a finger that is never quite still ----------
    private fun saved() = com.crcaldwell.tailwater.ui.tabs.loadPins(androidx.test.core.app.ApplicationProvider.getApplicationContext(), "norfork")
    private fun finger(at: Offset, slip: Float, ms: Long) {
        map.performScrollTo(); settle(); val d = compose.density.density
        map.performTouchInput { down(at); advanceEventTime(30); moveBy(Offset(slip * d, 0f)); advanceEventTime(ms); up() }; settle()
    }
    private val land get() = map.fetchSemanticsNode().size.let { Offset(it.width * .7f, it.height * .85f) }   // nothing to open here

    @Test fun theButtonThenATapThatSlipsSavesASpot() {
        open("norfork"); compose.onNodeWithText("Save a spot").performClick(); settle(); assert(has("Now tap the map"))
        finger(land, 13f, 60); shot("save_button"); assert(saved().size == 1); compose.onNodeWithText("Done").assertIsDisplayed()
    }
    @Test fun aHoldThatDriftsSavesASpot() { open("norfork"); finger(land, 8f, 900); assert(saved().size == 1) }
    /** A slide slower than the slack and longer than a hold: the page must not take it, nor the hold save a spot. */
    private fun slowSlide() {
        map.performScrollTo(); settle(); val d = compose.density.density; val before = map.fetchSemanticsNode().positionInRoot
        map.performTouchInput { down(land); repeat(40) { advanceEventTime(25); moveBy(Offset(0f, -1.5f * d)) }; up() }; settle()
        assert(map.fetchSemanticsNode().positionInRoot == before) { "the page moved instead of the map" }
        assert(saved().isEmpty() && !has("Save this spot?")) { "a slide saved a spot" }
    }
    @Test fun aSlowSlideMovesOnlyTheMap() { open("norfork"); slowSlide() }
    @Test fun aSlowSlideWithTheButtonOnMovesOnlyTheMap() { open("norfork"); compose.onNodeWithText("Save a spot").performClick(); settle(); slowSlide(); assert(has("Now tap the map")) }
    /** A finger on the map moves the map, so the page needs room beside it, above or below, to be scrolled by. */
    @Test fun theMapLeavesRoomToScrollThePage() {
        open("norfork"); map.performScrollTo(); settle(); shot("room")
        val page = compose.onNode(hasScrollAction() and hasAnyDescendant(hasContentDescription("map. The places", substring = true))).fetchSemanticsNode().boundsInRoot
        val free = page.height - map.fetchSemanticsNode().size.height
        assert(free > page.height / 4) { "only $free of ${page.height} px are free" }
    }
    @Test fun aSlideSavesNothing() { open("norfork"); finger(land, 60f, 900); assert(saved().isEmpty()); assert(!has("Save this spot?")) }
    @Test fun aTapOnOpenMapOffersAndTheNoteIsKeptAsTyped() {
        open("norfork"); finger(land, 0f, 60); shot("save_offer"); assert(has("Save this spot?") && saved().isEmpty())
        compose.onNodeWithText("Save").assertIsDisplayed().performClick(); settle(); assert(saved().size == 1 && has("Spot saved"))
        compose.onNode(hasText("My spot") and hasSetTextAction()).performTextReplacement("Gravel bar"); compose.onAllNodes(hasSetTextAction()).onLast().performScrollTo().performTextInput("Sowbugs"); settle()
        compose.onNodeWithContentDescription("Close").performScrollTo().performClick(); settle()
        assert(saved().single().let { it.name == "Gravel bar" && it.note == "Sowbugs" }) { "closing the card lost ${saved()}" }
    }
    @Test fun theSaveButtonIsNeverUnderACard() {
        open("norfork"); row("Otter Creek"); map.performScrollTo(); settle()
        compose.onNodeWithText("Save a spot").assertIsDisplayed().performClick(); settle(); assert(!card()); finger(land, 0f, 60); assert(saved().size == 1)
    }
}
