package com.crcaldwell.tailwater.ui.tabs

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CloseFullscreen
import androidx.compose.material.icons.filled.OpenInFull
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Call
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.Waves
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.DontMemoize
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.RiverChart
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.arr
import com.crcaldwell.tailwater.data.currentForPin
import com.crcaldwell.tailwater.data.levels
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.data.strings
import com.crcaldwell.tailwater.ui.LocalPage
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.LocalTick
import com.crcaldwell.tailwater.ui.components.NoteText
import com.crcaldwell.tailwater.ui.components.panel
import com.crcaldwell.tailwater.ui.theme.Serif
import com.crcaldwell.tailwater.ui.theme.Tw
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private fun coord(e: JsonElement?): Pair<Double, Double>? {
    val a = e as? JsonArray ?: return null
    val x = (a.getOrNull(0) as? JsonPrimitive)?.content?.toDoubleOrNull() ?: return null
    val y = (a.getOrNull(1) as? JsonPrimitive)?.content?.toDoubleOrNull() ?: return null
    return x to y
}
private fun line(e: JsonElement?): List<Pair<Double, Double>> = e.arr().mapNotNull { coord(it) }

/** Private saved spots, kept only on this phone (same fields as the web app's pins). */
data class Pin(
    val name: String, val note: String, val lat: Double, val lon: Double,
    val at: String? = null, val mile: Double? = null, val release: Double? = null, val units: Double? = null, val lake: Double? = null,
)

internal fun loadPins(ctx: Context, id: String): List<Pin> = runCatching {
    val t = ctx.getSharedPreferences("pins", Context.MODE_PRIVATE).getString(id, null) ?: return emptyList()
    com.crcaldwell.tailwater.data.FeedRepository.json.parseToJsonElement(t).arr().objs().map {
        Pin(it.s("name") ?: "My spot", it.s("note") ?: "", it.d("lat") ?: 0.0, it.d("lon") ?: 0.0, it.s("at"), it.d("mile"), it.d("release"), it.d("units"), it.d("lake"))
    }
}.getOrDefault(emptyList())

private fun savePins(ctx: Context, id: String, pins: List<Pin>) {
    val j = buildJsonArray {
        pins.forEach { p ->
            add(buildJsonObject {
                put("name", p.name); put("note", p.note); put("lat", p.lat); put("lon", p.lon)
                p.at?.let { put("at", it) }; p.mile?.let { put("mile", it) }; p.release?.let { put("release", it) }; p.units?.let { put("units", it) }; p.lake?.let { put("lake", it) }
            })
        }
    }
    ctx.getSharedPreferences("pins", Context.MODE_PRIVATE).edit().putString(id, j.toString()).apply()
}

private fun mi(v: Double?) = if (v == null) "" else fmt(v, if (v % 1.0 != 0.0) 1 else 0)

/** Nearest spot on the river line: river mile below the dam and metres off the line (iOS RiverMap.locate). */
private fun locate(river: List<Pair<Double, Double>>, lon: Double, lat: Double): Pair<Double, Double>? {
    if (river.size < 2) return null
    val k = cos(Math.toRadians(lat)); val M = 111320.0
    fun xy(p: Pair<Double, Double>) = ((p.first - lon) * k * M) to ((p.second - lat) * M)
    var bestMile = 0.0; var bestD = Double.MAX_VALUE; var along = 0.0
    for (i in 0 until river.size - 1) {
        val (ax, ay) = xy(river[i]); val (bx, by) = xy(river[i + 1])
        val dx = bx - ax; val dy = by - ay; val len2 = dx * dx + dy * dy
        val t = if (len2 > 0) (-(ax * dx + ay * dy) / len2).coerceIn(0.0, 1.0) else 0.0
        val d = hypot(ax + t * dx, ay + t * dy); val seg = Math.sqrt(len2)
        if (d < bestD) { bestD = d; bestMile = (along + t * seg) / 1609.34 }
        along += seg
    }
    return bestMile to bestD
}

private fun condLine(p: Pin): String = listOfNotNull(
    p.at?.let { runCatching { DateTimeFormatter.ofPattern("MMM d, yyyy, h:mm a", Locale.US).format(Instant.parse(it).atZone(ZoneId.systemDefault())) }.getOrNull() },
    p.release?.let { "${fmt(it)} cfs" }, p.units?.let { "${fmt(it, 1)} units" }, p.lake?.let { "lake ${fmt(it, 1)} ft" },
).joinToString(" · ")

private fun openUrl(ctx: Context, url: String) = runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
private fun correction(what: String) = "mailto:CRCaldwell@CRCaldwell.net?subject=" + Uri.encode("Arkansas Tailwaters correction: $what") +
    "&body=" + Uri.encode("What's wrong or missing (parking, ramp, wading levels, cell service, a closed business):\n\n")

@Composable
private fun PlainHead(t: String, icon: androidx.compose.ui.graphics.vector.ImageVector? = null, tint: Color = Tw.lakeEdge) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) { Icon(icon, null, tint = tint, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(7.dp)) }
        Text(t, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = Tw.ink)
    }
}

/** Map tab, in the web app's order: map, your location, key, Know before you go, My spots, official map, areas, lists. */
@Composable
fun MapTab(id: String, regs: JsonObject? = null, feed: DamFeed? = null) {
    val repo = LocalRepo.current
    var looked by remember(id) { mutableStateOf(false) }
    // A file that says it is for another river would show that river's rules, so it counts as no map.
    val m by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<JsonObject>?>(null, id) { value = repo?.jsonFile("maps/$id.json", 24 * 3600_000L)?.takeIf { it.value.s("id") == id }; looked = true }
    val local by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<JsonObject>?>(null, id) { value = repo?.jsonFile("local/$id.json") }
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text("Map", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp, color = Tw.ink)
        val read = m
        val map = read?.value
        if (map == null) { if (repo != null && !looked) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally)) else Text("Map unavailable right now.", color = Tw.mut); return@Column }
        if (read.offline || local?.offline == true) com.crcaldwell.tailwater.ui.OfflineBanner()
        // The setting around the river (true width, creeks, roads, towns) ships with the app, so it works offline.
        val ctx = LocalContext.current
        val scene by produceState<RiverChart.Scene?>(null, map) {
            value = withContext(Dispatchers.Default) {
                val g = runCatching { com.crcaldwell.tailwater.data.FeedRepository.json.parseToJsonElement(ctx.assets.open("rivers/$id.json").use { it.readBytes().decodeToString() }) as JsonObject }.getOrNull()
                runCatching { RiverChart.scene(map, g?.takeIf { it.s("id") == id }) }.getOrNull()
            }
        }
        scene?.let { RiverMapView(map, id, it, local?.value, regs, feed) } ?: CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally))
    }
}

private const val MAX_SCALE = 700 / RiverChart.MILE
private val YOU = Color(0xFF1F6FE5)
private val PIN_INK = Color(0xFF8A3FD1)
private val MONTHS = listOf("January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December")
private fun reach(a: RiverChart.Area, dam: String) = if (a.toMile <= 0.0) "Below $dam" else if (a.toMile < 0.1) "The first 100 yards below $dam" else "About mile ${mi(a.fromMile)}–${mi(a.toMile)} below $dam"
private val VIEW_SAVER = listSaver<RiverChart.View?, Double>({ v -> v?.let { listOf(it.x, it.y, it.s) } ?: emptyList() }, { if (it.size == 3) RiverChart.View(it[0], it[1], it[2]) else null })
private val SELECTED_SAVER = listSaver<RiverChart.Selected, String>({ listOf(it.point ?: "", it.creek ?: "", it.area ?: "") }, { l -> RiverChart.Selected(point = l[0].ifEmpty { null }, creek = l[1].ifEmpty { null }, area = l[2].ifEmpty { null }) })
private fun longDay(d: String) = "${MONTHS.getOrElse((d.take(2).toIntOrNull() ?: 1) - 1) { "" }} ${d.drop(3).toIntOrNull() ?: ""}"
private fun seasonLine(a: RiverChart.Area, day: String): String? = if (RiverChart.undated(a)) "We could not read the dates for this rule. Treat it as in force and check AGFC." else a.season?.let { (from, to) -> if (RiverChart.inSeason(a.season, day)) "In force today, through ${longDay(to)}." else "Not in force today. Starts ${longDay(from)}." }

@SuppressLint("MissingPermission")
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
private fun RiverMapView(m: JsonObject, id: String, scene: RiverChart.Scene, local: JsonObject?, regs: JsonObject?, feed: DamFeed?) {
    val ctx = LocalContext.current
    val newest by rememberUpdatedState(feed) // the map stays up while the reading behind it is refreshed
    val river = line(m["riverLine"])
    val damTitle = scene.damLabel
    LocalTick.current   // looked at every minute and on waking, and at midnight itself, when the rules change
    var day by remember { mutableStateOf(RiverChart.riverDay(Clock.now())) }
    day = RiverChart.riverDay(Clock.now())
    LaunchedEffect(Unit) { while (true) { delay(RiverChart.untilMidnight(Clock.now())); day = RiverChart.riverDay(Clock.now()) } }
    val ink = if (isSystemInDarkTheme()) SLATE else PAPER
    val ground = remember(scene) { Ground(scene) }

    var size by remember { mutableStateOf(Size.Zero) }                          // the map box, in dp
    var view by rememberSaveable(id, stateSaver = VIEW_SAVER) { mutableStateOf<RiverChart.View?>(null) }   // kept when the phone turns
    var fitted by rememberSaveable(id) { mutableStateOf(true) }                  // still showing a whole river or stretch, so a new size fits it again
    var placedAt by remember(scene) { mutableStateOf<RiverChart.View?>(null) }  // the view the names were placed for
    var section by rememberSaveable(id) { mutableIntStateOf(0) }
    var selected by rememberSaveable(id, stateSaver = SELECTED_SAVER) { mutableStateOf(RiverChart.Selected()) }
    var card by remember { mutableStateOf(Size.Zero) }
    var toShow by remember { mutableStateOf<Pair<RiverChart.P, Boolean>?>(null) }
    var full by rememberSaveable { mutableStateOf(false) }
    var pins by remember(id) { mutableStateOf(loadPins(ctx, id)) }
    var you by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var openPin by rememberSaveable(id) { mutableStateOf<Int?>(null) }
    var newPin by remember { mutableStateOf(false) }
    var placing by rememberSaveable(id) { mutableStateOf(false) }
    /** Where a tap found nothing to open: the card offers to save the spot. Nothing is kept until its button is pressed. */
    var offered by rememberSaveable(id) { mutableStateOf<Pair<Double, Double>?>(null) }
    var locMsg by remember { mutableStateOf<String?>(null) }
    val toMap = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    val W = size.width.toDouble(); val H = size.height.toDouble()
    val hasCard = selected != RiverChart.Selected() || openPin != null || offered != null

    // ---------- the view ----------
    fun clamp(v: RiverChart.View): RiverChart.View {
        val whole = RiverChart.fit(scene.river, W, H)
        fun hold(x: Double, of: (RiverChart.P) -> Double) = if (scene.river.isEmpty()) x else x.coerceIn(scene.river.minOf(of) - 1500, scene.river.maxOf(of) + 1500)
        return RiverChart.View(hold(v.x) { it.x }, hold(v.y) { it.y }, min(MAX_SCALE, max(whole.s * 0.8, v.s)))
    }
    fun home() = clamp(RiverChart.fit(if (section > 0) scene.sections[section - 1].let { RiverChart.stretch(scene, it.from, it.to) } else scene.river, W, H))
    fun show(v: RiverChart.View) { view = v; placedAt = v; fitted = false }
    fun showHome() { show(home()); fitted = true }
    fun zoomed(v: RiverChart.View, f: Double, cx: Double, cy: Double): RiverChart.View {
        val px = (cx - W / 2) / v.s + v.x; val py = (cy - H / 2) / v.s + v.y
        val s = clamp(v.copy(s = v.s * f)).s
        return clamp(RiverChart.View(px - (cx - W / 2) / s, py - (cy - H / 2) / s, s))
    }
    /** Metres of water the chosen area covers: a short one is brought close enough to see. */
    var long by remember { mutableStateOf(0.0) }
    fun close() { selected = RiverChart.Selected(); openPin = null; offered = null; toShow = null; card = Size.Zero }
    fun choose(i: Int) { section = i; close(); if (W > 0) showHome() }
    fun showPoint(p: RiverChart.Place, closer: Boolean = false) { openPin = null; offered = null; selected = RiverChart.Selected(point = p.name); long = 0.0; toShow = p.at?.let { it to closer } }
    fun showCreek(name: String, closer: Boolean = false) {
        scene.creeks.firstOrNull { it.name == name }?.point?.takeIf { !it.isMouth }?.let { return showPoint(it, closer) }   // its own rules come first
        openPin = null; offered = null; selected = RiverChart.Selected(creek = name); long = 0.0; toShow = scene.creeks.firstOrNull { it.name == name }?.pts?.firstOrNull()?.let { it to closer }
    }
    fun showArea(name: String, closer: Boolean = false) { openPin = null; offered = null; selected = RiverChart.Selected(area = name); long = scene.areas.firstOrNull { it.name == name }?.pts?.zipWithNext { a, b -> kotlin.math.hypot(a.x - b.x, a.y - b.y) }?.sum() ?: 0.0; toShow = scene.areas.firstOrNull { it.name == name }?.pts?.let { it.getOrNull(it.size / 2) }?.let { it to closer } }
    fun fromList(go: () -> Unit) { go(); scope.launch { toMap.bringIntoView() } }
    // The card sits along the bottom of the map, which may be below the screen's edge when the first tap lands.
    LaunchedEffect(hasCard) { if (hasCard && !full) toMap.bringIntoView() }

    // Bring a chosen place into the open part of the map, beside its card, and closer in when it is only a speck.
    LaunchedEffect(toShow, size) {
        val (at, closer) = toShow ?: return@LaunchedEffect
        if (W <= 0) return@LaunchedEffect
        repeat(2) { withFrameNanos { } }   // the card has its new height now
        val v = view ?: home(); val s = if (closer) min(MAX_SCALE, max(max(v.s, 110 / RiverChart.MILE), if (long > 0) 60 / long else 0.0)) else v.s
        val side = card.width > 0 && card.width < W * 0.6
        val x0 = if (side) 12.0 + card.width else 0.0; val x1 = W - 58; val y1 = if (side) H else H - card.height
        val x = (at.x - v.x) * s + W / 2; val y = (at.y - v.y) * s + H / 2
        if (closer || x < x0 + 30 || x > x1 - 30 || y < 30 || y > y1 - 30) show(clamp(RiverChart.View(at.x - ((x0 + x1) / 2 - W / 2) / s, at.y - (y1 / 2 - H / 2) / s, s)))
        toShow = null
    }

    fun addPin(lon: Double, lat: Double) {
        val l = locate(river, lon, lat)
        val current = newest?.currentForPin()
        pins = pins + Pin("My spot", "", Math.round(lat * 1e5) / 1e5, Math.round(lon * 1e5) / 1e5, Instant.now().toString(),
            l?.takeIf { it.second < 1609 }?.let { Math.round(it.first * 100) / 100.0 }, current?.releaseCfs, current?.unitsEquiv, newest?.levels()?.takeIf { it.lakeNote.isEmpty() }?.lake)
        savePins(ctx, id, pins); placing = false; offered = null; selected = RiverChart.Selected(); openPin = pins.size - 1; newPin = true
        long = 0.0; toShow = scene.w(lon, lat) to false   // not left under its own card
    }
    fun ground(x: Double, y: Double) = view?.let { v -> scene.lonLat(RiverChart.P((x - W / 2) / v.s + v.x, (y - H / 2) / v.s + v.y)) }
    fun savePinAt(x: Double, y: Double) { ground(x, y)?.let { (lon, lat) -> addPin(lon, lat) } }
    fun offer(x: Double, y: Double) { ground(x, y)?.let { (lon, lat) -> offered = lon to lat; long = 0.0; toShow = scene.w(lon, lat) to false } }

    val locManager = remember { ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager }
    var watching by remember { mutableStateOf(false) }
    val listener = remember { LocationListener { l -> you = l.longitude to l.latitude } }
    DisposableEffect(watching) {
        if (watching && ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
            runCatching {
                locManager.getLastKnownLocation(LocationManager.GPS_PROVIDER)?.let { you = it.longitude to it.latitude }
                locManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 5000L, 5f, listener)
            }.onFailure { locMsg = "Location is unavailable right now." }
        }
        onDispose { runCatching { locManager.removeUpdates(listener) } }
    }
    val perm = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) watching = true else locMsg = "Location is off for Arkansas Tailwaters. Turn it on in your phone's settings for this app."
    }

    // ---------- the names ----------
    val density = LocalDensity.current
    val tm = rememberTextMeasurer(0)
    val words = remember(density) { HashMap<String, TextLayoutResult>() }
    /** Map names keep the size they were placed for, whatever the phone's text size; the card and lists below follow it. */
    // The save button is never under the card, and no name is ever under the button.
    val beside = if (W >= 640 && card.width > 0) card.width + 24.0 else 38.0
    var saveWidth by remember { mutableStateOf(152f) }

    fun text(t: String, f: RiverChart.Font, bold: Boolean = false) = words.getOrPut("${f.name}|$bold|$t") {
        tm.measure(t, TextStyle(fontSize = with(density) { f.size.dp.toSp() }, fontWeight = FontWeight(if (bold) 700 else f.weight), fontFamily = if (f.serif) Serif else null, fontStyle = if (f.italic) FontStyle.Italic else FontStyle.Normal), softWrap = false, maxLines = 1)
    }
    val lay = remember(scene, placedAt, size, selected, card, saveWidth, day, density) {
        val at = placedAt
        if (at == null || W <= 0) null else RiverChart.layout(scene, at, W, H, selected, buildList {
            add(RiverChart.Box(W - RiverChart.BUTTONS_W, 0.0, W, min(H, RiverChart.BUTTONS_H))); add(RiverChart.Box(0.0, H - 34, if (W < 500) W else 150.0, H)); add(RiverChart.Box(W - 290, H - 32, W, H)); add(RiverChart.Box(0.0, 0.0, 34.0, 44.0)); add(RiverChart.Box(beside - 4, 0.0, beside + saveWidth, 54.0))
            if (card.height > 0) { val side = card.width < W * 0.6; val b = if (side) 12.0 else 0.0; add(RiverChart.Box(b, H - b - card.height, b + card.width, H - b)) }
        }, day) { t, f -> text(t, f).size.width / density.density.toDouble() }
    }

    fun tapAt(x: Double, y: Double) {
        if (placing) return savePinAt(x, y)
        val v = view ?: return; val l = lay ?: return
        val pin = pins.indexOfFirst { p -> val q = scene.w(p.lon, p.lat); hypot((q.x - v.x) * v.s + W / 2 - x, (q.y - v.y) * v.s + H / 2 - 14 - y) < 18 }
        if (pin >= 0) { selected = RiverChart.Selected(); offered = null; openPin = pin; newPin = false; return }
        val h = RiverChart.hit(scene, v, W, H, l, x, y)
        when { h?.point != null -> scene.points.firstOrNull { it.name == h.point }?.let { showPoint(it) }; h?.creek != null -> showCreek(h.creek); h?.area != null -> showArea(h.area); hasCard -> close(); else -> offer(x, y) }
    }
    // The fingers must use today's view and size. References such as ::tapAt all count as equal, so the first one, made before the
    // map had a size, would be kept for good and every tap would do nothing: a fresh lambda each time is what replaces it.
    val onTap by rememberUpdatedState(@DontMemoize { x: Double, y: Double -> tapAt(x, y) })
    val onHold by rememberUpdatedState(@DontMemoize { x: Double, y: Double -> savePinAt(x, y) })
    val zoomTo by rememberUpdatedState(@DontMemoize { v: RiverChart.View, f: Double, cx: Double, cy: Double -> zoomed(v, f, cx, cy) })
    // A finger is never still: it may slip this far and still count as a tap or a hold.
    val slack by rememberUpdatedState(if (placing) 16.dp else 11.dp)
    val clampTo by rememberUpdatedState(@DontMemoize { v: RiverChart.View -> clamp(v) })

    val mapBox: @Composable (Modifier) -> Unit = { mod ->
        Box(mod.background(ink.land).onSizeChanged { px ->
            val now = with(density) { Size(px.width / this.density, px.height / this.density) }
            if (now != size) { size = now; placedAt = null }
        }) {
            LaunchedEffect(size, scene) { if (W > 0) { val v = view; if (v == null || fitted) showHome() else if (placedAt == null) show(clamp(v)) } }
            Canvas(Modifier.matchParentSize().semantics { contentDescription = "${scene.riverName} map. The places on it are listed below." }.pointerInput(scene) {
                awaitEachGesture {
                    val down = awaitFirstDown(); var moved = false; var held = false; var last = down.uptimeMillis
                    while (true) {
                        val e = if (moved) awaitPointerEvent() else withTimeoutOrNull(max(1L, 650 - (last - down.uptimeMillis))) { awaitPointerEvent() }
                        if (e == null) { onHold((down.position.x / this.density).toDouble(), (down.position.y / this.density).toDouble()); moved = true; held = true; continue }
                        last = e.changes.first().uptimeMillis
                        val fingers = e.changes.count { it.pressed }
                        if (fingers == 0) { if (!moved) { e.changes.forEach { it.consume() }; onTap((down.position.x / this.density).toDouble(), (down.position.y / this.density).toDouble()) }; break }
                        if (e.changes.any { it.isConsumed }) break
                        if (fingers > 1 || e.changes.any { (it.position - down.position).getDistance() > slack.toPx() }) moved = true
                        // The page would scroll once it had seen 8 dp, and the hold would then save a spot that nobody asked for.
                        if (!moved) { e.changes.forEach { it.consume() }; continue }
                        e.changes.forEach { it.consume() }
                        val v = view
                        if (held || v == null) continue
                        fitted = false
                        val pan = e.calculatePan() / this.density; val zoom = e.calculateZoom(); val c = e.calculateCentroid(useCurrent = false)
                        val slid = v.copy(x = v.x - pan.x / v.s, y = v.y - pan.y / v.s)
                        // While one finger slides the map, the names slide with it; they are placed again when it stops.
                        if (fingers > 1 && zoom != 1f && c != Offset.Unspecified) zoomTo(slid, zoom.toDouble(), (c.x / this.density + pan.x).toDouble(), (c.y / this.density + pan.y).toDouble()).let { view = it; placedAt = it }
                        else view = clampTo(slid)
                    }
                    if (moved) placedAt = view
                }
            }) {
                val v = view ?: return@Canvas
                clipRect {
                    drawGround(ground, v, selected, ink, day)
                    val from = placedAt; val l = lay
                    if (l != null && from != null) translate(((from.x - v.x) * v.s * this.density).toFloat(), ((from.y - v.y) * v.s * this.density).toFloat()) { drawNames(l, ink, ::text) }
                    fun at(lon: Double, lat: Double) = scene.w(lon, lat).let { Offset((((it.x - v.x) * v.s + W / 2) * this.density).toFloat(), (((it.y - v.y) * v.s + H / 2) * this.density).toFloat()) }
                    pins.forEach { mapPin(at(it.lon, it.lat), this.density, PIN_INK) }
                    offered?.let { mapPin(at(it.first, it.second), this.density, PIN_INK, offered = true) }
                    you?.let { val p = at(it.first, it.second); drawCircle(YOU.copy(alpha = 0.25f), 18.dp.toPx(), p); drawCircle(YOU, 7.5.dp.toPx(), p); drawCircle(Color.White, 7.5.dp.toPx(), p, style = Stroke(2.5.dp.toPx())) }
                }
            }
            Column(Modifier.padding(start = 12.dp, top = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) { Text("▲", fontSize = 13.sp, lineHeight = 13.sp, color = ink.text); Text("N", fontSize = 12.sp, lineHeight = 12.sp, fontWeight = FontWeight.Bold, color = ink.text) }
            if (!hasCard || W >= 640) view?.let { v ->
                // The longest round distance that fits.
                val ppm = v.s * RiverChart.MILE; val step = listOf(0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0).lastOrNull { it * ppm <= if (W < 500) 60 else 90 } ?: 0.1
                if (!hasCard) Row(Modifier.align(Alignment.BottomStart).padding(start = 12.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Canvas(Modifier.size((step * ppm).dp, 5.dp)) { val t = 1.5.dp.toPx(); drawPath(Path().apply { moveTo(t / 2, 0f); lineTo(t / 2, this@Canvas.size.height); lineTo(this@Canvas.size.width - t / 2, this@Canvas.size.height); lineTo(this@Canvas.size.width - t / 2, 0f) }, ink.text, style = Stroke(t)) }
                    Text("${if (step < 1) step.toString() else fmt(step)} mi", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = ink.text, modifier = Modifier.padding(start = 6.dp))
                }
            }
            if (placing || !hasCard) {
                val more = lay?.hidden ?: 0
                Text(if (placing) "Tap the map where you want to save a spot" else if (more > 0) (if (W < 500) "Zoom in for $more more ${if (more == 1) "place" else "places"}" else "Tap a place or creek · zoom in for $more more") else "Tap a place or creek for details",
                    fontSize = 12.sp, color = ink.hintText, modifier = Modifier.align(Alignment.BottomEnd).padding(end = 10.dp, bottom = 8.dp, top = 8.dp).clip(CircleShape).background(ink.hint).padding(horizontal = 9.dp, vertical = 3.dp))
            }
            Column(Modifier.align(Alignment.TopEnd).padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                fun by(f: Double) { view?.let { show(zoomed(it, f, W / 2, H / 2)) } }
                MapButton("Zoom in", onClick = { by(1.5) }) { Text("+", fontSize = 20.sp, color = Tw.ink) }
                MapButton("Zoom out", onClick = { by(1 / 1.5) }) { Text("−", fontSize = 20.sp, color = Tw.ink) }
                MapButton("Show the whole river", onClick = { choose(0) }) { Text("↺", fontSize = 20.sp, color = Tw.ink) }
                MapButton(if (full) "Leave full screen" else "Fill the screen", on = full, onClick = { full = !full }) { Icon(if (full) Icons.Filled.CloseFullscreen else Icons.Filled.OpenInFull, null, tint = Tw.ink, modifier = Modifier.size(18.dp)) }
                MapButton("Show my location", on = watching, onColor = Color(0xFF3385FF), onClick = {
                    if (watching) { watching = false; you = null }
                    else if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) watching = true
                    else perm.launch(Manifest.permission.ACCESS_FINE_LOCATION)
                }) { Icon(Icons.Outlined.Place, null, tint = if (watching) Color(0xFF3385FF) else Tw.ink, modifier = Modifier.size(20.dp)) }
                you?.let { (lon, lat) -> MapButton("Save a spot where I am", onClick = { addPin(lon, lat) }) { Text("⊕", fontSize = 22.sp, color = Tw.pin) } }
            }
            // In words: the plain pin looked like the location button.
            Row(Modifier.padding(start = beside.dp, top = 10.dp).widthIn(max = max(120.0, W - beside - 58).dp).onSizeChanged { px -> saveWidth = px.width / density.density }.height(40.dp).clip(CircleShape).background(if (placing) PIN_INK else Color(0xEB1E2029)).border(1.dp, if (placing) Color.White else Tw.line, CircleShape)
                .clickable(role = Role.Button) { placing = !placing; if (placing) close() }.padding(start = 10.dp, end = 13.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(Icons.Outlined.Place, null, tint = if (placing) Color.White else Color(0xFFC48CFF), modifier = Modifier.size(18.dp))
                Text(if (placing) "Now tap the map" else "Save a spot", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            // The card: along the bottom on a phone, at the left on a tablet.
            if (hasCard && W > 0) {
                val side = W >= 640; val shape = if (side) RoundedCornerShape(14.dp) else RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp)
                val place = scene.places.firstOrNull { it.name == selected.point }; val creek = scene.creeks.firstOrNull { it.name == selected.creek }; val area = scene.areas.firstOrNull { it.name == selected.area }
                val edge = place?.let { POINT_COLOR[if (it.isMouth) "creek" else it.shown] } ?: creek?.let { POINT_COLOR["creek"] } ?: area?.let { AREA_COLOR[it.kind] } ?: PIN_INK
                Column((if (side) Modifier.align(Alignment.BottomStart).padding(12.dp).width(330.dp).heightIn(max = (H - 24).dp) else Modifier.align(Alignment.BottomCenter).fillMaxWidth().heightIn(max = (H * 0.52).dp))
                    .onSizeChanged { px -> card = with(density) { Size(px.width / this.density, px.height / this.density) } }
                    .clip(shape).background(Tw.panel).pointerInput(Unit) { detectTapGestures { } }) {
                    Box(Modifier.fillMaxWidth().height(4.dp).background(edge))
                    Column(Modifier.verticalScroll(remember(selected, openPin, offered) { ScrollState(0) }).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        val i = openPin; val pin = i?.let { pins.getOrNull(it) }; val spot = offered
                        fun keep(name: String, note: String) { val p = i?.let { pins.getOrNull(it) } ?: return; pins = pins.toMutableList().also { it[i] = p.copy(name = name.trim().take(60).ifBlank { "My spot" }, note = note.take(2000)) }; savePins(ctx, id, pins) }
                        if (spot != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Column(Modifier.weight(1f)) {
                                PlainHead("Save this spot?")
                                Text(locate(river, spot.first, spot.second)?.takeIf { it.second < 1609 }?.let { "About mile ${fmt(it.first, 1)} below $damTitle" } ?: "Off the mapped river", fontSize = 13.sp, color = Tw.mut)
                            }
                            Button(onClick = { addPin(spot.first, spot.second) }, colors = ButtonDefaults.buttonColors(containerColor = PIN_INK, contentColor = Color.White)) { Text("Save") }
                            CloseButton(::close)
                        }
                        else if (i != null && pin != null) PinEditor(pin, newPin, damTitle, ::close,
                            onKeep = @DontMemoize { name, note -> keep(name, note) },   // see onTap above
                            onDelete = { pins = pins.toMutableList().also { it.removeAt(i) }; savePins(ctx, id, pins); close() })
                        else PlaceCard(scene, place, creek, area, regs, day, ::close, { showPoint(it, true) }, { showArea(it) })
                    }
                }
            }
        }
    }

    if (scene.sections.isNotEmpty()) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        (listOf("Whole river") + scene.sections.map { it.name }).forEachIndexed { i, n ->
            val on = i == section
            Text(n, fontSize = 14.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal, color = if (on) PAPER.text else Tw.ink,
                modifier = Modifier.clip(CircleShape).background(if (on) PAPER.land else Color.White.copy(alpha = 0.06f)).selectable(on, role = Role.Tab) { choose(i) }.padding(horizontal = 13.dp, vertical = 8.dp))
        }
    }
    // From far out the closed water is only a speck on the map, so it is said here too.
    @Composable fun Shut(mod: Modifier = Modifier) = RiverChart.closedNow(scene, day).forEach { a ->
        Row(mod.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Tw.card).border(1.dp, Color(0xFFA5283A), RoundedCornerShape(12.dp)).clickable(role = Role.Button) { showArea(a.name, true) }.padding(horizontal = 12.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            AreaBar(a.kind, 6.dp, 32.dp); Spacer(Modifier.width(10.dp))
            Column { Text("Closed today: ${reach(a, damTitle).replaceFirst("About", "about")}", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Tw.ink); Text((a.season?.let { "No fishing or wading through ${longDay(it.second)}." } ?: "We could not read its dates, so treat it as closed.") + " Tap to see the rule.", fontSize = 12.sp, color = Tw.mut) }
        }
    }
    Shut()
    // A finger on the map moves the map, so part of the page always stays free to scroll by. As in the Apple apps.
    val room = LocalPage.current?.viewportSize?.takeIf { it > 0 }?.let { it / density.density } ?: (LocalConfiguration.current.screenHeightDp * 0.7f)
    val tall = (room * 0.72f).coerceIn(280f, 680f).dp
    if (full) {
        Spacer(Modifier.fillMaxWidth().height(tall))
        Dialog({ full = false }, DialogProperties(usePlatformDefaultWidth = false)) { Column(Modifier.fillMaxSize().background(Tw.bg)) { Shut(); mapBox(Modifier.weight(1f).fillMaxWidth()) } }
    } else mapBox(Modifier.bringIntoViewRequester(toMap).fillMaxWidth().height(tall).clip(RoundedCornerShape(16.dp)).border(1.dp, Tw.line, RoundedCornerShape(16.dp)))

    // Your location line.
    val y = you
    if (y != null) {
        val l = locate(river, y.first, y.second)
        val near = l?.let { ll -> scene.places.filter { it.mile != null }.minByOrNull { Math.abs(it.mile!! - ll.first) }?.takeIf { Math.abs(it.mile!! - ll.first) <= 0.5 } }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Place, null, tint = Color(0xFF3385FF), modifier = Modifier.size(16.dp)); Spacer(Modifier.width(6.dp))
            Text(if (l != null && l.second < 1609) "You're at about mile ${fmt(l.first, 1)} below $damTitle${near?.let { " · near ${it.name}" } ?: ""}"
                else "You're ${fmt((l?.second ?: 0.0) / 1609.34)} mi from the mapped ${scene.riverName}, so you're off this map.",
                fontWeight = FontWeight.Medium, color = Tw.ink, modifier = Modifier.weight(1f))
            Text("Stays on this device", fontSize = 11.sp, color = Tw.mut)
        }
    } else if (watching) Text("Finding your location…", fontWeight = FontWeight.Medium, color = Tw.ink)
    locMsg?.let { Text(it, fontWeight = FontWeight.Medium, color = Tw.ink) }

    // The key.
    FlowRow(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("ramp", "walkin", "youth", "dock", "lodge", "shoal", "landmark").filter { t -> scene.places.any { it.type == t && !it.isMouth } }.forEach { KeyItem(POINT_LABEL.getValue(it)) { MapBadge(it, 18.dp) } }
        if (scene.creeks.isNotEmpty()) KeyItem("Creek") { MapBadge("creek", 18.dp) }
        scene.areas.map { it.kind }.distinct().forEach { k -> KeyItem(AREA_LABEL[k] ?: k) { AreaBar(k) } }
        if (scene.dam != null) KeyItem("Dam") { MapBadge("dam", 18.dp) }
    }

    KnowBeforeYouGo(local, id)

    // My spots.
    Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        FlowRow(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Place, null, tint = Tw.lakeEdge, modifier = Modifier.size(19.dp)); Spacer(Modifier.width(8.dp))
                Text("My spots", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 18.sp, color = Tw.ink)
            }
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.align(Alignment.CenterVertically)) {
                Icon(Icons.Outlined.Lock, null, tint = Tw.mut, modifier = Modifier.size(13.dp)); Spacer(Modifier.width(4.dp))
                Text("Private to this device", fontSize = 13.sp, color = Tw.mut)
            }
        }
        if (pins.isEmpty()) NoteText("Tap an open part of the map, or hold your finger on any part of it, to save a spot with your notes. The \"Save a spot\" button on the map works too. When you're on the river with location on, the + button saves where you're standing.")
        pins.withIndex().sortedBy { it.value.mile ?: 0.0 }.forEach { (i, p) ->
            Row(Modifier.fillMaxWidth().clickable { fromList { selected = RiverChart.Selected(); offered = null; openPin = i; newPin = false; toShow = scene.w(p.lon, p.lat) to false } }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(p.name, fontWeight = FontWeight.Medium, color = Tw.ink)
                    if (p.note.isNotBlank()) Text(p.note.take(120), fontSize = 12.sp, color = Tw.mut)
                    Text(condLine(p), fontSize = 12.sp, color = Tw.mut)
                }
                p.mile?.let { Text("mi ${fmt(it, 1)}", fontSize = 14.sp, color = Tw.mut) }
            }
        }
    }

    // Official AGFC maps.
    val official = m.a("officialMap").objs().filter { it.s("url")?.startsWith("https://") == true }
    if (official.isNotEmpty()) Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        official.forEach { o ->
            Row(Modifier.padding(vertical = 4.dp).clickable { o.s("url")?.let { openUrl(ctx, it) } }, verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Description, null, tint = Tw.lakeEdge, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(6.dp))
                Text(o.s("title") ?: "Official map", color = Tw.lakeEdge, fontSize = 15.sp)
            }
        }
        NoteText("Official maps open AGFC's own PDF.")
    }

    // Regulation areas.
    if (scene.areas.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PlainHead("Regulation areas")
        scene.areas.forEach { a ->
            Row(Modifier.fillMaxWidth().panel().clickable { fromList { showArea(a.name, true) } }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                AreaBar(a.kind, 6.dp, 36.dp)
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(a.name, fontWeight = FontWeight.Bold, color = Tw.ink)
                    seasonLine(a, day)?.let { Text(it, fontSize = 13.sp, color = Tw.ink) }
                    Text("${reach(a, damTitle)}${a.json.s("note")?.let { ". $it" } ?: ""}", fontSize = 13.sp, color = Tw.mut)
                }
            }
        }
    }

    // The same places as lists.
    fun listed(vararg types: String) = scene.places.filter { it.type in types && !it.isMouth }.map { p -> ListRow(p.shown, p.name, p.mile, RiverChart.estimated(p)) { fromList { showPoint(p, true) } } }
    PlaceList("Access", listed("ramp", "walkin", "youth"))
    PlaceList("Docks and lodging", listed("dock", "lodge"))
    PlaceList("Shoals and landmarks", listed("shoal", "landmark"))
    PlaceList("Creeks", (scene.creeks.filter { it.mile != null }.map { c -> ListRow("creek", c.name, c.mile, c.point?.let { RiverChart.estimated(it) } ?: true) { fromList { showCreek(c.name, true) } } } +
        scene.places.filter { it.i in scene.orphanMouths }.map { p -> ListRow("creek", p.name.removeSuffix(" mouth"), p.mile, RiverChart.estimated(p)) { fromList { showPoint(p, true) } } }).sortedBy { it.mile ?: 0.0 })
    m.s("note")?.let { NoteText(it) }
    Text("River, lakes, creeks, roads and towns: ${scene.source ?: m.s("geometrySource") ?: "USGS National Hydrography Dataset"}. Boat ramps: AGFC access list. Some places: © OpenStreetMap contributors (ODbL) and Overture Maps Foundation.", fontSize = 11.sp, color = Tw.mut)
}

/** Symbols, names, towns and road numbers, where [RiverChart.layout] put them. */
private fun DrawScope.drawNames(l: RiverChart.Layout, ink: Ink, text: (String, RiverChart.Font, Boolean) -> TextLayoutResult) {
    fun o(x: Double, y: Double) = Offset((x * density).toFloat(), (y * density).toFloat())
    l.labels.forEach { it.leader?.let { d -> drawLine(ink.lead, o(d[0], d[1]), o(d[2], d[3]), 1.dp.toPx()) } }
    l.towns.forEach { drawCircle(Color(0xFFE0952E), 4.dp.toPx(), o(it.x, it.y)); drawCircle(ink.townEdge, 4.dp.toPx(), o(it.x, it.y), style = Stroke(1.2.dp.toPx())) }
    l.shields.forEach { r ->
        val at = o(r.x - r.w / 2, r.y - 8.5); val sz = Size((r.w * density).toFloat(), 17.dp.toPx()); val c = CornerRadius(8.5.dp.toPx())
        drawRoundRect(if (r.us) ink.usShield else ink.shield, at, sz, c); drawRoundRect(if (r.us) ink.usEdge else ink.shieldEdge, at, sz, c, style = Stroke(1.2.dp.toPx()))
        val t = text(r.no, RiverChart.Font.SHIELD, false); drawText(t, if (r.us) ink.usText else ink.text, o(r.x, r.y) - Offset(t.size.width / 2f, t.size.height / 2f))
    }
    for (n in l.labels) {
        val color = when {
            n.sel -> ink.selected; n.areaKind != null -> ink.area(n.areaKind)
            n.font == RiverChart.Font.MINOR -> ink.minor; n.font == RiverChart.Font.CREEK || n.font == RiverChart.Font.RIVER -> ink.waterText; n.font == RiverChart.Font.LAKE -> ink.lakeText; else -> ink.text
        }
        fun put(t: TextLayoutResult, at: Offset) {
            drawText(t, if (n.font == RiverChart.Font.LAKE) ink.lakeHalo else ink.textHalo, at, drawStyle = Stroke(3.2.dp.toPx(), join = StrokeJoin.Round)); drawText(t, color, at, drawStyle = Fill)
        }
        val angle = n.angle
        if (angle != null) { val t = text(n.lines[0], n.font, n.sel); val c = o(n.x, n.y); rotate(Math.toDegrees(angle).toFloat(), c) { put(t, c - Offset(t.size.width / 2f, t.size.height / 2f)) } }
        else n.lines.forEachIndexed { i, s ->
            val t = text(s, n.font, n.sel); val x = when (n.anchor) { "start" -> 0f; "end" -> t.size.width.toFloat(); else -> t.size.width / 2f }
            put(t, Offset((n.x * density).toFloat() - x, ((n.y + n.lh * i + n.font.size * 0.88) * density).toFloat() - t.firstBaseline))
        }
    }
    for (k in l.markers.asReversed()) {
        val big = if (k.sel) 1.25 else k.r / when (k.kind) { "shoal" -> 6.0; "landmark" -> 4.0; "dock", "lodge", "dam" -> 10.0; else -> 11.0 }
        if (k.sel) { drawCircle(ink.ring, 20.dp.toPx(), o(k.x, k.y)); drawCircle(ink.ringEdge, 20.dp.toPx(), o(k.x, k.y), style = Stroke(2.dp.toPx())) }
        mapSymbol(k.kind, o(k.x, k.y), (big * density).toFloat())
    }
}

private val DRIVE = setOf("ramp", "walkin", "youth", "dock", "lodge")
private class ListRow(val badge: String, val name: String, val mile: Double?, val about: Boolean, val go: () -> Unit)

@Composable
private fun PlaceList(title: String, rows: List<ListRow>) {
    if (rows.isEmpty()) return
    Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        PlainHead(title)
        Spacer(Modifier.height(6.dp))
        rows.forEachIndexed { i, r ->
            if (i > 0) HorizontalDivider(color = Tw.line)
            Row(Modifier.fillMaxWidth().clickable(onClick = r.go).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                MapBadge(r.badge); Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(r.name, fontWeight = FontWeight.Medium, color = Tw.ink)
                    Text((if (r.badge == "creek") "Creek mouth" else (POINT_LABEL[r.badge] ?: r.badge)) + if (r.about) " · approximate" else "", fontSize = 12.sp, color = Tw.mut)
                }
                r.mile?.let { Text("mi ${mi(it)}", fontSize = 14.sp, color = Tw.mut) }
            }
        }
    }
}

@Composable
private fun KeyItem(label: String, mark: @Composable () -> Unit) = Row(verticalAlignment = Alignment.CenterVertically) { mark(); Spacer(Modifier.width(5.dp)); Text(label, fontSize = 13.sp, color = Tw.mut) }

@Composable
private fun MapButton(label: String, on: Boolean = false, onColor: Color = Tw.lakeEdge, onClick: () -> Unit, content: @Composable () -> Unit) {
    Box(Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(Color(0xEB1E2029)).semantics { contentDescription = label }
        .border(1.dp, if (on) onColor else Tw.line, RoundedCornerShape(10.dp)).clickable(onClickLabel = label, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center) { content() }
}

@Composable
private fun CloseButton(onClose: () -> Unit) = Box(Modifier.size(32.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.08f)).semantics { contentDescription = "Close" }.clickable(role = Role.Button, onClick = onClose), contentAlignment = Alignment.Center) { Text("×", fontSize = 20.sp, color = Tw.ink) }

/** A line in the card that leads to another place or regulation area. */
@Composable
private fun NearRow(small: String, name: String, far: String?, mark: @Composable () -> Unit, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Color.White.copy(alpha = 0.06f)).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        mark(); Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) { Text(small, fontSize = 12.sp, color = Tw.mut); Text(name, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Tw.ink) }
        far?.let { Text(it, fontSize = 13.sp, color = Tw.mut) }
    }
}

/** What the card says about a place, a creek or a regulation area. */
@Composable
private fun PlaceCard(scene: RiverChart.Scene, place: RiverChart.Place?, creek: RiverChart.Creek?, area: RiverChart.Area?, regs: JsonObject?, day: String, onClose: () -> Unit, onPlace: (RiverChart.Place) -> Unit, onArea: (String) -> Unit) {
    val ctx = LocalContext.current; val dam = scene.damLabel
    @Composable fun head(title: String, sub: String, mark: @Composable () -> Unit) = Row(verticalAlignment = Alignment.Top) {
        mark(); Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) { Text(title, fontWeight = FontWeight.Bold, fontSize = 17.sp, color = Tw.ink); Text(sub, fontSize = 13.sp, color = Tw.mut) }
        CloseButton(onClose)
    }
    @Composable fun rules(name: String?) {
        val r = name?.let { s -> regs?.a("sections")?.objs()?.firstOrNull { it.s("name") == s } } ?: return
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Color.White.copy(alpha = 0.04f)).padding(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Shield, null, tint = Tw.lakeEdge, modifier = Modifier.size(15.dp)); Spacer(Modifier.width(6.dp)); Text(r.s("name") ?: "", fontWeight = FontWeight.Bold, color = Tw.ink) }
            r.s("age")?.let { Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Person, null, tint = Tw.soon, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(4.dp)); Text(it, fontSize = 13.sp, color = Tw.soon) } }
            r.strings("rules").forEach { Text("• $it", fontSize = 13.sp, color = Tw.mut) }
        }
    }
    /** Coordinates to copy into a GPS unit, or to open in Maps. */
    @Composable fun where(c: Pair<Double, Double>, about: Boolean, type: String) {
        val (lon, lat) = c; val gps = RiverChart.gps(lon, lat); val clip = LocalClipboardManager.current; var copied by remember(gps) { mutableStateOf(false) }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(if (about) "GPS (approximate)" else "GPS", fontSize = 12.sp, color = Tw.mut)
            SelectionContainer(Modifier.weight(1f, fill = false)) { Text(gps, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Tw.ink) }
            Text(if (copied) "Copied" else "Copy", fontSize = 13.sp, color = Tw.lakeEdge, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) { clip.setText(AnnotatedString(gps)); copied = true }.padding(horizontal = 10.dp, vertical = 8.dp))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            // Directions only to a place you can drive to, at a published position: a wrong or mid-river spot could send someone into the water.
            if (!about && type in DRIVE) LinkButton("Directions", "https://www.google.com/maps/dir/?api=1&destination=$lat,$lon", bold = true)
            LinkButton("Open in Maps", "https://www.google.com/maps/search/?api=1&query=$lat,$lon", bold = true)
        }
        if (about && type in DRIVE) Text("No driving directions: this position is our estimate, not a published one.", fontSize = 11.sp, color = Tw.mut)
    }
    @Composable fun areas(mile: Double?) = RiverChart.areasAt(scene, mile, day).forEach { x ->
        NearRow((if (x.edge) "At or near the edge of" else "Inside") + if (x.area.season == null) "" else if (x.now) ", in force today" else ", not in force today", x.area.name, null, { AreaBar(x.area.kind, 6.dp, 32.dp) }) { onArea(x.area.name) }
    }
    @Composable fun access(mile: Double?, not: String? = null) {
        val (up, down) = RiverChart.nearestAccess(scene, mile, not)
        for ((p, way) in listOf(up to "upstream", down to "downstream")) if (p != null) NearRow("${POINT_LABEL[p.type]} $way", p.name, "${fmt(Math.abs(p.mile!! - mile!!), 1)} mi", { MapBadge(p.type, 20.dp) }) { onPlace(p) }
    }
    @Composable fun foot(text: String, what: String?) {
        Text(text, fontSize = 11.sp, color = Tw.mut)
        if (what != null) Row(Modifier.clickable { openUrl(ctx, correction(what)) }, verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Description, null, tint = Tw.lakeEdge, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(5.dp))
            Text("Suggest a correction", fontSize = 13.sp, color = Tw.lakeEdge)
        }
    }
    if (place != null) {
        val p = place.json; val type = if (place.isMouth) "creek" else place.shown
        head(place.name, (POINT_LABEL[place.shown] ?: place.type) + (place.mile?.let { " · ${if (RiverChart.estimated(place)) "about " else ""}${fmt(it, 1)} river miles below $dam" } ?: "")) { MapBadge(type, 30.dp) }
        p.s("note")?.let { Text(it, color = Tw.ink, fontSize = 15.sp) }
        rules(p.s("reg_section") ?: p.s("regSection"))
        coord(p["coord"])?.let { where(it, RiverChart.estimated(place), place.type) }
        areas(place.mile); access(place.mile, place.name)
        foot("${if (p["approx"]?.toString() == "true") "Position estimated" else "${if (RiverChart.estimated(place)) "Placed on the river by its mile, from" else "Position from"} ${p.s("source") ?: "public data"}"}. Check posted signs and the official AGFC map.", place.name)
    } else if (creek != null) {
        val mile = creek.point?.mile ?: creek.mile; val about = creek.point?.let { RiverChart.estimated(it) } ?: true
        head(creek.name, (if (creek.name.endsWith("River")) "River" else "Creek") + (mile?.let { " · meets the ${scene.riverName} ${if (about) "about " else ""}${fmt(it, 1)} river miles below $dam" } ?: "")) { MapBadge("creek", 30.dp) }
        creek.point?.json?.s("note")?.let { Text(it, color = Tw.ink, fontSize = 15.sp) }
        listOfNotNull(creek.side?.let { "Comes in on the $it side as you face downstream." }, creek.miles?.let { "About ${if (it < 10) fmt(it, 1) else fmt(it)} miles long." }).takeIf { it.isNotEmpty() }?.let { Text(it.joinToString(" "), color = Tw.ink, fontSize = 15.sp) }
        (coord(creek.point?.json?.get("coord")) ?: creek.pts.firstOrNull()?.takeIf { mile != null }?.let { scene.lonLat(it) })?.let { where(it, about, "creek") }
        areas(mile); access(mile)
        foot("Creek line from the USGS National Hydrography Dataset. Rules on the creek can differ from the river; check AGFC before you fish it.", creek.name)
    } else if (area != null) {
        head(area.name, "${if (area.kind == "closed") (if (area.season != null) "Seasonal closure" else if (RiverChart.undated(area)) "Closed" else "Closed all year") else AREA_LABEL[area.kind] ?: "Regulation area"} · ${reach(area, dam).replaceFirstChar { it.lowercase() }}") { AreaBar(area.kind, 6.dp, 36.dp) }
        seasonLine(area, day)?.let { Text(it, color = Tw.ink, fontSize = 15.sp, fontWeight = FontWeight.Bold) }
        area.json.s("note")?.let { Text(it, color = Tw.ink, fontSize = 15.sp) }
        rules(area.json.s("reg_section") ?: area.json.s("regSection"))
        RiverChart.otherSeasons(scene, area).forEach { o -> NearRow("The same water at another time of year", o.name, null, { AreaBar(o.kind, 6.dp, 32.dp) }) { onArea(o.name) } }
        RiverChart.nextTo(scene, area, day).forEach { o -> NearRow("Right next to it, in force today", o.name, null, { AreaBar(o.kind, 6.dp, 32.dp) }) { onArea(o.name) } }
        access((area.fromMile + area.toMile) / 2)
        foot("Ends are approximate. The posted signs and AGFC's own map decide where the area starts and stops.", null)
    }
}

@Composable
private fun PinEditor(p: Pin, isNew: Boolean, damTitle: String, onClose: () -> Unit, onKeep: (String, String) -> Unit, onDelete: () -> Unit) {
    // Kept as it is typed, so closing the card or touching the map never loses a note.
    var name by remember(p.at, p.lat, p.lon) { mutableStateOf(p.name) }
    var note by remember(p.at, p.lat, p.lon) { mutableStateOf(p.note) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) { Box(Modifier.weight(1f)) { PlainHead(if (isNew) "Spot saved" else "My spot") }
            Button(onClick = onClose, colors = ButtonDefaults.buttonColors(containerColor = PIN_INK, contentColor = Color.White)) { Text("Done") }; Spacer(Modifier.width(10.dp)); CloseButton(onClose) }
        OutlinedTextField(name, { name = it.take(60); onKeep(name, note) }, singleLine = true, label = { Text("Name") }, modifier = Modifier.fillMaxWidth())
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Place, null, tint = Tw.mut, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(4.dp)); Text(p.mile?.let { "About mile ${fmt(it, 1)} below $damTitle" } ?: "Off the mapped river", fontSize = 13.sp, color = Tw.mut) }
            Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Waves, null, tint = Tw.mut, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(4.dp)); Text("When saved: ${condLine(p)}", fontSize = 13.sp, color = Tw.mut) }
        }
        OutlinedTextField(note, { note = it.take(2000); onKeep(name, note) }, placeholder = { Text("Notes (flies, flows, what worked)") }, minLines = 2, modifier = Modifier.fillMaxWidth())
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            TextButton(onClick = onDelete) { Text("Delete spot", color = Tw.on) }
            Spacer(Modifier.weight(1f))
            LinkButton("Directions", "https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lon}")
        }
    }
}

/** Know before you go: collapsed by default like the Apple apps (local/<id>.json). Same blocks and order as the web app. */
@Composable
private fun KnowBeforeYouGo(l: JsonObject?, id: String) {
    if (l == null) return
    val ctx = LocalContext.current
    var open by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        Row(Modifier.fillMaxWidth().clickable { open = !open }, verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.Shield, null, tint = Tw.on, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(7.dp))
                    Text("Know before you go", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = Tw.ink)
                }
                Text("Emergency, rising water, stocking", fontSize = 12.sp, color = Tw.mut, modifier = Modifier.padding(top = 2.dp))
            }
            Icon(if (open) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore, null, tint = Tw.mut)
        }
        if (!open) return@Column
        val e = l.o("emergency"); val s = l.o("safety"); val g = l.o("generation_line")
        Block("Emergency") {
            CallRow("Call ${e.s("call_first") ?: "911"}", e.s("tip"), e.s("call_first") ?: "911", Icons.Outlined.Call)
            e.o("agfc")?.let { a -> CallRow(a.s("name") ?: "", a.s("text"), a.s("phone"), Icons.Outlined.Shield) }
            g?.let { CallRow(it.s("name") ?: "Generation line", it.s("note"), it.s("phone"), Icons.Outlined.Bolt) }
            val hosp = e.a("hospitals").objs()
            if (hosp.isNotEmpty()) {
                Text("Nearest emergency rooms", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Tw.mut, modifier = Modifier.padding(top = 8.dp))
                hosp.forEach { hs -> Column(Modifier.padding(vertical = 3.dp)) { Text(hs.s("name") ?: "", color = Tw.ink); Text(listOfNotNull(hs.s("address"), hs.s("town"), hs.s("note")).joinToString(", "), fontSize = 12.sp, color = Tw.mut) } }
            }
            if (e.strings("counties").isNotEmpty()) Text("Counties: ${e.strings("counties").joinToString("; ")}", fontSize = 12.sp, color = Tw.mut)
        }
        val rise = s.a("rise_times").objs()
        if (rise.isNotEmpty() || s.s("rise_note") != null || s.s("flow_note") != null) Block("When the water rises") {
            if (rise.isNotEmpty()) Text("About how long after the dam starts generating the rise reaches:", fontSize = 12.sp, color = Tw.mut)
            rise.forEach { r ->
                Row(Modifier.fillMaxWidth().padding(vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(r.s("place") ?: "", fontWeight = FontWeight.Medium, color = Tw.ink, modifier = Modifier.weight(1f))
                    Text(r.d("miles")?.let { "mile ${it.toInt()}" } ?: "", fontSize = 13.sp, color = Tw.mut, modifier = Modifier.padding(horizontal = 8.dp))
                    Text(r.s("hours_text") ?: r.d("hours")?.let { "${fmt(it, 1)} h" } ?: "", fontWeight = FontWeight.Bold, color = Tw.ink)
                }
            }
            s.s("rise_note")?.let { Text(it, fontSize = 14.sp, color = Tw.ink, modifier = Modifier.padding(top = 4.dp)) }
            s.s("flow_note")?.let { Text(it, fontSize = 14.sp, color = Tw.ink, modifier = Modifier.padding(top = 4.dp)) }
            listOfNotNull(s.s("rise_source"), s.s("flow_source")).takeIf { it.isNotEmpty() }?.let { Text("Sources: ${it.joinToString(" ")}", fontSize = 12.sp, color = Tw.mut, modifier = Modifier.padding(top = 4.dp)) }
        }
        if (s.strings("tips").isNotEmpty()) Block("Staying safe") {
            s.strings("tips").forEach { t -> Row(Modifier.padding(vertical = 3.dp)) { Icon(Icons.Outlined.CheckCircle, null, tint = Tw.calm, modifier = Modifier.size(15.dp).padding(top = 2.dp)); Spacer(Modifier.width(6.dp)); Text(t, fontSize = 14.sp, color = Tw.ink) } }
        }
        val camp = l.o("services").a("camping").objs()
        if (camp.isNotEmpty()) Block("Camping") {
            camp.forEach { c ->
                Column(Modifier.padding(vertical = 4.dp)) {
                    Text(c.s("name") ?: "", fontWeight = FontWeight.Bold, color = Tw.ink)
                    (c.s("where") ?: c.s("location"))?.let { Text(it, fontSize = 12.sp, color = Tw.mut) }
                    c.s("note")?.let { Text(it, fontSize = 12.sp, color = Tw.mut) }
                    Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Chip("Details", Icons.Outlined.Link, c.s("url"))
                        c.s("phone")?.let { Chip("Call", Icons.Outlined.Call, "tel:" + it.filter { ch -> ch.isDigit() }) }
                    }
                }
            }
        }
        l.o("stocking")?.let { st ->
            val rows = st.a("rows").objs()
            if (rows.isNotEmpty()) Block(st.s("year")?.let { "Trout stocked in $it" } ?: "Trout stocked") {
                rows.forEach { r -> Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) { Text(r.s("what") ?: "", color = Tw.ink, modifier = Modifier.weight(1f)); Text(fmt(r.d("count")), color = Tw.mut) } }
                st.d("total")?.let { Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) { Text("Total", fontWeight = FontWeight.Bold, color = Tw.ink, modifier = Modifier.weight(1f)); Text(fmt(it), fontWeight = FontWeight.Bold, color = Tw.ink) } }
                st.s("note")?.let { Text(it, fontSize = 12.sp, color = Tw.mut) }
                st.o("source")?.let { src -> LinkButton(src.s("name") ?: "Source", src.s("url")) }
            }
        }
        l.s("cell_coverage")?.let { Block("Cell coverage") { Text(it, fontSize = 14.sp, color = Tw.ink) } }
        l.s("disclaimer")?.let { NoteText(it) }
        Row(Modifier.padding(top = 8.dp).clickable { openUrl(ctx, correction("know before you go, ${l.s("river") ?: id}")) }, verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Description, null, tint = Tw.lakeEdge, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(5.dp))
            Text("Know something we don't? Suggest a correction", fontSize = 13.sp, color = Tw.lakeEdge)
        }
    }
}

@Composable
private fun Block(t: String, content: @Composable () -> Unit) {
    HorizontalDivider(Modifier.padding(top = 12.dp, bottom = 8.dp), color = Tw.line)
    Text(t, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Tw.ink, modifier = Modifier.padding(bottom = 4.dp))
    content()
}

@Composable
private fun CallRow(name: String, detail: String?, phone: String?, icon: androidx.compose.ui.graphics.vector.ImageVector) {
    if (phone == null) return
    val ctx = LocalContext.current
    Row(Modifier.fillMaxWidth().clickable { ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + phone.filter { it.isDigit() || it == '+' }))) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = Tw.lakeEdge, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) { Text(name, fontWeight = FontWeight.Bold, color = Tw.ink); detail?.let { Text(it, fontSize = 12.sp, color = Tw.mut) } }
        Text(phone, color = Tw.lakeEdge, fontWeight = FontWeight.SemiBold)
    }
}
