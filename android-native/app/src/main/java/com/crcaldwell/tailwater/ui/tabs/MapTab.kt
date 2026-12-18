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
import androidx.compose.material3.AlertDialog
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

/** Private saved spots, kept only on this phone (same idea as the other apps). */
data class Pin(val name: String, val note: String, val lat: Double, val lon: Double)

private fun loadPins(ctx: Context, id: String): List<Pin> = runCatching {
    val t = ctx.getSharedPreferences("pins", Context.MODE_PRIVATE).getString(id, null) ?: return emptyList()
    com.crcaldwell.tailwater.data.FeedRepository.json.parseToJsonElement(t).arr().objs().map { Pin(it.s("name") ?: "My spot", it.s("note") ?: "", it.d("lat") ?: 0.0, it.d("lon") ?: 0.0) }
}.getOrDefault(emptyList())

private fun savePins(ctx: Context, id: String, pins: List<Pin>) {
    val j = buildJsonArray { pins.forEach { p -> add(buildJsonObject { put("name", p.name); put("note", p.note); put("lat", p.lat); put("lon", p.lon) }) } }
    ctx.getSharedPreferences("pins", Context.MODE_PRIVATE).edit().putString(id, j.toString()).apply()
}

@Composable
fun MapTab(id: String) {
    val repo = LocalRepo.current
    val m by produceState<JsonObject?>(null, id) { value = repo?.jsonFile("maps/$id.json", 24 * 3600_000L) }
    val local by produceState<JsonObject?>(null, id) { value = repo?.jsonFile("local/$id.json") }
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        val map = m
        if (map == null) { if (repo != null) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally)) else Text("Map unavailable right now."); return@Column }
        RiverMapView(map, id)
        KnowBeforeYouGo(local)
    }
}

@SuppressLint("MissingPermission")
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RiverMapView(m: JsonObject, id: String) {
    val ctx = LocalContext.current
    val bbox = m.a("mapBbox").ifEmpty { m.a("bbox") }.mapNotNull { (it as? JsonPrimitive)?.content?.toDoubleOrNull() }
    if (bbox.size < 4) return
    val lake = m.a("lake").map { line(it) }
    val creeks = m.o("creeks")?.values?.map { line(it) } ?: emptyList()
    val river = line(m["riverLine"])
    val areas = m.a("areas").objs().map { (it.s("kind") ?: "special") to line(it["line"]) }
    val points = m.a("points").objs().filter { coord(it["coord"]) != null }
    val dam = coord(m["dam"])

    var canvas by remember { mutableStateOf(IntSize.Zero) }
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var selected by remember { mutableStateOf<JsonObject?>(null) }
    var pins by remember(id) { mutableStateOf(loadPins(ctx, id)) }
    var you by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var newPinAt by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var openPin by remember { mutableStateOf<Int?>(null) }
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
        if (ok) watching = true else locMsg = "Location is off. Allow location for Tailwaters to see where you are on the river."
    }

    val lakeCol = MaterialTheme.colorScheme.primary.copy(alpha = 0.55f)
    val riverCol = Color(0xFF7DC7F5)
    val genCol = LocalGenColors.current.gen
    val pinCol = MaterialTheme.colorScheme.tertiary

    Box(Modifier.fillMaxWidth().aspectRatio(0.85f).clip(RoundedCornerShape(16.dp)).background(MaterialTheme.colorScheme.surfaceContainerLowest)) {
        Canvas(Modifier.matchParentSize().onSizeChanged { canvas = it }
            .pointerInput(Unit) {
                detectTransformGestures { centroid, pan, zoom, _ ->
                    val ns = (scale * zoom).coerceIn(1f, 24f)
                    offset = (offset - centroid) * (ns / scale) + centroid + pan
                    scale = ns
                }
            }
            .pointerInput(points, pins, scale, offset) {
                detectTapGestures(
                    onTap = { t ->
                        val hitPin = pins.indexOfFirst { p -> (scr(p.lon, p.lat) - t).getDistance() < 28.dp.toPx() }
                        if (hitPin >= 0) { openPin = hitPin; return@detectTapGestures }
                        selected = points.minByOrNull { p -> val c = coord(p["coord"])!!; (scr(c.first, c.second) - t).getDistance() }
                            ?.takeIf { p -> val c = coord(p["coord"])!!; (scr(c.first, c.second) - t).getDistance() < 28.dp.toPx() }
                    },
                    onLongPress = { t -> newPinAt = unproject(t) },
                )
            }) {
            if (canvas == IntSize.Zero) return@Canvas
            fun path(l: List<Pair<Double, Double>>, close: Boolean = false) = Path().apply {
                l.forEachIndexed { i, (lon, lat) -> val p = scr(lon, lat); if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) }
                if (close) close()
            }
            lake.forEach { drawPath(path(it, true), lakeCol) }
            creeks.forEach { drawPath(path(it), Color(0xFF6BB89E).copy(alpha = 0.8f), style = Stroke(1.5.dp.toPx())) }
            val rp = path(river)
            drawPath(rp, riverCol.copy(alpha = 0.25f), style = Stroke(9.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            drawPath(rp, riverCol, style = Stroke(3.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            areas.forEach { (kind, l) -> drawPath(path(l), (AREA_COLOR[kind] ?: AREA_COLOR["special"]!!).copy(alpha = 0.9f), style = Stroke(7.dp.toPx(), cap = StrokeCap.Round)) }
            dam?.let { val p = scr(it.first, it.second); val r = 9.dp.toPx(); drawRect(genCol, p - Offset(r, r), Size(2 * r, 2 * r)) }
            points.forEach { pt ->
                val c = coord(pt["coord"])!!; val p = scr(c.first, c.second)
                val type = pt.s("type") ?: ""
                drawCircle(Color.Black.copy(alpha = 0.6f), (if (type == "landmark") 5.5f else 8.5f) * density, p)
                drawCircle(POINT_COLOR[type] ?: Color.White, (if (type == "landmark") 4.5f else 7f) * density, p)
                if (selected == pt) drawCircle(Color.White, 13.dp.toPx(), p, style = Stroke(2.dp.toPx()))
            }
            pins.forEach { pin ->
                val p = scr(pin.lon, pin.lat)
                val tri = Path().apply { moveTo(p.x, p.y); lineTo(p.x - 7.dp.toPx(), p.y - 14.dp.toPx()); lineTo(p.x + 7.dp.toPx(), p.y - 14.dp.toPx()); close() }
                drawPath(tri, pinCol); drawCircle(pinCol, 8.dp.toPx(), Offset(p.x, p.y - 16.dp.toPx()))
            }
            you?.let { val p = scr(it.first, it.second); drawCircle(Color(0xFF4FA3FF).copy(alpha = 0.3f), 16.dp.toPx(), p); drawCircle(Color.White, 8.dp.toPx(), p); drawCircle(Color(0xFF4FA3FF), 6.dp.toPx(), p) }
        }
        Column(Modifier.align(Alignment.TopEnd).padding(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            fun zoomBy(f: Float) { val c = Offset(w / 2, h / 2); val ns = (scale * f).coerceIn(1f, 24f); offset = (offset - c) * (ns / scale) + c; scale = ns }
            SmallFloatingActionButton(onClick = { zoomBy(1.5f) }) { Icon(Icons.Filled.Add, "Zoom in") }
            SmallFloatingActionButton(onClick = { zoomBy(1 / 1.5f) }) { Icon(Icons.Filled.Remove, "Zoom out") }
            SmallFloatingActionButton(onClick = { scale = 1f; offset = Offset.Zero }) { Icon(Icons.Filled.ZoomOutMap, "Show whole river") }
            SmallFloatingActionButton(onClick = {
                if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) watching = true
                else perm.launch(Manifest.permission.ACCESS_FINE_LOCATION)
            }) { Icon(Icons.Filled.MyLocation, "Show my location") }
        }
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        points.mapNotNull { it.s("type") }.distinct().forEach { t -> LegendDot(POINT_COLOR[t] ?: Color.White, POINT_LABEL[t] ?: t, round = true) }
        areas.map { it.first }.distinct().forEach { k -> LegendDot(AREA_COLOR[k] ?: Color.White, AREA_LABEL[k] ?: k, round = false) }
        LegendDot(genCol, "Dam", round = false)
    }
    locMsg?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error) }
    Text("Pinch to zoom, tap a dot for details, long-press to save a spot.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)

    selected?.let { p ->
        val c = coord(p["coord"])!!
        SectionCard(p.s("name") ?: "", listOfNotNull(POINT_LABEL[p.s("type")] ?: p.s("type"), p.d("mile")?.let { "river mile ${fmt(it, 1)}" }, if (p["approx"]?.toString() == "true") "position approximate" else null).joinToString(" · ")) {
            p.s("note")?.let { Text(it, style = MaterialTheme.typography.bodyMedium) }
            LinkButton("Directions", "https://www.google.com/maps/dir/?api=1&destination=${c.second},${c.first}")
            listOfNotNull(p.s("source"), p.s("access_source")).joinToString(" · ").takeIf { it.isNotBlank() }?.let { Note(it) }
        }
    }

    SectionCard("My spots", "Private: kept only on this phone.") {
        if (pins.isEmpty()) Text("Long-press the map to save a spot, or save where you are standing.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        pins.forEachIndexed { i, p ->
            Row(Modifier.fillMaxWidth().clickable { openPin = i }.padding(vertical = 8.dp)) {
                Text(p.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, modifier = Modifier.width(140.dp))
                Text(p.note.take(60), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        FilledTonalButton(onClick = {
            val y = you
            if (y != null) newPinAt = y
            else if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) { watching = true; locMsg = "Finding you… tap again in a moment." }
            else perm.launch(Manifest.permission.ACCESS_FINE_LOCATION)
        }, modifier = Modifier.padding(top = 8.dp)) { Text("Save where I am") }
    }
    m.s("note")?.let { Note(it) }
    m.s("geometrySource")?.let { Note("Geometry: $it") }
    m.a("officialMap").objs().forEach { LinkButton(it.s("title") ?: "Official map", it.s("url")) }

    newPinAt?.let { (lon, lat) ->
        var name by remember { mutableStateOf("My spot") }
        AlertDialog(onDismissRequest = { newPinAt = null }, title = { Text("Save this spot") },
            text = { Column { Text("Saved only on this phone.", style = MaterialTheme.typography.bodySmall); OutlinedTextField(name, { name = it.take(60) }, singleLine = true, label = { Text("Name") }) } },
            confirmButton = { TextButton(onClick = { pins = pins + Pin(name.ifBlank { "My spot" }, "", lat, lon); savePins(ctx, id, pins); newPinAt = null }) { Text("Save") } },
            dismissButton = { TextButton(onClick = { newPinAt = null }) { Text("Cancel") } })
    }
    openPin?.let { i ->
        val p = pins.getOrNull(i) ?: return@let
        var note by remember(i) { mutableStateOf(p.note) }
        AlertDialog(onDismissRequest = { openPin = null }, title = { Text(p.name) },
            text = {
                Column {
                    Text("Your saved spot · ${fmt(p.lat, 5)}, ${fmt(p.lon, 5)}", style = MaterialTheme.typography.bodySmall)
                    OutlinedTextField(note, { note = it.take(2000) }, label = { Text("Notes (flies, flows, what worked)") }, minLines = 3)
                    TextButton(onClick = { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lon}"))) }) { Text("Directions") }
                }
            },
            confirmButton = { TextButton(onClick = { pins = pins.toMutableList().also { it[i] = p.copy(note = note) }; savePins(ctx, id, pins); openPin = null }) { Text("Save note") } },
            dismissButton = { TextButton(onClick = { pins = pins.toMutableList().also { it.removeAt(i) }; savePins(ctx, id, pins); openPin = null }) { Text("Delete spot", color = MaterialTheme.colorScheme.error) } })
    }
}

@Composable
private fun LegendDot(c: Color, label: String, round: Boolean) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(if (round) 10.dp else 12.dp, if (round) 10.dp else 5.dp).background(c, if (round) CircleShape else RoundedCornerShape(2.dp)))
        Spacer(Modifier.width(5.dp))
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Emergency numbers, rising-water times, wading notes, camping and stocking (local/<id>.json). */
@Composable
private fun KnowBeforeYouGo(l: JsonObject?) {
    var open by remember { mutableStateOf(false) }
    Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(16.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)) {
        Column(Modifier.padding(16.dp)) {
            Row(Modifier.fillMaxWidth().clickable { open = !open }, verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Sos, null, tint = MaterialTheme.colorScheme.error)
                Column(Modifier.weight(1f).padding(start = 10.dp)) {
                    Text("Know before you go", style = MaterialTheme.typography.titleMedium)
                    Text("Emergency, rising water, stocking", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Icon(if (open) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore, null)
            }
            if (!open) return@Column
            if (l == null) { Text("Unavailable right now. In an emergency call 911.", Modifier.padding(top = 10.dp)); return@Column }
            val e = l.o("emergency"); val s = l.o("safety"); val g = l.o("generation_line")
            Sub("Emergency")
            Text("Call ${e.s("call_first") ?: "911"}", style = MaterialTheme.typography.headlineSmall, color = MaterialTheme.colorScheme.error)
            e.s("tip")?.let { Text(it, style = MaterialTheme.typography.bodyMedium) }
            if (e.strings("counties").isNotEmpty()) Note(e.strings("counties").joinToString(" · "))
            e.o("agfc")?.let { a -> Text(a.s("name") ?: "", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 8.dp)); PhoneButton(a.s("phone")); PhoneButton(a.s("alt_phone")); a.s("text")?.let { Note(it) } }
            e.a("hospitals").objs().forEach { hsp -> Text(hsp.s("name") ?: "", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 6.dp)); Note(listOfNotNull(hsp.s("address"), hsp.s("town")).joinToString(", ")) }
            g?.let { Sub(it.s("name") ?: "Generation line"); PhoneButton(it.s("phone")); PhoneButton(it.s("alt_phone")); it.s("note")?.let { n -> Note(n) } }
            val rise = s.a("rise_times").objs()
            if (rise.isNotEmpty()) {
                Sub("When rising water arrives")
                rise.forEach { r -> ListRow(r.s("place") ?: "", r.d("miles")?.let { "mile ${fmt(it, 1)}" } ?: "", r.s("hours_text") ?: "${fmt(r.d("hours"), 1)} h") }
                s.s("rise_note")?.let { Note(it) }; s.s("rise_source")?.let { Note(it) }
            }
            s.s("flow_note")?.let { Sub("Wading and flows"); Text(it, style = MaterialTheme.typography.bodyMedium); s.s("flow_source")?.let { src -> Note(src) } }
            if (s.strings("tips").isNotEmpty()) { Sub("Before you wade"); s.strings("tips").forEach { t -> Row(Modifier.padding(vertical = 2.dp)) { Text("•  "); Text(t, style = MaterialTheme.typography.bodyMedium) } } }
            l.s("cell_coverage")?.let { Sub("Cell coverage"); Text(it, style = MaterialTheme.typography.bodyMedium) }
            val camp = l.o("services").a("camping").objs()
            if (camp.isNotEmpty()) {
                Sub("Camping")
                camp.forEach { c -> Text(c.s("name") ?: "", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 6.dp)); Note(c.s("where") ?: ""); c.s("note")?.let { Note(it) }; LinkButton("Details", c.s("url")); PhoneButton(c.s("phone")) }
            }
            l.o("stocking")?.let { st ->
                val rows = st.a("rows").objs()
                if (rows.isNotEmpty()) {
                    Sub("Trout stocked in ${st.s("year") ?: ""}")
                    rows.forEach { r -> ListRow(r.s("what") ?: "", "", fmt(r.d("count"))) }
                    ListRow("Total", "", fmt(st.d("total")))
                    st.s("note")?.let { Note(it) }
                    LinkButton(st.o("source").s("name") ?: "Source", st.o("source").s("url"))
                }
            }
            l.s("disclaimer")?.let { Note(it) }
        }
    }
}

@Composable
private fun Sub(t: String) {
    HorizontalDivider(Modifier.padding(top = 12.dp, bottom = 8.dp), color = MaterialTheme.colorScheme.outlineVariant)
    Text(t, style = MaterialTheme.typography.titleSmall)
}
