package com.crcaldwell.tailwater.ui.tabs

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Air
import androidx.compose.material.icons.filled.Compress
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.clickable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.crcaldwell.tailwater.data.AlertProps
import com.crcaldwell.tailwater.data.CENTRAL
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.Weather
import com.crcaldwell.tailwater.data.ago
import com.crcaldwell.tailwater.data.c2f
import com.crcaldwell.tailwater.data.fmt
import com.crcaldwell.tailwater.data.hourLabel
import com.crcaldwell.tailwater.data.timeLabel
import com.crcaldwell.tailwater.ui.LocalRepo
import com.crcaldwell.tailwater.ui.StatTile
import com.crcaldwell.tailwater.ui.components.SectionCard
import java.time.OffsetDateTime

@Composable
fun WeatherTab(f: DamFeed) = WeatherTab(f.dam.id, f.dam.lat, f.dam.lon)

@Composable
fun WeatherTab(id: String, lat: Double?, lon: Double?) {
    val repo = LocalRepo.current
    val w by produceState<Weather?>(null, id) { value = repo?.weather(id) }
    val alerts by produceState(emptyList<AlertProps>(), id) { value = repo?.alerts(lat, lon) ?: emptyList() }
    Column(Modifier.padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        alerts.forEach { AlertCard(it) }
        val wx = w
        if (wx == null) { if (repo != null) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally).padding(24.dp)) else Text("Weather is unavailable right now."); return@Column }
        WeatherBody(wx)
    }
}

/** Live NWS alerts for a point, shown at the top of Now (the Apple apps' AlertsBanner). */
@Composable
fun AlertsBanner(lat: Double?, lon: Double?) {
    val repo = LocalRepo.current
    val alerts by produceState(emptyList<AlertProps>(), lat, lon) { value = repo?.alerts(lat, lon) ?: emptyList() }
    if (alerts.isEmpty()) return
    Column(Modifier.padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { alerts.forEach { AlertCard(it) } }
}

@Composable
fun AlertCard(a: AlertProps) {
    var open by remember { mutableStateOf(false) }
    Card(Modifier.fillMaxWidth().clickable { open = !open }, colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer, contentColor = MaterialTheme.colorScheme.onErrorContainer)) {
        Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Warning, null)
                Text("  ${a.event}", style = MaterialTheme.typography.titleSmall)
            }
            a.headline?.let { Text(it, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(top = 4.dp)) }
            if (open) {
                a.description?.let { Text(it, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(top = 8.dp)) }
                a.instruction?.let { Text(it, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(top = 8.dp)) }
            } else Text("Tap for details", style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(top = 4.dp))
        }
    }
}

@Composable
fun WeatherBody(w: Weather) {
    val o = w.observation
    val t = c2f(o?.temperature?.value)
    val wind = o?.windSpeed?.value?.div(1.609)
    val ctx = LocalContext.current
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        StatTile(Icons.Filled.Thermostat, "Now", t?.let { fmt(it) } ?: "–", "°F", o?.textDescription ?: "", Modifier.weight(1f))
        StatTile(Icons.Filled.Air, "Wind", wind?.let { fmt(it) } ?: "–", "mph", o?.windGust?.value?.let { "gusts ${fmt(it / 1.609)}" } ?: "", Modifier.weight(1f))
    }
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        StatTile(Icons.Filled.WaterDrop, "Humidity", fmt(o?.relativeHumidity?.value), "%", "", Modifier.weight(1f))
        StatTile(Icons.Filled.Compress, "Pressure", o?.barometricPressure?.value?.let { fmt(it / 3386.39, 2) } ?: "–", "inHg", "", Modifier.weight(1f))
    }
    Note("Observed at ${w.station?.name ?: ""} (${fmt(w.station?.miles)} mi away), ${timeLabel(o?.timestamp)}.")
    SectionCard("Next 24 hours") {
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            w.hourly.take(24).forEach { h ->
                Column(Modifier.width(52.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    val hr = runCatching { OffsetDateTime.parse(h.startTime).atZoneSameInstant(CENTRAL).hour }.getOrDefault(0)
                    Text(hourLabel(hr), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text("${h.temperature ?: "–"}°", style = MaterialTheme.typography.titleMedium)
                    Text(h.probabilityOfPrecipitation?.value?.takeIf { it > 0 }?.let { "${fmt(it)}%" } ?: " ", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                    Text(h.shortForecast, style = MaterialTheme.typography.labelSmall, textAlign = TextAlign.Center, maxLines = 3, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
    SectionCard("7-day forecast") {
        w.daily.forEachIndexed { i, d ->
            if (i > 0) HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(d.name, style = MaterialTheme.typography.titleSmall, modifier = Modifier.width(110.dp))
                Text(d.shortForecast, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                Text("${if (d.isDaytime) "High" else "Low"} ${d.temperature ?: "–"}°" + (d.probabilityOfPrecipitation?.value?.takeIf { it > 0 }?.let { " · ${fmt(it)}%" } ?: ""),
                    style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Medium, textAlign = TextAlign.End)
            }
        }
    }
    w.radarStation?.let { r ->
        TextButton(onClick = { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://radar.weather.gov/station/$r/standard"))) }) { Text("Open NWS radar ($r)") }
    }
    Note("${w.source ?: "National Weather Service"} · updated ${ago(w.generatedAt)}")
}
