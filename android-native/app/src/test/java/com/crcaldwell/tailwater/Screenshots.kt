package com.crcaldwell.tailwater

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Surface
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Water
import androidx.compose.material.icons.outlined.Map
import androidx.compose.material.icons.outlined.Phishing
import androidx.compose.material.icons.outlined.WbCloudy
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.ui.DAM_TABS
import com.crcaldwell.tailwater.ui.HomeData
import com.crcaldwell.tailwater.ui.HomeRiver
import com.crcaldwell.tailwater.ui.HomeWater
import com.crcaldwell.tailwater.ui.WaterScreen
import com.crcaldwell.tailwater.ui.HomeScreen
import com.crcaldwell.tailwater.ui.Loadable
import com.crcaldwell.tailwater.ui.RiverData
import com.crcaldwell.tailwater.ui.RiverScreen
import com.crcaldwell.tailwater.ui.theme.TailwatersTheme
import com.github.takahirom.roborazzi.captureRoboImage
import kotlinx.coroutines.runBlocking
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.nio.file.Files
import java.time.Instant

/** Renders real screens from a saved copy of the feed, at Pixel 8 size. Output: app/build/outputs/roborazzi/. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w412dp-h2400dp-night-xxhdpi")
class Screenshots {
    @get:Rule(order = 0) val inPlace = InPlace()
    @get:Rule(order = 1) val compose = createComposeRule()

    private val repo = FeedRepository(Files.createTempDirectory("feed").toFile(), { url ->
        val path = url.removePrefix(FeedRepository.BASE)
        javaClass.classLoader!!.getResource("feed/$path")?.readText() ?: error("no fixture $path")
    }, { "{\"features\":[]}" })

    @Before fun freezeClock() {
        val gen = Regex("\"generated_at\":\\s*\"([^\"]+)\"").find(javaClass.classLoader!!.getResource("feed/index.json")!!.readText())!!.groupValues[1]
        Clock.now = { Instant.parse(gen.replace("+00:00", "Z")) }
    }

    private fun out(name: String) = "build/outputs/roborazzi/$name.png"

    @Test fun home() = homeShot("home")

    /** Tablet width: outline art moves to its own box at the right of each card. */
    @Test @Config(qualifiers = "w600dp-h1400dp-night-xhdpi") fun homeWide() = homeShot("home_wide")

    private fun homeShot(name: String) {
        val data = runBlocking {
            val idx = repo.index().value
            HomeData(idx.dams.map { HomeRiver(it, repo.dam(it.id).value, repo.map(it.id)) },
                idx.troutWaters.map { w -> val m = repo.map(w.id); HomeWater(w, m, m?.gauges.orEmpty().map { repo.gauge(it.usgs)?.value }) })
        }
        compose.setContent {
            TailwatersTheme {
                Surface(color = MaterialTheme.colorScheme.surface) {
                    HomeScreen(Loadable(data), "Updated 3 min ago", {}, {}, {}, {})
                }
            }
        }
        compose.onRoot().captureRoboImage(out(name))
    }

    private fun river(id: String, tab: String) {
        val d = runBlocking { RiverData(repo.dam(id).value, repo.map(id)) }
        compose.setContent {
            TailwatersTheme { androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.LocalRepo provides repo) { Surface(color = MaterialTheme.colorScheme.surface) { RiverScreen(id, tab, Loadable(d), {}, {}, {}) } } }
        }
        compose.waitForIdle()
        Thread.sleep(300)
        compose.mainClock.advanceTimeBy(1000)
        compose.onRoot().captureRoboImage(out("${id}_$tab"))
    }

    @Test fun whiteNow() = river("bull_shoals", "now")
    @Test fun littleRedNow() = river("greers_ferry", "now")
    @Test fun whiteWeather() = river("bull_shoals", "weather")

    /** Live NOAA MRMS radar (network): only when -Pradar=1 is set, as CI emulators may not reach NOAA. */
    @Test fun radarLive() {
        if (System.getProperty("radar") != "1") return
        val m = runBlocking { repo.map("bull_shoals") }
        compose.setContent { TailwatersTheme { Surface(color = MaterialTheme.colorScheme.surface) { Column { com.crcaldwell.tailwater.ui.tabs.RadarView(m) } } } }
        compose.waitUntil(30_000) { compose.onAllNodes(androidx.compose.ui.test.hasText("Latest", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        repeat(40) { Thread.sleep(250); compose.mainClock.advanceTimeBy(250) }
        compose.onRoot().captureRoboImage(out("radar_live"))
    }
    @Test fun whiteSchedule() = river("bull_shoals", "schedule")
    @Test fun whiteGeneration() = river("bull_shoals", "generation")
    @Test fun littleRedLake() = river("greers_ferry", "lake")
    @Test fun whiteData() = river("bull_shoals", "data")
    @Test fun littleRedReport() = river("greers_ferry", "report")
    @Test fun littleRedRegulations() = river("greers_ferry", "regulations")
    @Test fun littleRedResearch() = river("greers_ferry", "research")
    @Test fun littleRedMap() = river("greers_ferry", "map")

    private fun water(id: String, tab: String) {
        compose.setContent {
            TailwatersTheme { androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.LocalRepo provides repo) { Surface(color = MaterialTheme.colorScheme.surface) { WaterScreen(id, tab, {}, {}) } } }
        }
        compose.waitForIdle()
        Thread.sleep(500)
        compose.mainClock.advanceTimeBy(1000)
        compose.waitForIdle()
        compose.onRoot().captureRoboImage(out("water_${id}_$tab"))
    }

    @Test fun ouachitaNow() = water("ouachita", "now")
    @Test fun springRegulations() = water("spring_river", "regulations")
    @Test fun springMap() = water("spring_river", "map")
}
