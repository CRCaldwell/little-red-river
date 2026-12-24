package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.GenStatus
import com.crcaldwell.tailwater.data.SAFETY
import com.crcaldwell.tailwater.data.caution
import com.crcaldwell.tailwater.data.genStatus
import com.crcaldwell.tailwater.data.observedText
import com.crcaldwell.tailwater.ui.components.panel
import com.crcaldwell.tailwater.ui.theme.Tw
import kotlinx.coroutines.delay

/** The time a screen was last drawn for. Anything that shows a reading's age or status reads it, so it is drawn again
 *  every minute: a reading keeps ageing while the app stays open, with or without a signal. */
val LocalTick = compositionLocalOf { 0L }

/** Ticks every minute while the app is on screen, and at once when it comes back. */
@Composable
fun rememberMinuteTick(): Long {
    var tick by remember { mutableLongStateOf(Clock.now().toEpochMilli()) }
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(owner) {
        owner.repeatOnLifecycle(Lifecycle.State.RESUMED) { while (true) { tick = Clock.now().toEpochMilli(); delay(60_000L) } }
    }
    return tick
}

/** Counts the taps on a page's refresh button, for the panels that load their own readings. */
val LocalRefresh = compositionLocalOf { 0 }

/** Loads at once, then every 10 minutes while the app is open, and straight away when it comes back after longer. */
@Composable
fun RefreshLoop(key: Any, load: suspend (preferCache: Boolean) -> Unit) {
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(key, owner) {
        var last = 0L
        owner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val wait = last + 10 * 60_000L - System.currentTimeMillis()
                if (last != 0L && wait in 1..10 * 60_000L) delay(wait)
                val first = last == 0L
                last = System.currentTimeMillis()
                load(first)
            }
        }
    }
}

@Composable
fun DamFeed.liveStatus(): GenStatus { LocalTick.current; return genStatus() }

/** "Observed: 4:00 PM · 60 min ago", under the status. */
@Composable
fun ObservedLine(f: DamFeed, modifier: Modifier = Modifier) {
    LocalTick.current
    f.observedText().takeIf { it.isNotEmpty() }?.let { Text(it, fontSize = 12.5.sp, lineHeight = 17.sp, color = Tw.mut, modifier = modifier) }
}

/** Amber line for something the reader must know (web: .unk). */
@Composable
fun UnknownText(text: String, modifier: Modifier = Modifier) = Text(text, fontSize = 12.5.sp, lineHeight = 17.sp, color = Tw.warnInk, modifier = modifier)

/** Under anything read from the feed whose own latest update failed. */
@Composable
fun SavedLine(saved: Boolean?, modifier: Modifier = Modifier) { if (saved == true) UnknownText(SAVED, modifier) }

/** Old or missing readings get a larger warning than the other notes (web: .unk.big). */
@Composable
fun UnsureText(text: String, modifier: Modifier = Modifier) = Text(text, fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, color = Tw.warnInk,
    modifier = modifier.background(Tw.soon.copy(alpha = 0.12f), RoundedCornerShape(9.dp)).padding(horizontal = 10.dp, vertical = 8.dp))

private val GenStatus.unsure get() = this == GenStatus.UNKNOWN || this == GenStatus.DELAYED

@Composable
fun CautionLine(f: DamFeed, modifier: Modifier = Modifier) {
    val st = f.liveStatus()
    f.caution().takeIf { it.isNotEmpty() }?.let { if (st.unsure) UnsureText(it, modifier) else UnknownText(it, modifier) }
}

/** The safety warning, on every screen with flow or generation and in every state, also while loading and after a failure (W-02). */
@Composable
fun SafetyLine(modifier: Modifier = Modifier) = Text(SAFETY, fontSize = 13.5.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, color = Tw.warnInk,
    modifier = modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Tw.soon.copy(alpha = 0.12f)).border(1.dp, Tw.soon.copy(alpha = 0.35f), RoundedCornerShape(12.dp))
        .drawBehind { drawRect(Tw.soon, size = Size(4.dp.toPx(), size.height)) }.padding(start = 14.dp, end = 12.dp, top = 10.dp, bottom = 10.dp))

/** The second warning for old or missing readings, on the tabs that don't have the Now tab's own banner. */
@Composable
fun UnsureBanner(f: DamFeed) { if (f.liveStatus().unsure) { CautionBanner(f); Spacer(Modifier.height(14.dp)) } }

/** Banner at the top of the Now tab when the status needs explaining. */
@Composable
fun CautionBanner(f: DamFeed) {
    val st = f.liveStatus()
    f.caution().takeIf { it.isNotEmpty() }?.let {
        Column(Modifier.fillMaxWidth().panel(12.dp, Tw.soon.copy(alpha = 0.35f)).padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("${st.text}. $it", fontSize = 14.sp, color = Tw.warnInk)
        }
    }
}
