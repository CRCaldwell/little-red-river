package com.crcaldwell.tailwater.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.crcaldwell.tailwater.MainActivity
import com.crcaldwell.tailwater.data.CENTRAL
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.DamRef
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.genStatus
import com.crcaldwell.tailwater.data.clock
import com.crcaldwell.tailwater.data.observed
import com.crcaldwell.tailwater.ui.TITLE
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.concurrent.TimeUnit

/** Home-screen widget: release and next generation for each tailwater. Refreshed every 30 minutes. */
class RiversWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val repo = FeedRepository.get(context)
        val rivers = runCatching {
            val idx = repo.index(preferCache = true).value
            idx.dams.map { d -> val f = runCatching { repo.dam(d.id, preferCache = true) }.getOrNull(); WidgetRiver(d, f?.value, f?.offline == true) }
        }.getOrDefault(emptyList())
        val at = Clock.now().atZone(CENTRAL).format(DateTimeFormatter.ofPattern("EEE h:mm a", Locale.US))
        provideContent { GlanceTheme { Content(rivers, at) } }
    }
}

private val BG = Color(0xFF1C2024)
private val FG = Color(0xFFE0E2E8)
private val MUTED = Color(0xFFC2C7CF)
private val WARN = Color(0xFFFFE2A0)
private val GEN = Color(0xFFFFB4A9)

/** A reading's time with its weekday: a widget the system hasn't redrawn since yesterday must not look like today's. */
private fun dayAndTime(t: java.time.Instant) = t.atZone(CENTRAL).let { "${it.format(DateTimeFormatter.ofPattern("EEE", Locale.US))} ${clock(t).substringAfter(", ")}" }

/** The status as of when the widget was last drawn. */
fun widgetLine(f: DamFeed, st: GenStatus): String {
    val o = f.observed() ?: return st.text
    return when (st) {
        GenStatus.DELAYED -> "Delayed · ${(o.minutes / 60).let { if (it < 48) "${it}h" else "${it / 24}d" }} old"
        GenStatus.RELEASE -> "Water being released" // the app adds this as a warning; the widget has one line
        else -> st.text
    }
}

/** The reading's day and clock time, because a widget can't count minutes. It has its own place under the flow: behind the
 *  status it was cut off on a widget of normal width. */
fun widgetTime(f: DamFeed): String? = f.observed()?.let { "at ${dayAndTime(it.end)}" }

/** One river on the widget. [saved]: its latest update failed, so this is the saved copy. */
internal data class WidgetRiver(val dam: DamRef, val feed: DamFeed?, val saved: Boolean = false)

@Composable
internal fun Content(rivers: List<WidgetRiver>, at: String) {
    Column(GlanceModifier.fillMaxSize().background(BG).cornerRadius(24.dp).padding(14.dp).clickable(actionStartActivity<MainActivity>())) {
        Row(GlanceModifier.fillMaxWidth()) {
            Text("Arkansas Tailwaters", style = TextStyle(color = ColorProvider(MUTED), fontSize = 12.sp), modifier = GlanceModifier.defaultWeight())
            Text("As of $at", style = TextStyle(color = ColorProvider(MUTED), fontSize = 12.sp))
        }
        if (rivers.isEmpty()) Text("River readings unavailable. Open the app to try again.", style = TextStyle(color = ColorProvider(FG), fontSize = 14.sp), modifier = GlanceModifier.padding(top = 8.dp))
        rivers.take(4).forEach { (dam, f, saved) ->
            val st = f?.genStatus() ?: GenStatus.UNKNOWN
            Spacer(GlanceModifier.height(6.dp))
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(GlanceModifier.defaultWeight()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(TITLE[dam.id] ?: dam.river, style = TextStyle(color = ColorProvider(FG), fontSize = 15.sp, fontWeight = FontWeight.Medium), maxLines = 1)
                        if (saved) Text(" · Saved, update failed", style = TextStyle(color = ColorProvider(WARN), fontSize = 12.sp), maxLines = 1)
                    }
                    Text((if (st == GenStatus.ON || st == GenStatus.LOW) "⚡ " else "") + (f?.let { widgetLine(it, st) } ?: "Readings unavailable"),
                        style = TextStyle(color = ColorProvider(if (st == GenStatus.ON || st == GenStatus.LOW || st == GenStatus.RELEASE) GEN else MUTED), fontSize = 12.sp), maxLines = 2)
                }
                Spacer(GlanceModifier.width(8.dp))
                Column(horizontalAlignment = Alignment.End) {
                    Text(if (st == GenStatus.UNKNOWN || st == GenStatus.DELAYED) "–" else "${fmt(f?.current?.releaseCfs)} cfs", style = TextStyle(color = ColorProvider(FG), fontSize = 18.sp), maxLines = 1)
                    f?.let(::widgetTime)?.let { Text(it, style = TextStyle(color = ColorProvider(MUTED), fontSize = 12.sp), maxLines = 1) }
                }
            }
        }
    }
}

class RiversWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = RiversWidget()

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        WidgetRefresh.schedule(context)
    }
}

/** Pulls a fresh copy of the feed in the background and redraws the widget. */
class WidgetRefresh(ctx: Context, params: WorkerParameters) : CoroutineWorker(ctx, params) {
    override suspend fun doWork(): Result {
        val repo = FeedRepository.get(applicationContext)
        runCatching {
            val idx = repo.index().value
            idx.dams.forEach { runCatching { repo.dam(it.id) } }
        }
        RiversWidget().updateAll(applicationContext)
        return Result.success()
    }

    companion object {
        fun schedule(context: Context) {
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                "widget-refresh", ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<WidgetRefresh>(30, TimeUnit.MINUTES).build(),
            )
        }
    }
}
