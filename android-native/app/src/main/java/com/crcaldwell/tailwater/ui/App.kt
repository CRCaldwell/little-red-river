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
import kotlinx.coroutines.launch

@Composable
fun App(repo: FeedRepository, modifier: Modifier = Modifier) {
    val nav = rememberNavController()
    androidx.compose.runtime.CompositionLocalProvider(LocalTick provides rememberMinuteTick()) {
    NavHost(nav, startDestination = "home", modifier = modifier) {
        composable("home") {
            val home = rememberHome(repo)
            HomeScreen(home.state, home.updated, home.refresh, onOpen = { nav.navigate("river/$it/now") }, onOpenWater = { nav.navigate("water/$it/now") }, onAbout = { nav.navigate("about") })
        }
        composable("river/{id}/{tab}", arguments = listOf(navArgument("id") { type = NavType.StringType }, navArgument("tab") { type = NavType.StringType })) { e ->
            val id = e.arguments?.getString("id") ?: return@composable
            var tab by rememberSaveable { mutableStateOf(e.arguments?.getString("tab") ?: "now") }
            val river = rememberRiver(repo, id)
            var refreshes by remember(id) { androidx.compose.runtime.mutableIntStateOf(0) }
            androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.tabs.LocalOpenRiver provides { rid, t ->
                nav.navigate("river/$rid/$t") { popUpTo("river/{id}/{tab}") { inclusive = true } }
            }, LocalRefresh provides refreshes) {
                RiverScreen(id, tab, river.state, onTab = { tab = it }, onBack = { nav.popBackStack() }, onRefresh = { refreshes++; river.refresh() })
            }
        }
        composable("water/{id}/{tab}") { e ->
            val id = e.arguments?.getString("id") ?: return@composable
            var tab by rememberSaveable { mutableStateOf(e.arguments?.getString("tab") ?: "now") }
            WaterScreen(id, tab, onTab = { tab = it }, onBack = { nav.popBackStack() })
        }
        composable("about") { AboutScreen(onBack = { nav.popBackStack() }) }
    }
    }
}

class Holder<T>(val state: Loadable<T>, val updated: String, val refresh: () -> Unit)

/** Loads the home list; refreshes every 10 minutes while open, like the other apps. */
@Composable
fun rememberHome(repo: FeedRepository): Holder<HomeData> {
    var state by remember { mutableStateOf(Loadable<HomeData>()) }
    var updatedAt by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val turn = remember { java.util.concurrent.atomic.AtomicInteger() }
    suspend fun load(preferCache: Boolean) {
        // Loads can overlap (the ten-minute timer and the refresh button). Only the one that started last may change the screen,
        // so an older answer that arrives late never takes the place of a newer one.
        val mine = turn.incrementAndGet()
        state = state.copy(refreshing = state.value != null)
        try {
            val idx = repo.index(preferCache)
            val rivers = kotlinx.coroutines.coroutineScope {
                idx.value.dams.map { d ->
                    async { val f = runCatching { repo.dam(d.id, preferCache) }.getOrNull(); HomeRiver(d, f?.value, repo.map(d.id), f?.offline == true) }
                }.awaitAll()
            }
            val waters = kotlinx.coroutines.coroutineScope {
                idx.value.troutWaters.map { w ->
                    async {
                        val m = repo.map(w.id)
                        val gauges = m?.gauges.orEmpty().map { g -> repo.gauge(g.usgs) }
                        HomeWater(w, m, gauges.map { it?.value }, gauges.any { it?.offline == true })
                    }
                }.awaitAll()
            }
            if (mine != turn.get()) return
            updatedAt = idx.value.generatedAt
            state = Loadable(HomeData(rivers, waters), offline = idx.offline)
        } catch (e: Exception) {
            if (mine == turn.get()) state = state.copy(refreshing = false, error = if (state.value == null) (e.message ?: "Network error") else null)
        }
    }
    RefreshLoop(Unit) { load(it) }
    LocalTick.current
    return Holder(state, updatedAt?.let { "Feed updated ${ago(it)}" } ?: "", { scope.launch { load(false) } })
}

@Composable
fun rememberRiver(repo: FeedRepository, id: String): Holder<RiverData> {
    var state by remember(id) { mutableStateOf(Loadable<RiverData>()) }
    val scope = rememberCoroutineScope()
    val turn = remember(id) { java.util.concurrent.atomic.AtomicInteger() }
    suspend fun load(preferCache: Boolean) {
        // Loads can overlap (the ten-minute timer and the refresh button). Only the one that started last may change the screen,
        // so an older answer that arrives late never takes the place of a newer one.
        val mine = turn.incrementAndGet()
        state = state.copy(refreshing = state.value != null)
        try {
            val f = repo.dam(id, preferCache)
            val next = Loadable(RiverData(f.value, repo.map(id)), offline = f.offline)
            if (mine == turn.get()) state = next
        } catch (e: Exception) {
            if (mine == turn.get()) state = state.copy(refreshing = false, offline = true, error = if (state.value == null) (e.message ?: "Network error") else null)
        }
    }
    RefreshLoop(id) { load(it) }
    return Holder(state, "", { scope.launch { load(false) } })
}
