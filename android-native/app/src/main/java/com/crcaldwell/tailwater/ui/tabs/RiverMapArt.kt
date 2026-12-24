package com.crcaldwell.tailwater.ui.tabs

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.RiverChart
import kotlin.math.max
import kotlin.math.min

// Colors, symbols and the ground of the river map. Same values as the web app's map.js, mapdraw.js and app.css.

val POINT_LABEL = mapOf("ramp" to "Boat ramp", "walkin" to "Walk-in access", "shoal" to "Shoal", "youth" to "Youth fishing area", "dock" to "Trout dock", "lodge" to "Lodging", "landmark" to "Landmark", "dam" to "Dam")
val POINT_COLOR = mapOf("ramp" to Color(0xFF24506B), "walkin" to Color(0xFFA4372A), "shoal" to Color(0xFF2F8F86), "youth" to Color(0xFFB67A00), "dock" to Color(0xFF7A5A2B), "lodge" to Color(0xFF7A5A2B), "landmark" to Color(0xFF6B6455), "creek" to Color(0xFF4F93A8), "dam" to Color(0xFF3A352C))
val AREA_COLOR = mapOf("closed" to Color(0xFF7C1622), "cr" to Color(0xFFD63F4C), "seasonal" to Color(0xFFE8862A), "special" to Color(0xFF8A55C8))
private val AREA_NIGHT = mapOf("closed" to Color(0xFFFF5563), "cr" to Color(0xFFFF6F79), "seasonal" to Color(0xFFFF9F45), "special" to Color(0xFFBB93F2))
val AREA_LABEL = mapOf("closed" to "Closed to fishing and wading", "cr" to "Catch-and-release", "seasonal" to "Seasonal catch-and-release", "special" to "Special regulations")

/** The map's inks: paper by day, the same map on slate when the phone is in dark mode. */
class Ink(
    val land: Color, val water: Color, val shore: Color, val creek: Color, val us: Color, val ar: Color, val lane: Color, val halo: Color, val glow: Color, val bar: Color,
    val text: Color, val textHalo: Color, val minor: Color, val waterText: Color, val lakeText: Color, val lakeHalo: Color, val selected: Color, val lead: Color, val townEdge: Color,
    val shield: Color, val shieldEdge: Color, val usShield: Color, val usEdge: Color, val usText: Color, val ring: Color, val ringEdge: Color, val hint: Color, val hintText: Color, val area: Map<String, Color>,
) { fun area(kind: String) = area[kind] ?: area.getValue("cr") }

val PAPER = Ink(
    land = Color(0xFFEBE3D3), water = Color(0xFF5D9FB3), shore = Color(0xFF3F7F94), creek = Color(0xFF6AA5B6), us = Color(0xFF4A4437), ar = Color(0xFF7B7363), lane = Color(0xFFC0B49B), halo = Color(0xFFF6F0E3), glow = Color(0xFFFFFAF0), bar = Color(0xFFFFFAF0),
    text = Color(0xFF2B2A25), textHalo = Color(0xFFF3ECDD), minor = Color(0xFF4B473D), waterText = Color(0xFF1F5F73), lakeText = Color(0xFF174A5A), lakeHalo = Color(0xFFDFEAEA), selected = Color.Black, lead = Color(0xFF6B6455), townEdge = Color(0xFF2B2A25),
    shield = Color(0xFFFFFAF0), shieldEdge = Color(0xFF6B6455), usShield = Color(0xFF4A4437), usEdge = Color(0xFFFFFAF0), usText = Color(0xFFFFFAF0), ring = Color(0xBFFFFAF0), ringEdge = Color(0xFF2B2A25), hint = Color(0xE6F6F0E3), hintText = Color(0xFF4B473D), area = AREA_COLOR,
)
val SLATE = Ink(
    land = Color(0xFF19212A), water = Color(0xFF3F86A3), shore = Color(0xFF74B6CE), creek = Color(0xFF47859C), us = Color(0xFFA89F8B), ar = Color(0xFF6F7478), lane = Color(0xFF3B444E), halo = Color(0xFF10161C), glow = Color(0xFFF2EAD8), bar = Color(0xFF19212A),
    text = Color(0xFFF1ECE0), textHalo = Color(0xFF141A21), minor = Color(0xFFC3C1B8), waterText = Color(0xFF93CFE4), lakeText = Color(0xFFD8EEF5), lakeHalo = Color(0xFF23566B), selected = Color.White, lead = Color(0xFF9A9688), townEdge = Color(0xFF141A21),
    shield = Color(0xFF2A323B), shieldEdge = Color(0xFFA89F8B), usShield = Color(0xFFE9E1CF), usEdge = Color(0xFF141A21), usText = Color(0xFF2B2A25), ring = Color(0x4DF2EAD8), ringEdge = Color(0xFFFFFAF0), hint = Color(0xE610161C), hintText = Color(0xFFB9C0C4), area = AREA_NIGHT,
)

// ---------- symbols ----------
private val CREAM = Color(0xFFFFFAF0)
private fun svg(d: String) = PathParser().parsePathString(d).toPath()
private val DAM = svg("M-6-6v12M-2-6v12M2-6v12M6-6v12")
private val SHOAL = svg("M0-7L7 0L0 7L-7 0Z")
private val CREEK = svg("M-10 6C-6-2-3 7 1-1S7-5 10-8")
private val TRIANGLE = svg("M0-11.5L11.5 9.5H-11.5Z")
private val PIN = svg("M0 0l-8-15a9 9 0 1 1 16 0z")
private val SOLID = mapOf("ramp" to svg("M-6 2.2H6L4 5.6H-4ZM-.6 0V-6L4 0Z"), "youth" to svg("M0-6.6L1.9-2.3L6.5-1.9L3 1.1L4.1 5.7L0 3.2L-4.1 5.7L-3 1.1L-6.5-1.9L-1.9-2.3Z"))
private val LINES = mapOf("walkin" to svg("M0-1V3L-2.4 7M0 3L2.4 7M-2.8 1.6L0-.4L2.8 1.6"), "dock" to svg("M-6-2.5H6M-4-2.5V5M0-2.5V5M4-2.5V5"), "lodge" to svg("M-6 5V-4M-6 2H6V5M6 2V0Q6-1.5 4-1.5H-2V2"))

/** One map symbol with its middle at [at], about 22 units across; [unit] = pixels per unit. */
fun DrawScope.mapSymbol(type: String, at: Offset, unit: Float) = withTransform({ translate(at.x, at.y); scale(unit, unit, Offset.Zero) }) {
    val c = POINT_COLOR[type] ?: POINT_COLOR.getValue("landmark")
    val edge = Stroke(1.6f, join = StrokeJoin.Round)
    fun box(x: Float, y: Float, w: Float, h: Float, r: Float) { drawRoundRect(c, Offset(x, y), Size(w, h), CornerRadius(r)); drawRoundRect(CREAM, Offset(x, y), Size(w, h), CornerRadius(r), style = edge) }
    fun shape(p: Path) { drawPath(p, c); drawPath(p, CREAM, style = edge) }
    when (type) {
        "dam" -> { box(-10f, -6f, 20f, 12f, 2f); drawPath(DAM, CREAM, style = Stroke(1f)) }
        "shoal" -> shape(SHOAL)
        "creek" -> drawPath(CREEK, c, style = Stroke(3f, cap = StrokeCap.Round))
        "ramp", "youth" -> { drawCircle(c, 10.5f, Offset.Zero); drawCircle(CREAM, 10.5f, Offset.Zero, style = edge) }
        "walkin" -> shape(TRIANGLE)
        "dock", "lodge" -> box(-10f, -10f, 20f, 20f, 4f)
        else -> { drawCircle(CREAM, 4f, Offset.Zero); drawCircle(c, 4f, Offset.Zero, style = Stroke(2f)) }
    }
    if (type == "walkin") drawCircle(CREAM, 1.7f, Offset(0f, -3.2f))
    SOLID[type]?.let { drawPath(it, CREAM) }
    LINES[type]?.let { drawPath(it, CREAM, style = Stroke(1.7f, cap = StrokeCap.Round, join = StrokeJoin.Round)) }
}
/** A saved spot; `offered` = one that isn't saved yet. */
fun DrawScope.mapPin(at: Offset, unit: Float, color: Color, offered: Boolean = false) = withTransform({ translate(at.x, at.y); scale(unit, unit, Offset.Zero) }) { drawPath(PIN, if (offered) Color.White else color); drawPath(PIN, if (offered) color else Color.White, style = Stroke(if (offered) 2.5f else 1.5f)) }

/** The symbol in front of a place in lists, cards and the key: the same one the map uses. */
@Composable
fun MapBadge(type: String, size: Dp = 22.dp) = Canvas(Modifier.size(size)) { mapSymbol(type, center, this.size.width / 24f) }

/** The color bar of a regulation area. Closed water is barred, as on the map. */
@Composable
fun AreaBar(kind: String, w: Dp = 16.dp, h: Dp = 5.dp) = Canvas(Modifier.size(w, h)) {
    drawRoundRect(AREA_COLOR[kind] ?: AREA_COLOR.getValue("cr"), cornerRadius = CornerRadius(3.dp.toPx()))
    if (kind != "closed") return@Canvas
    val gap = 6.dp.toPx(); val t = 2.dp.toPx(); var p = 4.dp.toPx()
    while (p < max(size.width, size.height)) { if (size.width > size.height) drawRect(CREAM, Offset(p, 0f), Size(t, size.height)) else drawRect(CREAM, Offset(0f, p), Size(size.width, t)); p += gap }
}

// ---------- the ground ----------
/** The scene as paths in metres, made once: moving and zooming only draws them through another transform. */
class Ground(val scene: RiverChart.Scene) {
    private fun all(lines: List<List<RiverChart.P>>, close: Boolean = false) = Path().apply {
        fillType = PathFillType.EvenOdd
        for (l in lines) { l.forEachIndexed { i, p -> if (i == 0) moveTo(p.x.toFloat(), p.y.toFloat()) else lineTo(p.x.toFloat(), p.y.toFloat()) }; if (close && l.isNotEmpty()) close() }
    }
    val lakes = all(scene.lakes.flatMap { it.rings }, true)
    val wide = all(scene.wide, true)
    val banks = all(scene.banks.flatten(), true)
    val river = all(listOf(scene.river))
    val creeks = scene.creeks.map { it to all(listOf(it.pts)) }
    val lanes = all(scene.lanes)
    val us = all(scene.roads.filter { it.kind == "us" }.flatMap { it.lines })
    val ar = all(scene.roads.filter { it.kind != "us" }.flatMap { it.lines })
    val areas = scene.areas.sortedBy { it.kind == "closed" }.map { it to all(listOf(it.pts)) }   // closed water last, so nothing can cover it
}

/** Land, lakes, creeks, the river at its true width, regulation bands and roads. */
fun DrawScope.drawGround(g: Ground, view: RiverChart.View, selected: RiverChart.Selected, ink: Ink, day: String) {
    drawRect(ink.land)
    val k = (view.s * density).toFloat(); val px = (1 / view.s).toFloat(); val ppm = view.s * RiverChart.MILE
    withTransform({ translate((size.width / 2 - view.x * k).toFloat(), (size.height / 2 - view.y * k).toFloat()); scale(k, k, Offset.Zero) }) {
        fun stroke(p: Path, c: Color, w: Double, cap: StrokeCap = StrokeCap.Round, dash: FloatArray? = null) =
            drawPath(p, c, style = Stroke((w * px).toFloat(), cap = cap, join = StrokeJoin.Round, pathEffect = dash?.let { d -> PathEffect.dashPathEffect(FloatArray(d.size) { d[it] * px }) }))
        if (ppm >= 45) stroke(g.lanes, ink.lane, if (ppm > 150) 2.4 else 1.4)
        val wide = g.scene.width * view.s; val line = max(4.0, min(wide * 0.5, 14.0))
        stroke(g.river, ink.shore, line + 1.6)   // under the lakes, so no bank line runs through them
        drawPath(g.lakes, ink.water); stroke(g.lakes, ink.shore, 0.8)
        for ((c, p) in g.creeks) {
            val sel = c.name == selected.creek
            if (sel) stroke(p, ink.glow, 7.0)
            stroke(p, if (sel) ink.shore else ink.creek, if (sel) 3.5 else if ((c.miles ?: 99.0) >= 25) 2.4 else if ((c.miles ?: 9.0) >= 8) 1.7 else 1.2)
        }
        drawPath(g.wide, ink.water)
        // Regulation areas: a colored band along both banks, with the river drawn over it.
        // Out of season it is dashed; water closed to fishing is barred across, so it never reads as just another color.
        val shown = RiverChart.areasOn(g.scene, day)
        for ((a, p) in g.areas) {
            if (a !in shown) continue
            val w = max(line, wide); val closed = a.kind == "closed"; val now = RiverChart.inSeason(a.season, day)
            if (a.name == selected.area) stroke(p, ink.glow, w + if (closed) 22 else 18)
            stroke(p, ink.area(a.kind), w + if (closed) 13 else 9, StrokeCap.Butt, if (now) null else floatArrayOf(9f, 7f))
            if (closed && now) stroke(p, ink.bar, w + 13, StrokeCap.Butt, floatArrayOf(3f, 9f))
        }
        if (g.scene.banks.isNotEmpty()) { stroke(g.banks, ink.shore, 1.4); drawPath(g.banks, ink.water) }
        if (wide < 9 || g.scene.banks.isEmpty()) stroke(g.river, ink.water, line)
        // Close in, water wider than the river's usual width would cover the band and look open: there the closure lies on the water too.
        for ((a, p) in g.areas) if (a.kind == "closed" && a in shown && RiverChart.inSeason(a.season, day) && (a.season == null || wide >= 14)) {
            stroke(p, ink.area("closed"), 9.0, StrokeCap.Butt); stroke(p, ink.bar, 9.0, StrokeCap.Butt, floatArrayOf(3f, 6f))
        }
        for ((p, c, w) in listOf(Triple(g.ar, ink.ar, 1.8), Triple(g.us, ink.us, 2.8))) { stroke(p, ink.halo, w + 2); stroke(p, c, w) }
    }
}
