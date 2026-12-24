package com.crcaldwell.tailwater.ui.tabs

import kotlin.math.hypot
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.layout.onSizeChanged
import kotlin.math.log2
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.Waves
import androidx.compose.material.icons.outlined.AcUnit
import androidx.compose.material.icons.outlined.Air
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Cloud
import androidx.compose.material.icons.outlined.DarkMode
import androidx.compose.material.icons.outlined.Dehaze
import androidx.compose.material.icons.outlined.FilterDrama
import androidx.compose.material.icons.outlined.Umbrella
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Thunderstorm
import androidx.compose.material.icons.outlined.Umbrella
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.lifecycle.Lifecycle
import com.crcaldwell.tailwater.ui.LocalTick
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.crcaldwell.tailwater.ui.RefreshLoop
import androidx.compose.foundation.border
import com.crcaldwell.tailwater.data.clock
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.Alerts
import com.crcaldwell.tailwater.data.AlertProps
import com.crcaldwell.tailwater.data.CENTRAL
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.Period
import com.crcaldwell.tailwater.data.RiverMap
import com.crcaldwell.tailwater.data.Weather
import com.crcaldwell.tailwater.data.ahead
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.gaugeSeen
import com.crcaldwell.tailwater.data.hourLabel
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.NextLine
import com.crcaldwell.tailwater.ui.components.NoteText
import com.crcaldwell.tailwater.ui.components.SectionCard
import com.crcaldwell.tailwater.ui.components.panel
import com.crcaldwell.tailwater.ui.theme.Tw
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.PI
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun WeatherTab(f: DamFeed) = WeatherTab(f.dam.id, f.dam.lat, f.dam.lon)

/** Laid out like the Apple apps' WeatherView: Right now, Radar, Next 7 days, Next 24 hours. */
@Composable
fun WeatherTab(id: String, lat: Double?, lon: Double?) {
    val repo = LocalRepo.current
    val w by produceState<com.crcaldwell.tailwater.data.FeedRepository.Read<Weather>?>(null, id) {
        while (true) { value = repo?.weather(id) ?: value; kotlinx.coroutines.delay(10 * 60_000L) } // an open screen gets the newer reports too
    }
    val m by produceState<RiverMap?>(null, id) { value = repo?.map(id) }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        AlertsBanner(lat, lon)
        val wx = w
        if (wx == null) {
            SectionCard("Weather", icon = Icons.Outlined.Cloud) {
                Text(if (repo == null) "Couldn't reach the National Weather Service. Check your connection." else "Loading…", color = Tw.mut)
            }
            return@Column
        }
        if (wx.offline) com.crcaldwell.tailwater.ui.OfflineBanner()
        WeatherBody(wx.value, id, m)
    }
}

/** Live NWS alerts for a point, shown at the top of Now and Weather (the Apple apps' AlertsBanner). "No active warnings
 *  reported" needs a good answer from the National Weather Service; without one the page says so. */
@Composable
fun AlertsBanner(lat: Double?, lon: Double?) {
    val repo = LocalRepo.current
    val ctx = LocalContext.current
    var alerts by remember(lat, lon) { mutableStateOf<Alerts?>(null) } // never another river's warnings
    RefreshLoop(lat to lon) { alerts = repo?.alerts(lat, lon) ?: Alerts(false, Clock.now()) }
    val a = alerts
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        when {
            a == null -> Text("Checking for weather alerts…", fontSize = 13.sp, color = Tw.mut)
            a.current && a.list.isEmpty() -> Text("No active warnings reported. National Weather Service, ${clock(a.at)}", fontSize = 13.sp, color = Tw.mut)
            !a.current -> Column(Modifier.fillMaxWidth().panel(12.dp, Tw.soon.copy(alpha = 0.35f)).clickable { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.weather.gov/lzk/"))) }.padding(horizontal = 14.dp, vertical = 12.dp)) {
                Text("Weather alerts unavailable. ${if (a.list.isNotEmpty()) "The saved warnings below may be out of date." else "There may be warnings this page can't show."} Check weather.gov.", fontSize = 14.sp, color = Tw.warnInk)
            }
        }
        a?.list?.forEach { AlertCard(it, if (a.current) null else "Saved ${clock(a.at)} · not currently verified") }
    }
}

/** Red banner; tap to expand (web: .alertban). A saved warning ([old] says when) is duller and has a pink edge. */
@Composable
fun AlertCard(a: AlertProps, old: String? = null) {
    var open by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).then(if (old == null) Modifier.background(Brush.linearGradient(listOf(Color(0xFFA3262E), Color(0xFF6E1A24))))
            else Modifier.background(Color(0xFF3A2A2E)).border(1.dp, Color(0xFFD98A90), RoundedCornerShape(14.dp)))
        .clickable { open = !open }.padding(14.dp)) {
        Icon(Icons.Outlined.Warning, null, tint = Color.White, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Column {
            Text(a.event, fontWeight = FontWeight.Bold, color = Color.White, fontSize = 16.sp)
            old?.let { Text(it, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, color = Tw.warnInk) }
            a.headline?.let { Text(it, fontSize = 14.sp, color = Color.White.copy(alpha = 0.9f)) }
            if (open) {
                a.description?.let { Text(it, fontSize = 14.sp, color = Color.White, modifier = Modifier.padding(top = 8.dp)) }
                a.instruction?.let { Text(it, fontSize = 14.sp, color = Color.White, modifier = Modifier.padding(top = 8.dp)) }
            }
        }
    }
}

private val COMPASS = listOf("N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW")
private fun rainP(p: Period): String? = p.probabilityOfPrecipitation?.value?.takeIf { it >= 10 }?.let { "${it.roundToInt()}%" }

/** A weather glyph for an NWS short forecast (stand-ins for the iPhone's SF Symbols). */
fun wxIcon(t0: String, day: Boolean): ImageVector {
    val t = t0.lowercase()
    return when {
        "thunder" in t -> Icons.Outlined.Thunderstorm
        "snow" in t || "flurr" in t || "sleet" in t || "freezing" in t -> Icons.Outlined.AcUnit
        "rain" in t || "shower" in t || "drizzle" in t -> Icons.Outlined.Umbrella
        "fog" in t || "haze" in t || "mist" in t -> Icons.Outlined.Dehaze
        "partly" in t || "mostly sunny" in t || "mostly clear" in t -> if (day) Icons.Outlined.FilterDrama else Icons.Outlined.Cloud
        "cloud" in t || "overcast" in t -> Icons.Outlined.Cloud
        "wind" in t -> Icons.Outlined.Air
        else -> if (day) Icons.Outlined.WbSunny else Icons.Outlined.DarkMode
    }
}
private fun wxTint(i: ImageVector) = when (i) { Icons.Outlined.WbSunny -> Tw.soon; Icons.Outlined.FilterDrama -> Tw.soon; Icons.Outlined.Umbrella, Icons.Outlined.Thunderstorm -> Tw.min; else -> Tw.ink }

/** Stands on every forecast whose file is more than 3 hours old. */
@Composable
fun ForecastNote(made: String?) {
    com.crcaldwell.tailwater.ui.LocalTick.current
    val text = com.crcaldwell.tailwater.data.forecastAge(made).text
    if (text.isNotEmpty()) Text(text, fontSize = 13.sp, color = Tw.warnInk, modifier = Modifier.padding(bottom = 8.dp))
}

@Composable
fun WeatherBody(w: Weather, id: String, m: RiverMap?) {
    // A saved report can be hours or days old, so everything here is judged by the clock: an observation more than 3 hours old says
    // so, one from yesterday isn't shown, and hours and days that are over are left out.
    com.crcaldwell.tailwater.ui.LocalTick.current
    val seenAt = com.crcaldwell.tailwater.data.FeedCheck.time(w.observation?.timestamp)?.takeIf { it.plusSeconds(86_400) > Clock.now() }
    val o = w.observation.takeIf { seenAt != null }
    val seen = seenAt?.let { gaugeSeen(it.epochSecond) }
    val age = com.crcaldwell.tailwater.data.forecastAge(w.generatedAt)
    val hourly = if (age.gone) emptyList() else w.hourly.ahead(1)
    val old: @Composable () -> Unit = { ForecastNote(w.generatedAt) }
    val ctx = LocalContext.current
    val t = c2f(o?.temperature?.value)
    val ws = o?.windSpeed?.value?.div(1.609)
    val gust = o?.windGust?.value?.let { ", gusts ${(it / 1.609).roundToInt()}" } ?: ""
    val dir = o?.windDirection?.value?.let { COMPASS[((it / 22.5).roundToInt()) % 16] + " " } ?: ""
    val wind = when { ws == null -> "Wind –"; ws < 1 -> "Calm"; else -> "$dir${ws.roundToInt()} mph$gust" }
    val st = w.station
    SectionCard(if (seen?.late == false) "Right now" else "Last observation", st?.id?.let { "${st.name} (${st.id}), ${(st.miles ?: 0.0).roundToInt()} mi away" } ?: st?.name, icon = Icons.Filled.Thermostat) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            Column {
                Text(t?.let { "${it.roundToInt()}°" } ?: "–", fontSize = 54.sp, fontWeight = FontWeight.SemiBold, lineHeight = 56.sp)
                Text(o?.textDescription ?: "", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                WxStat(Icons.Filled.Waves, wind)
                WxStat(Icons.Filled.WaterDrop, o?.relativeHumidity?.value?.let { "${it.roundToInt()}% humidity" } ?: "–")
                WxStat(Icons.Filled.Speed, o?.barometricPressure?.value?.let { String.format(Locale.US, "%.2f inHg", it / 3386.39) } ?: "–")
            }
        }
        Text(seen?.text ?: "No recent observation", fontSize = 13.sp, color = if (seen?.late == false) Tw.mut else Tw.warnInk, modifier = Modifier.padding(top = 8.dp))
        hourly.firstOrNull()?.let { n -> Box(Modifier.padding(top = 12.dp)) { NextLineHours(n.shortForecast + (rainP(n)?.let { ", $it chance of rain" } ?: "")) }; old() }
    }
    SectionCard("Radar", "Latest, or play the last 2 hours", icon = Icons.Outlined.Cloud) {
        RadarView(m)
        Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            w.radarStation?.let { r ->
                Text("NWS radar ($r)", color = Tw.lakeEdge, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.clickable {
                    ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://radar.weather.gov/station/${r.lowercase()}/standard")))
                })
            }
            Spacer(Modifier.weight(1f))
            Text("Orange line: ${if (id == "spring_river" || id == "ouachita") "the river" else "the tailwater"}", fontSize = 14.sp, color = Tw.mut)
        }
        Row(Modifier.padding(top = 8.dp)) {
            Text("Radar: ", fontSize = 13.sp, color = Tw.mut)
            Text("NOAA MRMS", fontSize = 13.sp, color = Tw.lakeEdge, modifier = Modifier.clickable { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.nssl.noaa.gov/projects/mrms/"))) })
            Text(" · Map: Natural Earth, U.S. Census", fontSize = 13.sp, color = Tw.mut)
        }
    }
    // Daytime period paired with the night after it, up to 7 days.
    val pairs = mutableListOf<Pair<Period, Period?>>()
    var i = 0
    val d = if (age.gone) emptyList() else w.daily.ahead(12)
    while (i < d.size && pairs.size < 7) {
        if (d[i].isDaytime) { pairs += d[i] to d.getOrNull(i + 1)?.takeIf { !it.isDaytime }; i += 2 } else { pairs += d[i] to null; i += 1 }
    }
    SectionCard("Next 7 days", icon = Icons.Outlined.CalendarMonth) {
        old()
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (pairs.isEmpty()) Text("Forecast unavailable", color = Tw.mut)
            pairs.forEach { (a, n) ->
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color.White.copy(alpha = 0.03f)).padding(10.dp)) {
                    val ic = wxIcon(a.shortForecast, a.isDaytime)
                    Icon(ic, null, tint = wxTint(ic), modifier = Modifier.padding(top = 2.dp).size(26.dp))
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Row { Text(a.name, fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.weight(1f)); Text("${a.temperature ?: "–"}°" + (n?.let { " / ${it.temperature}°" } ?: ""), fontSize = 15.sp) }
                        Text(a.shortForecast, fontSize = 13.sp)
                        Text("Wind ${a.windDirection ?: ""} ${a.windSpeed ?: ""}" + (rainP(a)?.let { " · rain $it" } ?: ""), fontSize = 11.sp, color = Tw.mut)
                    }
                }
            }
        }
    }
    SectionCard("Next 24 hours", "NWS hourly forecast ${when (id) { "spring_river" -> "at Mammoth Spring"; "ouachita" -> "on the river"; else -> "at the dam" }}", icon = Icons.Outlined.Schedule) {
        old()
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (hourly.isEmpty()) Text("Forecast unavailable", color = Tw.mut)
            hourly.take(24).forEach { h ->
                Column(Modifier.width(52.dp).clip(RoundedCornerShape(12.dp)).background(Color.White.copy(alpha = 0.03f)).padding(vertical = 8.dp, horizontal = 4.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    val hr = runCatching { OffsetDateTime.parse(h.startTime).atZoneSameInstant(CENTRAL).hour }.getOrDefault(0)
                    Text(hourLabel(hr), fontSize = 15.sp)
                    val ic = wxIcon(h.shortForecast, h.isDaytime)
                    Icon(ic, null, tint = wxTint(ic), modifier = Modifier.size(20.dp))
                    Text("${h.temperature ?: "–"}°", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                    Text(rainP(h)?.let { "☂ $it" } ?: " ", fontSize = 10.sp, color = Tw.lakeEdge)
                    Text("${h.windDirection ?: ""} ${(h.windSpeed ?: "").replace(" mph", "")}", fontSize = 10.sp, color = Tw.mut, textAlign = TextAlign.Center, lineHeight = 12.sp)
                }
            }
        }
        NoteText("☂ chance of rain · wind direction and mph")
    }
    Column {
        Text("Forecasts, observations and alerts: National Weather Service (weather.gov)", color = Tw.lakeEdge, fontSize = 13.sp,
            modifier = Modifier.clickable { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.weather.gov"))) })
        Text("Conditions are from the nearest reporting station, which may be some miles from the river. Mountains and valleys can differ.", color = Tw.mut, fontSize = 13.sp)
    }
}

@Composable
private fun NextLineHours(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Outlined.Schedule, null, tint = Tw.ink, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(6.dp))
        Text("Next hours: $text", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun WxStat(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = Tw.lakeEdge, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(8.dp))
        Text(text, fontSize = 16.sp)
    }
}

// ---------- Radar: NOAA MRMS mosaic (WMS) over our own basemap (state lines, highways, towns), with our lake and river on top.
// Same source, frames, view and look as the web app (radar.js) and the iPhone app (RadarMap.swift). ----------

private const val Z = 7 // reference zoom for the view maths
private const val WMS = "https://opengeo.ncep.noaa.gov/geoserver/conus/conus_bref_qcd/ows"
private const val LAYER = "conus_bref_qcd"
private const val FRAMES = 13
private const val STEP_MIN = 10
private fun merc(lon: Double, lat: Double): Pair<Double, Double> {
    val n = 256.0 * (1 shl Z)
    val s = sin(lat * PI / 180)
    return ((lon + 180) / 360) * n to (0.5 - ln((1 + s) / (1 - s)) / (4 * PI)) * n
}
/** Reference pixels at zoom Z to Web Mercator metres. */
private fun toMetres(x: Double, y: Double): Pair<Double, Double> {
    val n = 256.0 * (1 shl Z); val r = 6378137.0
    return (x / n * 2 - 1) * PI * r to (1 - y / n * 2) * PI * r
}
private data class Frame(val time: String, val epoch: Long)
/** The radar pictures that loaded, by address, for the times and the view on screen. A failed one is never kept here. */
private val tileCache = mutableStateMapOf<String, ImageBitmap>()
/** NOAA answers a time it no longer has with an empty picture, which looks like a clear sky. So only times from a list this new are asked for. */
private const val LIST_MAX_MS = 15 * 60_000L
internal const val RADAR_NONE = "This radar picture did not load. That does not mean no rain."
internal var radarFetch: (String) -> ByteArray? = ::httpBytes

/** "Latest · 4:00 PM", or how old the newest picture is once it no longer shows the present. */
internal fun radarLabel(epoch: Long, newest: Boolean, now: Instant): String {
    val t = Instant.ofEpochSecond(epoch).atZone(CENTRAL).format(DateTimeFormatter.ofPattern("h:mm a", Locale.US))
    val min = (now.epochSecond - epoch) / 60
    return if (!newest) t else if (min <= 30) "Latest · $t" else "$t · ${if (min < 120) "$min min" else "${min / 60} h"} old"
}

private fun httpBytes(url: String): ByteArray? = runCatching {
    (URL(url).openConnection() as HttpURLConnection).run {
        connectTimeout = 8000; readTimeout = 10000
        setRequestProperty("User-Agent", "ArkansasTailwaters-Android (arkansastailwaters.com)")
        inputStream.use { it.readBytes() }
    }
}.getOrNull()

/** Frame times from GetCapabilities: 13 frames 10 minutes apart, oldest first, newest last. */
private fun frameTimes(): List<Frame> {
    val xml = String(radarFetch("$WMS?service=WMS&version=1.1.1&request=GetCapabilities") ?: return emptyList())
    val list = Regex("""<(?:Dimension|Extent)\b[^>]*name="time"[^>]*>\s*(\d[^<]+)<""").find(xml)?.groupValues?.get(1) ?: return emptyList()
    val all = list.split(',').map { it.trim() }.filter { it.isNotEmpty() }.sorted()
    val ms = all.map { runCatching { Instant.parse(it).toEpochMilli() }.getOrDefault(0L) }
    if (all.isEmpty()) return emptyList()
    val out = mutableListOf<Int>()
    for (k in FRAMES - 1 downTo 0) {
        val want = ms.last() - k * STEP_MIN * 60_000L
        val best = ms.indices.minBy { kotlin.math.abs(ms[it] - want) }
        if (best !in out) out += best
    }
    return out.map { Frame(all[it], ms[it] / 1000) }
}

/** Our own basemap (assets/basemap.json, same file as the web app's docs/app/basemap.json, built by tools/build_basemap.py). */
private class Basemap(val states: List<List<DoubleArray>>, val major: List<List<DoubleArray>>, val minor: List<List<DoubleArray>>, val lakes: List<List<DoubleArray>>, val towns: List<Town>)
private data class Town(val name: String, val lon: Double, val lat: Double, val rank: Int)
@Volatile private var basemapCache: Basemap? = null
private fun loadBasemap(ctx: android.content.Context): Basemap? = basemapCache ?: runCatching {
    val j = Json.parseToJsonElement(ctx.assets.open("basemap.json").use { String(it.readBytes()) }).jsonObject
    fun lines(e: kotlinx.serialization.json.JsonElement?) = (e as? kotlinx.serialization.json.JsonArray).orEmpty().map { l -> l.jsonArray.map { c -> doubleArrayOf(c.jsonArray[0].jsonPrimitive.content.toDouble(), c.jsonArray[1].jsonPrimitive.content.toDouble()) } }
    val roads = j["roads"]?.jsonObject
    Basemap(lines(j["states"]), lines(roads?.get("major")), lines(roads?.get("minor")), lines(j["lakes"]),
        j["towns"]!!.jsonArray.map { t -> val o = t.jsonObject; Town(o["name"]!!.jsonPrimitive.content, o["lon"]!!.jsonPrimitive.content.toDouble(), o["lat"]!!.jsonPrimitive.content.toDouble(), o["rank"]?.jsonPrimitive?.content?.toIntOrNull() ?: 3) })
}.getOrNull()?.also { basemapCache = it }

@Composable
fun RadarView(m: RiverMap?) {
    if (m == null || m.bbox.size < 4) return
    var frames by remember { mutableStateOf<List<Frame>?>(null) }
    var listedAt by remember { mutableLongStateOf(0L) }
    val owner = LocalLifecycleOwner.current
    // New times every 5 minutes while the page is open, and at once when the app comes back. The last list stays if that fails.
    LaunchedEffect(owner) {
        owner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val new = withContext(Dispatchers.IO) { runCatching { frameTimes() }.getOrDefault(emptyList()) }
                if (new.isNotEmpty()) { frames = new; listedAt = System.currentTimeMillis() } else if (frames == null) frames = emptyList()
                delay(if (new.isEmpty()) 30_000L else 5 * 60_000L)
            }
        }
    }
    LocalTick.current // the newest picture keeps ageing
    val fr = frames
    if (fr == null) { Text("Loading radar…", color = Tw.mut); return }
    if (fr.isEmpty()) { Text("Radar is unavailable right now. Use the NWS radar link below.", color = Tw.mut, fontSize = 16.sp); return }
    var chosen by remember { mutableStateOf<String?>(null) } // null = the newest, also after new times arrive
    val idx = fr.indexOfFirst { it.time == chosen }.let { if (it < 0) fr.size - 1 else it }
    fun show(i: Int) { chosen = if (i == fr.size - 1) null else fr[i].time }
    var playing by remember { mutableStateOf(false) }
    var span by remember { mutableFloatStateOf(3.2f) }
    var boxPx by remember { mutableIntStateOf(0) }
    val density = androidx.compose.ui.platform.LocalDensity.current.density
    val failed = remember { mutableStateMapOf<String, Boolean>() }
    val W = 600.0; val H = 420.0
    val (w0, s0, e0, n0) = m.bbox
    val centre = m.dam ?: listOf((w0 + e0) / 2, (s0 + n0) / 2)
    val (cx, cy) = merc(centre[0], centre[1])
    val scale = W / (span * (256.0 * (1 shl Z) / 360))
    val left = cx - W / scale / 2; val top = cy - H / scale / 2
    // The radar is one WMS image for the whole view, at the screen's pixels (capped at 1600 wide like the web).
    val (mx0, my1) = toMetres(left, top); val (mx1, my0) = toMetres(left + W / scale, top + H / scale)
    val pw = (if (boxPx > 0) boxPx else 1200).coerceAtMost(1600); val ph = (pw * H / W).roundToInt()
    fun radarUrl(t: String) = "$WMS?service=WMS&version=1.1.1&request=GetMap&layers=$LAYER&styles=&srs=EPSG:3857" +
        "&bbox=${mx0.roundToInt()},${my0.roundToInt()},${mx1.roundToInt()},${my1.roundToInt()}&width=$pw&height=$ph&format=image/png&transparent=true&time=${Uri.encode(t)}"
    val rain = radarUrl(fr[idx].time)
    val step by rememberUpdatedState {
        val next = (idx + 1) % fr.size; val u = radarUrl(fr[next].time)
        if (u in tileCache || u in failed) show(next) // otherwise wait for a slow picture instead of showing a gap
    }
    val atEnd by rememberUpdatedState(idx == fr.size - 1)
    LaunchedEffect(playing) { while (playing) { delay(if (atEnd) 1600L else 750L); step() } }
    val ctx = LocalContext.current
    val bm by produceState(basemapCache) { if (value == null) value = withContext(Dispatchers.IO) { loadBasemap(ctx) } }
    val tm = rememberTextMeasurer()
    val shown by rememberUpdatedState(rain)
    LaunchedEffect(boxPx, fr, span, owner) {
        if (boxPx == 0) return@LaunchedEffect
        val all = fr.map { radarUrl(it.time) }
        tileCache.keys.retainAll(all.toSet()); failed.clear()
        owner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val left = all.asReversed().filter { it !in tileCache }.toMutableList() // the newest first
                while (left.isNotEmpty()) {
                    val u = if (left.remove(shown)) shown else left.removeAt(0) // the one on screen before the others
                    val current = System.currentTimeMillis() - listedAt < LIST_MAX_MS
                    val im = if (current) withContext(Dispatchers.IO) { runCatching { radarFetch(u)?.let { BitmapFactory.decodeByteArray(it, 0, it.size)?.asImageBitmap() } }.getOrNull() } else null
                    if (im == null) failed[u] = true else { tileCache[u] = im; failed.remove(u) }
                }
                if (all.all { it in tileCache }) break
                delay(15_000L) // then ask again for those that failed
            }
        }
    }
    Box(Modifier.fillMaxWidth().aspectRatio((W / H).toFloat()).clip(RoundedCornerShape(12.dp)).background(Color(0xFF1C2029)).onSizeChanged { boxPx = it.width }) {
        Canvas(Modifier.matchParentSizeCompat()) {
            val k = size.width / W.toFloat()
            fun p(c: List<Double>): Offset { val (x, y) = merc(c[0], c[1]); return Offset(((x - left) * scale).toFloat() * k, ((y - top) * scale).toFloat() * k) }
            fun pd(lon: Double, lat: Double): Offset { val (x, y) = merc(lon, lat); return Offset(((x - left) * scale).toFloat() * k, ((y - top) * scale).toFloat() * k) }
            val pad = 40f * k
            fun inView(o: Offset) = o.x > -pad && o.x < size.width + pad && o.y > -pad && o.y < size.height + pad
            fun lineLayer(ls: List<List<DoubleArray>>, color: Color, width: Float, close: Boolean = false, fill: Boolean = false, dash: androidx.compose.ui.graphics.PathEffect? = null, alpha: Float = 1f) {
                ls.forEach { l ->
                    val pts = l.map { pd(it[0], it[1]) }
                    if (pts.none(::inView)) return@forEach
                    val path = Path().apply { pts.forEachIndexed { i, q -> if (i == 0) moveTo(q.x, q.y) else lineTo(q.x, q.y) }; if (close) close() }
                    if (fill) drawPath(path, color) else drawPath(path, color, alpha = alpha, style = Stroke(width * k, join = StrokeJoin.Round, pathEffect = dash))
                }
            }
            // Under the radar: lakes, minor roads, highways, state lines (web .b-* styles).
            bm?.let { b ->
                lineLayer(b.lakes, Color(0xFF1D3A52), 0f, close = true, fill = true)
                lineLayer(b.minor, Color(0xFF3D4451), 0.8f)
                lineLayer(b.major, Color(0xFF5C6575), 1.4f)
                lineLayer(b.states, Color(0xFF8B93A3), 1.1f, dash = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(5f * k, 3f * k)), alpha = 0.75f)
            }
            tileCache[rain]?.let { drawImage(it, dstOffset = IntOffset.Zero, dstSize = IntSize(size.width.roundToInt(), size.height.roundToInt()), alpha = 0.85f) }
            m.lakeOutline.filter { it.isNotEmpty() }.forEach { poly ->
                val path = Path().apply { val a = p(poly[0]); moveTo(a.x, a.y); poly.drop(1).forEach { val q = p(it); lineTo(q.x, q.y) }; close() }
                drawPath(path, Color(0x8C296B9E)); drawPath(path, Tw.lakeEdge, style = Stroke(1.dp.toPx()))
            }
            if (m.riverLine.isNotEmpty()) {
                val path = Path().apply { val a = p(m.riverLine[0]); moveTo(a.x, a.y); m.riverLine.drop(1).forEach { val q = p(it); lineTo(q.x, q.y) } }
                drawPath(path, Tw.gen, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
            m.dam?.let { drawCircle(Tw.gen, 4.dp.toPx(), p(it)) }
            // Above the radar: town dots and names (rank 1 first, then nearest the dam), skipping overlaps and the zoom buttons.
            bm?.let { b ->
                val placed = mutableListOf<androidx.compose.ui.geometry.Rect>()
                val ctl = androidx.compose.ui.geometry.Rect(size.width - 62.dp.toPx(), 0f, size.width, 100.dp.toPx())
                b.towns.sortedWith(compareBy<Town>({ it.rank }, { hypot(it.lon - centre[0], it.lat - centre[1]) })).forEach { t ->
                    val o = pd(t.lon, t.lat)
                    val big = t.rank == 1
                    val fsz = if (big) 12.3f else 11f
                    val style = TextStyle(fontSize = fsz.sp, color = if (big) Color.White else Color(0xFFD9DEE7), fontWeight = if (big) FontWeight.SemiBold else FontWeight.Normal)
                    val lay = tm.measure(t.name, style)
                    val fpx = fsz.sp.toPx()
                    val r = androidx.compose.ui.geometry.Rect(o.x - 3f, o.y - lay.size.height / 2f, o.x + fpx * 0.45f + lay.size.width, o.y + lay.size.height / 2f)
                    if (r.left < 2 || r.right > size.width - 2 || r.top < 2 || r.bottom > size.height - 2 || r.overlaps(ctl) || placed.any { it.overlaps(r) }) return@forEach
                    placed += r
                    drawCircle(Color(0xFFD9DEE7), fpx * 0.22f, o)
                    val tl = Offset(o.x + fpx * 0.45f, o.y - lay.size.height / 2f)
                    drawText(tm, t.name, tl, style.copy(color = Color(0xFF14171D), drawStyle = Stroke(3.dp.toPx(), join = StrokeJoin.Round)))
                    drawText(lay, topLeft = tl)
                }
            }
        }
        Column(Modifier.align(Alignment.TopEnd).padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            MapCtl("+") { span = (span * 0.7f).coerceIn(0.8f, 8f) }
            MapCtl("−") { span = (span * 1.4f).coerceIn(0.8f, 8f) }
        }
        // Without this, a missing picture looks like a clear sky.
        if (rain !in tileCache) Text(if (rain in failed) RADAR_NONE else "Loading radar…", fontSize = 14.sp, color = Color.White,
            modifier = Modifier.align(Alignment.BottomStart).padding(10.dp).clip(RoundedCornerShape(8.dp)).background(Color(0xE61E2029)).padding(horizontal = 10.dp, vertical = 6.dp))
    }
    Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.panel(10.dp, Tw.line).clickable { playing = !playing }.padding(horizontal = 14.dp, vertical = 8.dp)) { Text(if (playing) "Pause" else "Play") }
        Slider(value = idx.toFloat(), onValueChange = { playing = false; show(it.roundToInt()) }, valueRange = 0f..(fr.size - 1).toFloat(), modifier = Modifier.weight(1f).padding(horizontal = 8.dp))
        Text(radarLabel(fr[idx].epoch, idx == fr.size - 1, com.crcaldwell.tailwater.data.Clock.now()), fontSize = 13.sp, color = Tw.mut)
    }
}

@Composable
private fun MapCtl(label: String, onClick: () -> Unit) {
    Box(Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(Color(0xE61E2029)).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Text(label, fontSize = 20.sp)
    }
}

private fun Modifier.matchParentSizeCompat() = this.then(Modifier.fillMaxWidth().aspectRatio(600f / 420f))

