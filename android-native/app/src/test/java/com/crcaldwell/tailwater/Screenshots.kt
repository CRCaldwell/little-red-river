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
import com.crcaldwell.tailwater.ui.HomeRiver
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
@Config(sdk = [35], qualifiers = "w412dp-h915dp-night-xxhdpi")
class Screenshots {
    @get:Rule val compose = createComposeRule()

    private val repo = FeedRepository(Files.createTempDirectory("feed").toFile(), { url ->
        val path = url.removePrefix(FeedRepository.BASE)
        javaClass.classLoader!!.getResource("feed/$path")?.readText() ?: error("no fixture $path")
    }, { "{\"features\":[]}" })

    @Before fun freezeClock() {
        val gen = Regex("\"generated_at\":\\s*\"([^\"]+)\"").find(javaClass.classLoader!!.getResource("feed/index.json")!!.readText())!!.groupValues[1]
        Clock.now = { Instant.parse(gen.replace("+00:00", "Z")) }
    }

    private fun out(name: String) = "build/outputs/roborazzi/$name.png"

    @Test fun home() {
        val rivers = runBlocking { repo.index().value.dams.map { HomeRiver(it, repo.dam(it.id).value, repo.map(it.id)) } }
        compose.setContent {
            TailwatersTheme {
                Surface(color = MaterialTheme.colorScheme.surface) {
                    Column(Modifier.fillMaxSize()) {
                        HomeScreen(Loadable(rivers), "Updated just now", {}, {}, {}, Modifier.weight(1f))
                        NavigationBar {
                            NavigationBarItem(true, {}, { Icon(Icons.Filled.Water, null) }, label = { Text("Rivers") })
                            NavigationBarItem(false, {}, { Icon(Icons.Outlined.Map, null) }, label = { Text("Maps") })
                            NavigationBarItem(false, {}, { Icon(Icons.Outlined.WbCloudy, null) }, label = { Text("Weather") })
                            NavigationBarItem(false, {}, { Icon(Icons.Outlined.Phishing, null) }, label = { Text("Fishing") })
                        }
                    }
                }
            }
        }
        compose.onRoot().captureRoboImage(out("home"))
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
    @Test fun whiteSchedule() = river("bull_shoals", "schedule")
    @Test fun whiteGeneration() = river("bull_shoals", "generation")
    @Test fun littleRedLake() = river("greers_ferry", "lake")
    @Test fun whiteData() = river("bull_shoals", "data")
    @Test fun littleRedReport() = river("greers_ferry", "report")
    @Test fun littleRedRegulations() = river("greers_ferry", "regulations")
    @Test fun littleRedResearch() = river("greers_ferry", "research")
    @Test fun littleRedMap() = river("greers_ferry", "map")
}
