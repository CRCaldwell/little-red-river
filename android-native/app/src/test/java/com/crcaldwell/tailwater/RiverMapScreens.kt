package com.crcaldwell.tailwater

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.setValue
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
    @get:Rule val compose = createComposeRule()
    private var change: (String, String) -> String = { _, t -> t }
    private val repo = FeedRepository(Files.createTempDirectory("feed").toFile(), { url -> change(url, load(url)) }, { "{\"features\":[]}" })
    private fun load(url: String) = javaClass.classLoader!!.getResource("feed/${url.removePrefix(FeedRepository.BASE)}")?.readText() ?: error("no fixture")
    @After fun clock() { Clock.now = { Instant.now() } }

    private var tick by mutableLongStateOf(0L)
    private val restore = StateRestorationTester(compose)
    private fun open(id: String = "bull_shoals", now: String = "2026-12-23T18:00:00Z", map: Boolean = true) {
        Clock.now = { Instant.parse(now) }
        val d = runBlocking { RiverData(repo.dam(id).value, repo.map(id)) }
        restore.setContent { TailwatersTheme { CompositionLocalProvider(LocalRepo provides repo, LocalTick provides tick) { Surface(color = MaterialTheme.colorScheme.surface) { RiverScreen(id, "map", Loadable(d), {}, {}, {}) } } } }
        if (map) compose.waitUntil(10_000) { compose.onAllNodesWithContentDescription("map. The places", substring = true).fetchSemanticsNodes().isNotEmpty() }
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
        assert(has("New spot")); compose.onNodeWithText("Save").performScrollTo().performClick(); settle(); assert(!has("New spot"))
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
}
