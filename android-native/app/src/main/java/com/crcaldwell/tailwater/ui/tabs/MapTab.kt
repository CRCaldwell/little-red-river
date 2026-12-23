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
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.ZoomOutMap
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.Sos
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.crcaldwell.tailwater.data.a
import com.crcaldwell.tailwater.data.arr
import com.crcaldwell.tailwater.data.d
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.o
import com.crcaldwell.tailwater.data.obj
import com.crcaldwell.tailwater.data.objs
import com.crcaldwell.tailwater.data.s
import com.crcaldwell.tailwater.data.strings
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.theme.LocalGenColors
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Call
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.Waves
import androidx.compose.material.icons.outlined.Link
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.currentForPin
import androidx.compose.runtime.rememberUpdatedState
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
import kotlin.math.min

val POINT_LABEL = mapOf("ramp" to "Boat ramp", "walkin" to "Walk-in access", "shoal" to "Shoal", "youth" to "Youth fishing area", "dock" to "Trout dock", "lodge" to "Lodging", "landmark" to "Landmark")
val POINT_COLOR = mapOf("ramp" to Color(0xFFF2F2F2), "walkin" to Color(0xFFBFE6FF), "shoal" to Color(0xFF8CD9CC), "youth" to Color(0xFFFFD64D), "dock" to Color(0xFFE0C28A), "lodge" to Color(0xFFE0C28A), "landmark" to Color(0xFF9FB1B8))
val AREA_COLOR = mapOf("cr" to Color(0xFFF25C66), "seasonal" to Color(0xFFFA9E4D), "special" to Color(0xFFBA85F2))
val AREA_LABEL = mapOf("cr" to "Catch-and-release", "seasonal" to "Seasonal catch-and-release", "special" to "Special regulations")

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

private fun loadPins(ctx: Context, id: String): List<Pin> = runCatching {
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

/** Map tab, in the Apple apps' order: map, your location, Know before you go, details, legend, My spots, official map, areas, access list. */
@Composable
fun MapTab(id: String, regs: JsonObject? = null, feed: DamFeed? = null) {
    val repo = LocalRepo.current
    val m by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<JsonObject>?>(null, id) { value = repo?.jsonFile("maps/$id.json", 24 * 3600_000L) }
    val local by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<JsonObject>?>(null, id) { value = repo?.jsonFile("local/$id.json") }
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text("Map", fontFamily = Serif, fontWeight = FontWeight.Bold, fontSize = 24.sp, color = Tw.ink)
        val map = m
        if (map == null) { if (repo != null) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally)) else Text("Map unavailable right now.", color = Tw.mut); return@Column }
        if (map.offline || local?.offline == true) com.crcaldwell.tailwater.ui.OfflineBanner()
        RiverMapView(map.value, id, local?.value, regs, feed)
    }
}

@SuppressLint("MissingPermission")
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RiverMapView(m: JsonObject, id: String, local: JsonObject?, regs: JsonObject?, feed: DamFeed?) {
    val ctx = LocalContext.current
    val newest by rememberUpdatedState(feed) // the map stays up while the reading behind it is refreshed
    val bbox = m.a("mapBbox").ifEmpty { m.a("bbox") }.mapNotNull { (it as? JsonPrimitive)?.content?.toDoubleOrNull() }
    if (bbox.size < 4) return
    val lake = m.a("lake").map { line(it) }
    val creeks = m.o("creeks")?.values?.map { line(it) } ?: emptyList()
    val river = line(m["riverLine"])
    val areaObjs = m.a("areas").objs()
    val areas = areaObjs.map { (it.s("kind") ?: "special") to line(it["line"]) }
    val allPoints = m.a("points").objs()
    val points = allPoints.filter { coord(it["coord"]) != null }
    val dam = coord(m["dam"])
    val damTitle = m.s("damLabel") ?: "${m.s("name") ?: ""} Dam"
    val riverName = m.s("river") ?: "river"

    var canvas by remember { mutableStateOf(IntSize.Zero) }
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var selected by remember { mutableStateOf<JsonObject?>(null) }
    var pins by remember(id) { mutableStateOf(loadPins(ctx, id)) }
    var you by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var openPin by remember { mutableStateOf<Int?>(null) }
    var newPin by remember { mutableStateOf(false) }
    var placing by remember { mutableStateOf(false) }
    var locMsg by remember { mutableStateOf<String?>(null) }

    // Projection to the canvas at scale 1 (same maths as the web app's projection()).
    val (x0, y0, x1, y1) = bbox
    val k = cos(Math.toRadians((y0 + y1) / 2))
    val pad = 24f
    val w = canvas.width.toFloat().coerceAtLeast(1f); val h = canvas.height.toFloat().coerceAtLeast(1f)
    val s0 = min((w - 2 * pad) / ((x1 - x0) * k), (h - 2 * pad) / (y1 - y0))
    val ox = w / 2 - ((x1 - x0) * k * s0).toFloat() / 2; val oy = h / 2 - ((y1 - y0) * s0).toFloat() / 2
    fun base(lon: Double, lat: Double) = Offset((ox + (lon - x0) * k * s0).toFloat(), (oy + (y1 - lat) * s0).toFloat())
    fun scr(lon: Double, lat: Double) = base(lon, lat) * scale + offset
    fun unproject(p: Offset): Pair<Double, Double> { val b = (p - offset) / scale; return (x0 + (b.x - ox) / (k * s0)) to (y1 - (b.y - oy) / s0) }

    fun addPin(lon: Double, lat: Double) {
        val l = locate(river, lon, lat)
        val current = newest?.currentForPin()
        pins = pins + Pin("My spot", "", Math.round(lat * 1e5) / 1e5, Math.round(lon * 1e5) / 1e5, Instant.now().toString(),
            l?.takeIf { it.second < 1609 }?.let { Math.round(it.first * 100) / 100.0 }, current?.releaseCfs, current?.unitsEquiv, current?.lakeFt)
        savePins(ctx, id, pins); placing = false; selected = null; openPin = pins.size - 1; newPin = true
    }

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

    val tm = rememberTextMeasurer()
    val labelStyle = TextStyle(fontSize = 10.sp, color = Color(0xFFE8EEF2), fontWeight = FontWeight.Medium)
    val lmStyle = labelStyle.copy(fontSize = 9.sp, color = Color(0xFF9FB1B8), fontWeight = FontWeight.Normal)
    val damStyle = labelStyle.copy(color = Tw.gen, fontWeight = FontWeight.Bold)

    Box(Modifier.fillMaxWidth().height(440.dp).clip(RoundedCornerShape(16.dp)).background(Color(0xFF0D1219)).border(1.dp, Tw.line, RoundedCornerShape(16.dp))) {
        Canvas(Modifier.matchParentSize().onSizeChanged { canvas = it }
            .pointerInput(Unit) {
                detectTransformGestures { centroid, pan, zoom, _ ->
                    val ns = (scale * zoom).coerceIn(1f, 24f)
                    offset = (offset - centroid) * (ns / scale) + centroid + pan
                    scale = ns
                }
            }
            .pointerInput(points, pins, scale, offset, placing) {
                detectTapGestures(
                    onTap = { t ->
                        if (placing) { val (lon, lat) = unproject(t); addPin(lon, lat); return@detectTapGestures }
                        val hitPin = pins.indexOfFirst { p -> (scr(p.lon, p.lat) - t).getDistance() < 24.dp.toPx() }
                        if (hitPin >= 0) { openPin = hitPin; newPin = false; selected = null; return@detectTapGestures }
                        val hit = points.minByOrNull { p -> val c = coord(p["coord"])!!; (scr(c.first, c.second) - t).getDistance() }
                            ?.takeIf { p -> val c = coord(p["coord"])!!; (scr(c.first, c.second) - t).getDistance() < 24.dp.toPx() }
                        if (hit != null) { selected = hit; openPin = null }
                    },
                    onLongPress = { t -> val (lon, lat) = unproject(t); addPin(lon, lat) },
                )
            }) {
            if (canvas == IntSize.Zero) return@Canvas
            fun path(l: List<Pair<Double, Double>>, close: Boolean = false) = Path().apply {
                l.forEachIndexed { i, (lon, lat) -> val p = scr(lon, lat); if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) }
                if (close) close()
            }
            lake.forEach { val p = path(it, true); drawPath(p, Tw.lake); drawPath(p, Tw.lakeEdge, style = Stroke(1.dp.toPx())) }
            creeks.forEach { drawPath(path(it), Color(0xFF6BB89E).copy(alpha = 0.8f), style = Stroke(1.5.dp.toPx())) }
            val rp = path(river)
            drawPath(rp, Tw.river.copy(alpha = 0.25f), style = Stroke(9.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            drawPath(rp, Tw.river, style = Stroke(3.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            areas.forEach { (kind, l) -> drawPath(path(l), (AREA_COLOR[kind] ?: AREA_COLOR["cr"]!!).copy(alpha = 0.9f), style = Stroke(7.dp.toPx(), cap = StrokeCap.Round)) }
            dam?.let { val p = scr(it.first, it.second); val r = 6.dp.toPx(); drawRoundRect(Tw.gen, p - Offset(r, r), Size(2 * r, 2 * r), androidx.compose.ui.geometry.CornerRadius(3.dp.toPx())) }
            points.forEach { pt ->
                val c = coord(pt["coord"])!!; val p = scr(c.first, c.second)
                val type = pt.s("type") ?: ""
                drawCircle(Color.Black.copy(alpha = 0.6f), (if (type == "landmark") 4f else 6f) * density, p)
                drawCircle(POINT_COLOR[type] ?: Color.White, (if (type == "landmark") 3.2f else 4.8f) * density, p)
                if (selected == pt) drawCircle(Color.White, 12.dp.toPx(), p, style = Stroke(2.dp.toPx()))
            }
            // Labels: greedy placement, right of the dot then left; skipped where they would overlap (like the Apple and web apps).
            val boxes = mutableListOf<androidx.compose.ui.geometry.Rect>()
            fun tryPlace(p: Offset, text: String, style: TextStyle) {
                val lay = tm.measure(text, style)
                val gap = 8.dp.toPx(); val tw = lay.size.width.toFloat(); val th = lay.size.height.toFloat()
                for (right in listOf(true, false)) {
                    val left = if (right) p.x + gap else p.x - gap - tw
                    val r = androidx.compose.ui.geometry.Rect(left, p.y - th / 2, left + tw, p.y + th / 2)
                    if (r.left < 0 || r.right > size.width || r.top < 0 || r.bottom > size.height || boxes.any { it.overlaps(r) }) continue
                    boxes += r
                    for ((dx, dy) in listOf(-1f to 0f, 1f to 0f, 0f to -1f, 0f to 1f)) drawText(lay, color = Color(0xFF0D1219), topLeft = Offset(r.left + dx * 1.5f, r.top + dy * 1.5f))
                    drawText(lay, topLeft = Offset(r.left, r.top))
                    return
                }
            }
            dam?.let { tryPlace(scr(it.first, it.second), damTitle, damStyle) }
            points.sortedBy { if (it.s("type") == "landmark") 1 else 0 }.forEach { pt ->
                val c = coord(pt["coord"])!!
                tryPlace(scr(c.first, c.second), pt.s("name") ?: "", if (pt.s("type") == "landmark") lmStyle else labelStyle)
            }
            pins.forEach { pin ->
                val p = scr(pin.lon, pin.lat)
                val tri = Path().apply { moveTo(p.x, p.y); lineTo(p.x - 7.dp.toPx(), p.y - 14.dp.toPx()); lineTo(p.x + 7.dp.toPx(), p.y - 14.dp.toPx()); close() }
                drawPath(tri, Tw.pin); drawCircle(Tw.pin, 8.dp.toPx(), Offset(p.x, p.y - 16.dp.toPx()))
            }
            you?.let { val p = scr(it.first, it.second); drawCircle(Color(0xFF3385FF).copy(alpha = 0.3f), 16.dp.toPx(), p); drawCircle(Color.White, 8.dp.toPx(), p); drawCircle(Color(0xFF3385FF), 6.dp.toPx(), p) }
        }
        Column(Modifier.align(Alignment.TopEnd).padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            fun zoomBy(f: Float) { val c = Offset(w / 2, h / 2); val ns = (scale * f).coerceIn(1f, 24f); offset = (offset - c) * (ns / scale) + c; scale = ns }
            MapButton("Zoom in", onClick = { zoomBy(1.5f) }) { Text("+", fontSize = 20.sp, color = Tw.ink) }
            MapButton("Zoom out", onClick = { zoomBy(1 / 1.5f) }) { Text("−", fontSize = 20.sp, color = Tw.ink) }
            MapButton("Reset zoom", onClick = { scale = 1f; offset = Offset.Zero }) { Text("↺", fontSize = 20.sp, color = Tw.ink) }
            MapButton("Show my location", on = watching, onColor = Color(0xFF3385FF), onClick = {
                if (watching) { watching = false; you = null }
                else if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) watching = true
                else perm.launch(Manifest.permission.ACCESS_FINE_LOCATION)
            }) { Icon(Icons.Outlined.Place, null, tint = if (watching) Color(0xFF3385FF) else Tw.ink, modifier = Modifier.size(20.dp)) }
            MapButton("Save a spot: tap the map", on = placing, onColor = Tw.pin, onClick = { placing = !placing }) {
                Box { Icon(Icons.Outlined.Place, null, tint = if (placing) Tw.pin else Tw.ink, modifier = Modifier.size(20.dp)); Text("+", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = if (placing) Tw.pin else Tw.ink, modifier = Modifier.align(Alignment.TopEnd).padding(start = 14.dp)) }
            }
            you?.let { (lon, lat) -> MapButton("Save a spot where I am", onClick = { addPin(lon, lat) }) { Text("⊕", fontSize = 22.sp, color = Tw.pin) } }
        }
        Text(if (placing) "Tap the map where you want to save a spot" else "Pinch to zoom · tap a dot for details",
            fontSize = 11.sp, color = Tw.mut,
            modifier = Modifier.align(Alignment.BottomStart).padding(10.dp).clip(CircleShape).background(Color(0xB30D1219)).padding(horizontal = 8.dp, vertical = 2.dp))
    }

    // Your location line.
    val y = you
    if (y != null) {
        val l = locate(river, y.first, y.second)
        val near = l?.let { ll -> allPoints.filter { it.d("mile") != null }.minByOrNull { Math.abs(it.d("mile")!! - ll.first) }?.takeIf { Math.abs(it.d("mile")!! - ll.first) <= 0.5 } }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Place, null, tint = Color(0xFF3385FF), modifier = Modifier.size(16.dp)); Spacer(Modifier.width(6.dp))
            Text(if (l != null && l.second < 1609) "You're at about mile ${fmt(l.first, 1)} below $damTitle${near?.let { " · near ${it.s("name")}" } ?: ""}"
                else "You're ${fmt((l?.second ?: 0.0) / 1609.34)} mi from the mapped $riverName, so you're off this map.",
                fontWeight = FontWeight.Medium, color = Tw.ink, modifier = Modifier.weight(1f))
            Text("Stays on this device", fontSize = 11.sp, color = Tw.mut)
        }
    } else if (watching) Text("Finding your location…", fontWeight = FontWeight.Medium, color = Tw.ink)
    locMsg?.let { Text(it, fontWeight = FontWeight.Medium, color = Tw.ink) }

    KnowBeforeYouGo(local, id)

    // Detail: a tapped point, or a saved spot being edited.
    openPin?.let { i -> pins.getOrNull(i)?.let { p -> PinEditor(p, newPin, damTitle,
        onSave = { name, note -> pins = pins.toMutableList().also { it[i] = p.copy(name = name.trim().take(60).ifBlank { "My spot" }, note = note.take(2000)) }; savePins(ctx, id, pins); openPin = null },
        onDelete = { pins = pins.toMutableList().also { it.removeAt(i) }; savePins(ctx, id, pins); openPin = null }) } }
    selected?.let { p -> PointDetail(p, damTitle, regs) }

    FlowRow(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        points.mapNotNull { it.s("type") }.distinct().forEach { t -> LegendDot(POINT_COLOR[t] ?: Color.White, POINT_LABEL[t] ?: t, round = true) }
        areas.map { it.first }.distinct().forEach { kk -> LegendDot(AREA_COLOR[kk] ?: Color.White, AREA_LABEL[kk] ?: kk, round = false) }
        LegendDot(Tw.gen, "Dam", round = false, square = true)
    }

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
        if (pins.isEmpty()) NoteText("Tap the pin button on the map, then tap a spot to save it with your notes. When you're on the river with location on, the + button saves where you're standing.")
        pins.withIndex().sortedBy { it.value.mile ?: 0.0 }.forEach { (i, p) ->
            Row(Modifier.fillMaxWidth().clickable { openPin = i; newPin = false; selected = null }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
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
    val official = m.a("officialMap").objs()
    if (official.isNotEmpty()) Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        official.forEach { o ->
            Row(Modifier.padding(vertical = 4.dp).clickable { o.s("url")?.takeIf { it.startsWith("https://") }?.let { openUrl(ctx, it) } }, verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Description, null, tint = Tw.lakeEdge, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(6.dp))
                Text(o.s("title") ?: "Official map", color = Tw.lakeEdge, fontSize = 15.sp)
            }
        }
        NoteText("Official maps open AGFC's own PDF.")
    }

    // Regulation areas.
    if (areaObjs.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PlainHead("Regulation areas")
        areaObjs.forEach { a ->
            Row(Modifier.fillMaxWidth().panel().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(16.dp, 5.dp).background(AREA_COLOR[a.s("kind")] ?: AREA_COLOR["cr"]!!, RoundedCornerShape(3.dp)))
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(a.s("name") ?: "", fontWeight = FontWeight.Bold, color = Tw.ink)
                    Text("About mile ${mi(a.d("fromMile"))}–${mi(a.d("toMile"))} below $damTitle${a.s("note")?.let { ". $it" } ?: ""}", fontSize = 13.sp, color = Tw.mut)
                }
            }
        }
    }

    // Access and landmarks.
    Column(Modifier.fillMaxWidth().panel().padding(16.dp)) {
        PlainHead("Access and landmarks")
        Spacer(Modifier.height(6.dp))
        allPoints.forEachIndexed { i, p ->
            if (i > 0) HorizontalDivider(color = Tw.line)
            Row(Modifier.fillMaxWidth().clickable { selected = p; openPin = null }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).background(POINT_COLOR[p.s("type")] ?: Color.White, CircleShape))
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(p.s("name") ?: "", fontWeight = FontWeight.Medium, color = Tw.ink)
                    Text(POINT_LABEL[p.s("type")] ?: p.s("type") ?: "", fontSize = 12.sp, color = Tw.mut)
                }
                p.d("mile")?.let { Text("mi ${mi(it)}", fontSize = 14.sp, color = Tw.mut) }
            }
        }
    }
    m.s("note")?.let { NoteText(it) }
    Text("River and lake outlines: ${m.s("geometrySource") ?: "USGS National Hydrography Dataset"}.", fontSize = 11.sp, color = Tw.mut)
}

@Composable
private fun MapButton(label: String, on: Boolean = false, onColor: Color = Tw.lakeEdge, onClick: () -> Unit, content: @Composable () -> Unit) {
    Box(Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(Color(0xE61E2029))
        .border(1.dp, if (on) onColor else Tw.line, RoundedCornerShape(10.dp)).clickable(onClickLabel = label, onClick = onClick),
        contentAlignment = Alignment.Center) { content() }
}

@Composable
private fun PointDetail(p: JsonObject, damTitle: String, regs: JsonObject?) {
    val ctx = LocalContext.current
    val col = POINT_COLOR[p.s("type")] ?: Color.White
    val sec = p.s("reg_section") ?: p.s("regSection")
    val rs = sec?.let { s -> regs?.a("sections")?.objs()?.firstOrNull { it.s("name") == s } }
    val c = coord(p["coord"])
    Column(Modifier.fillMaxWidth().panel(edge = col.copy(alpha = 0.5f)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(14.dp).background(col, CircleShape)); Spacer(Modifier.width(10.dp))
            Column {
                Text(p.s("name") ?: "", fontWeight = FontWeight.Bold, fontSize = 17.sp, color = Tw.ink)
                Text((POINT_LABEL[p.s("type")] ?: p.s("type") ?: "") + (p.d("mile")?.let { " · about mile ${mi(it)} below $damTitle" } ?: ""), fontSize = 13.sp, color = Tw.mut)
            }
        }
        p.s("note")?.let { Text(it, color = Tw.ink, fontSize = 15.sp) }
        rs?.let { r ->
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Color.White.copy(alpha = 0.04f)).padding(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Shield, null, tint = Tw.lakeEdge, modifier = Modifier.size(15.dp)); Spacer(Modifier.width(6.dp)); Text(r.s("name") ?: "", fontWeight = FontWeight.Bold, color = Tw.ink) }
                r.s("age")?.let { Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Person, null, tint = Tw.soon, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(4.dp)); Text(it, fontSize = 13.sp, color = Tw.soon) } }
                r.strings("rules").forEach { Text("• $it", fontSize = 13.sp, color = Tw.mut) }
            }
        }
        c?.let { (lon, lat) ->
            Row(Modifier.fillMaxWidth()) {
                LinkButton("Open in Maps", "https://www.google.com/maps/search/?api=1&query=$lat,$lon", bold = true)
                Spacer(Modifier.weight(1f))
                LinkButton("Directions", "https://www.google.com/maps/dir/?api=1&destination=$lat,$lon")
            }
        }
        Text("Position ${if (p["approx"]?.toString() == "true") "estimated" else "from ${p.s("source") ?: "public data"}"}. Check posted signs and the official AGFC map.", fontSize = 11.sp, color = Tw.mut)
        Row(Modifier.clickable { openUrl(ctx, correction(p.s("name") ?: "map point")) }, verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Description, null, tint = Tw.lakeEdge, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(5.dp))
            Text("Suggest a correction", fontSize = 13.sp, color = Tw.lakeEdge)
        }
    }
}

@Composable
private fun PinEditor(p: Pin, isNew: Boolean, damTitle: String, onSave: (String, String) -> Unit, onDelete: () -> Unit) {
    var name by remember(p) { mutableStateOf(p.name) }
    var note by remember(p) { mutableStateOf(p.note) }
    Column(Modifier.fillMaxWidth().panel().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PlainHead(if (isNew) "New spot" else "My spot")
        OutlinedTextField(name, { name = it.take(60) }, singleLine = true, label = { Text("Name") }, modifier = Modifier.fillMaxWidth())
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Place, null, tint = Tw.mut, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(4.dp)); Text(p.mile?.let { "About mile ${fmt(it, 1)} below $damTitle" } ?: "Off the mapped river", fontSize = 13.sp, color = Tw.mut) }
            Row(verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Outlined.Waves, null, tint = Tw.mut, modifier = Modifier.size(14.dp)); Spacer(Modifier.width(4.dp)); Text("When saved: ${condLine(p)}", fontSize = 13.sp, color = Tw.mut) }
        }
        OutlinedTextField(note, { note = it.take(2000) }, placeholder = { Text("Notes (flies, flows, what worked)") }, minLines = 3, modifier = Modifier.fillMaxWidth())
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            FilledTonalButton(onClick = { onSave(name, note) }) { Text("Save") }
            TextButton(onClick = onDelete) { Text("Delete spot", color = Tw.on) }
            Spacer(Modifier.weight(1f))
            LinkButton("Directions", "https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lon}")
        }
    }
}

@Composable
private fun LegendDot(c: Color, label: String, round: Boolean, square: Boolean = false) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        val mod = when { round -> Modifier.size(10.dp).background(c, CircleShape); square -> Modifier.size(10.dp).background(c, RoundedCornerShape(3.dp)); else -> Modifier.size(16.dp, 5.dp).background(c, RoundedCornerShape(3.dp)) }
        Box(mod)
        Spacer(Modifier.width(5.dp))
        Text(label, fontSize = 13.sp, color = Tw.mut)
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
