package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Phishing
import androidx.compose.material.icons.filled.Water
import androidx.compose.material.icons.outlined.Map
import androidx.compose.material.icons.outlined.Phishing
import androidx.compose.material.icons.outlined.WbCloudy
import androidx.compose.material.icons.filled.WbCloudy
import androidx.compose.material.icons.outlined.Water
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.data.ago
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Bottom destinations. Maps, Weather and Fishing pick a river, then open that river's tab. */
private val DESTS = listOf(
    Triple("rivers", "Rivers", Icons.Filled.Water to Icons.Outlined.Water),
    Triple("map", "Maps", Icons.Filled.Map to Icons.Outlined.Map),
    Triple("weather", "Weather", Icons.Filled.WbCloudy to Icons.Outlined.WbCloudy),
    Triple("report", "Fishing", Icons.Filled.Phishing to Icons.Outlined.Phishing),
)

@Composable
fun App(repo: FeedRepository, modifier: Modifier = Modifier) {
    val nav = rememberNavController()
    NavHost(nav, startDestination = "home", modifier = modifier) {
        composable("home") {
            var dest by rememberSaveable { mutableIntStateOf(0) }
            val home = rememberHome(repo)
            Column(Modifier.fillMaxSize()) {
                if (dest == 0) {
                    HomeScreen(home.state, home.updated, home.refresh, onOpen = { nav.navigate("river/$it/now") }, onOpenWater = { nav.navigate("water/$it/now") }, onAbout = { nav.navigate("about") }, modifier = Modifier.weight(1f))
                } else {
                    PickRiverScreen(DESTS[dest].second, home.state, onOpenWater = { nav.navigate("water/$it/${if (DESTS[dest].first == "report") "report" else DESTS[dest].first}") }, onOpen = { nav.navigate("river/$it/${DESTS[dest].first}") }, modifier = Modifier.weight(1f))
                }
                NavigationBar {
                    DESTS.forEachIndexed { i, (_, label, icons) ->
                        NavigationBarItem(selected = dest == i, onClick = { dest = i },
                            icon = { Icon(if (dest == i) icons.first else icons.second, null) }, label = { Text(label) })
                    }
                }
            }
        }
        composable("river/{id}/{tab}", arguments = listOf(navArgument("id") { type = NavType.StringType }, navArgument("tab") { type = NavType.StringType })) { e ->
            val id = e.arguments?.getString("id") ?: return@composable
            var tab by rememberSaveable { mutableStateOf(e.arguments?.getString("tab") ?: "now") }
            val river = rememberRiver(repo, id)
            RiverScreen(id, tab, river.state, onTab = { tab = it }, onBack = { nav.popBackStack() }, onRefresh = river.refresh)
        }
        composable("water/{id}/{tab}") { e ->
            val id = e.arguments?.getString("id") ?: return@composable
            var tab by rememberSaveable { mutableStateOf(e.arguments?.getString("tab") ?: "now") }
            WaterScreen(id, tab, onTab = { tab = it }, onBack = { nav.popBackStack() })
        }
        composable("about") { AboutScreen(onBack = { nav.popBackStack() }) }
    }
}

class Holder<T>(val state: Loadable<T>, val updated: String, val refresh: () -> Unit)

/** Loads the home list; refreshes every 10 minutes while open, like the other apps. */
@Composable
fun rememberHome(repo: FeedRepository): Holder<HomeData> {
    var state by remember { mutableStateOf(Loadable<HomeData>()) }
    var updatedAt by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    suspend fun load(preferCache: Boolean) {
        state = state.copy(refreshing = state.value != null)
        try {
            val idx = repo.index(preferCache)
            val rivers = kotlinx.coroutines.coroutineScope {
                idx.value.dams.map { d ->
                    async { HomeRiver(d, runCatching { repo.dam(d.id, preferCache) }.getOrNull()?.value, repo.map(d.id)) }
                }.awaitAll()
            }
            val waters = kotlinx.coroutines.coroutineScope {
                idx.value.troutWaters.map { w ->
                    async {
                        val m = repo.map(w.id)
                        HomeWater(w, m, m?.gauges?.map { g -> repo.gauge(g.usgs) } ?: emptyList())
                    }
                }.awaitAll()
            }
            updatedAt = idx.value.generatedAt
            state = Loadable(HomeData(rivers, waters), offline = idx.offline)
        } catch (e: Exception) {
            state = state.copy(refreshing = false, error = if (state.value == null) (e.message ?: "Network error") else null)
        }
    }
    LaunchedEffect(Unit) {
        load(true)
        while (true) { delay(10 * 60_000L); load(false) }
    }
    return Holder(state, updatedAt?.let { "Updated ${ago(it)}" } ?: "", { scope.launch { load(false) } })
}

@Composable
fun rememberRiver(repo: FeedRepository, id: String): Holder<RiverData> {
    var state by remember(id) { mutableStateOf(Loadable<RiverData>()) }
    val scope = rememberCoroutineScope()
    suspend fun load(preferCache: Boolean) {
        state = state.copy(refreshing = state.value != null)
        try {
            val f = repo.dam(id, preferCache)
            state = Loadable(RiverData(f.value, repo.map(id)), offline = f.offline)
        } catch (e: Exception) {
            state = state.copy(refreshing = false, error = if (state.value == null) (e.message ?: "Network error") else null)
        }
    }
    LaunchedEffect(id) {
        load(true)
        while (true) { delay(10 * 60_000L); load(false) }
    }
    return Holder(state, "", { scope.launch { load(false) } })
}
