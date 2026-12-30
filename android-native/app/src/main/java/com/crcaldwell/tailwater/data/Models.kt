package com.crcaldwell.tailwater.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** The same feed the Apple apps and the web app read (https://data.arkansastailwaters.com/data/). */

@Serializable
data class FeedIndex(
    @SerialName("generated_at") val generatedAt: String? = null,
    val dams: List<DamRef> = emptyList(),
    @SerialName("trout_waters") val troutWaters: List<TroutWater> = emptyList(),
)

/** Trout water with no public generation schedule (Ouachita, Spring River). */
@Serializable
data class TroutWater(
    val id: String, val name: String = "", val subtitle: String? = null, val kind: String? = null,
    val season: String? = null, val lat: Double? = null, val lon: Double? = null,
)

@Serializable
data class DamRef(val id: String, val name: String = "", val river: String = "")

@Serializable
data class DamFeed(
    @SerialName("generated_at") val generatedAt: String? = null,
    val dam: Dam,
    val current: Current? = null,
    val schedule: List<ScheduleDay> = emptyList(),
    val forecast: List<ForecastDay> = emptyList(),
    @SerialName("forecast_meta") val forecastMeta: JsonObject? = null,
    @SerialName("usace_release_forecast") val usaceReleaseForecast: JsonElement? = null,
    @SerialName("rain_forecast") val rainForecast: JsonElement? = null,
    @SerialName("fly_report") val flyReportRaw: JsonObject? = null,
    @SerialName("river_report") val riverReport: JsonObject? = null,
    val flies: List<Fly> = emptyList(),
    val regulations: JsonElement? = null,
    val research: JsonElement? = null,
    val hourly: Hourly? = null,
    val sources: JsonElement? = null,
) {
    val flyReport: FlyReport? get() = flyReportRaw?.let { runCatching { FeedRepository.json.decodeFromJsonElement(FlyReport.serializer(), it) }.getOrNull() }
}

@Serializable
data class Dam(
    val id: String,
    val name: String,
    val river: String = "",
    val units: Double? = null,
    @SerialName("unit_mw") val unitMw: Double? = null,
    @SerialName("unit_cfs") val unitCfs: Double? = null,
    @SerialName("top_conservation_ft") val topConservationFt: Double? = null,
    @SerialName("top_flood_ft") val topFloodFt: Double? = null,
    val lat: Double? = null,
    val lon: Double? = null,
)

@Serializable
data class Current(
    @SerialName("hour_start") val hourStart: String? = null,
    @SerialName("gen_mwh") val genMwh: Double? = null,
    @SerialName("units_equiv") val unitsEquiv: Double? = null,
    @SerialName("turbine_cfs") val turbineCfs: Double? = null,
    @SerialName("spill_cfs") val spillCfs: Double? = null,
    @SerialName("release_cfs") val releaseCfs: Double? = null,
    @SerialName("release_source") val releaseSource: String? = null,
    // The last levels the feed knew and when each was measured. Screens never show these: they ask DamFeed.levels(), which
    // looks at the clock.
    @SerialName("lake_ft") val lastLake: Double? = null,
    @SerialName("lake_at") val lakeAt: String? = null,
    @SerialName("tailwater_ft") val lastTailwater: Double? = null,
    @SerialName("tailwater_at") val tailwaterAt: String? = null,
    @SerialName("lake_vs_top_conservation_ft") val lastLakeVsFull: Double? = null,
)

@Serializable
data class ScheduleDay(
    val date: String,
    val weekday: String? = null,
    @SerialName("scheduled_mw") val scheduledMw: List<Double?> = emptyList(),
    @SerialName("scheduled_mwh") val scheduledMwh: Double? = null,
    @SerialName("actual_mwh") val actualMwh: List<Double?> = emptyList(),
    val versions: Int? = null,
    /** When SWPA's page was last read successfully, worked out by FeedCheck. Null = nobody can say. */
    val checked: String? = null,
)

@Serializable
data class ForecastDay(
    val date: String,
    val lead: Int? = null,
    @SerialName("p_generate") val pGenerate: Double? = null,
    @SerialName("expected_mwh") val expectedMwh: Double? = null,
    @SerialName("hourly_p") val hourlyP: List<Double?> = emptyList(),
    @SerialName("likely_units") val likelyUnits: List<Double?> = emptyList(),
    @SerialName("expected_units") val expectedUnits: List<Double>? = null,
    @SerialName("unit_hours") val unitHours: Double? = null,
    @SerialName("gen_window") val genWindow: GenWindow? = null,
    @SerialName("gen_hours") val genHours: Double? = null,
    @SerialName("unit_hours_by_level") val unitHoursByLevel: List<UnitLevel> = emptyList(),
    /** Where the day comes from: "schedule" (SWPA's posted schedule) or "model" (our odds). */
    val basis: String? = null,
)

@Serializable
data class UnitLevel(val units: Int = 0, val hours: Double = 0.0)

@Serializable
data class GenWindow(
    @SerialName("start_hour") val startHour: Int,
    @SerialName("end_hour") val endHour: Int,
    @SerialName("max_units") val maxUnits: Int = 0,
    val contiguous: Boolean? = null,
)

@Serializable
data class Hourly(val columns: List<String> = emptyList(), val rows: List<JsonArray> = emptyList())

@Serializable
data class FlyReport(
    val season: String? = null,
    val summary: String? = null,
    @SerialName("low_water") val lowWater: List<Fly> = emptyList(),
    val generation: List<Fly> = emptyList(),
    @SerialName("hot_fly") val hotFly: HotFly? = null,
)

@Serializable
data class Fly(val name: String = "", val size: String? = null, val note: String? = null)

@Serializable
data class HotFly(
    val label: String? = null,
    val name: String? = null,
    val title: String? = null,
    val date: String? = null,
    val size: String? = null,
    val also: List<String> = emptyList(),
)

/** River map geometry ([lon, lat] pairs). */
@Serializable
data class RiverMap(
    val id: String = "",
    val bbox: List<Double> = emptyList(),
    val lakeOutline: List<List<List<Double>>> = emptyList(),
    val riverLine: List<List<Double>> = emptyList(),
    val dam: List<Double>? = null,
    val gauges: List<GaugeRef> = emptyList(),
)

@Serializable
data class GaugeRef(val usgs: String = "", val name: String = "")

@Serializable
data class UsaceDay(val date: String, @SerialName("release_cfs") val releaseCfs: Double? = null, @SerialName("approx_unit_hours") val approxUnitHours: Double? = null)

@Serializable
data class RainDay(val date: String, @SerialName("rain_in") val rainIn: Double? = null, val pop: Int? = null)

@Serializable
data class Backtest(
    @SerialName("test_period") val testPeriod: String? = null,
    @SerialName("days_scored") val daysScored: Double? = null,
    @SerialName("day_accuracy") val dayAccuracy: Double? = null,
    @SerialName("day_accuracy_always_yes") val dayAccuracyAlwaysYes: Double? = null,
)

@Serializable
data class ForecastMeta(@SerialName("trained_through") val trainedThrough: String? = null, val backtest: Backtest? = null)

/** Server copy of NWS weather for a river (weather/<id>.json). */
@Serializable
data class Weather(
    @SerialName("generated_at") val generatedAt: String? = null,
    val station: Station? = null,
    val observation: Observation? = null,
    val hourly: List<Period> = emptyList(),
    val daily: List<Period> = emptyList(),
    @SerialName("radar_station") val radarStation: String? = null,
    val source: String? = null,
)

@Serializable
data class Station(val id: String? = null, val name: String? = null, val miles: Double? = null)

@Serializable
data class Measure(val value: Double? = null)

@Serializable
data class Observation(
    val timestamp: String? = null,
    val textDescription: String? = null,
    val temperature: Measure? = null,
    val windSpeed: Measure? = null,
    val windGust: Measure? = null,
    val relativeHumidity: Measure? = null,
    val barometricPressure: Measure? = null,
    val windDirection: Measure? = null,
)

@Serializable
data class Period(
    val name: String = "",
    val startTime: String = "",
    val isDaytime: Boolean = true,
    val temperature: Int? = null,
    val shortForecast: String = "",
    val detailedForecast: String = "",
    val probabilityOfPrecipitation: Measure? = null,
    val windSpeed: String? = null,
    val windDirection: String? = null,
)

/** NWS warnings: [current] = the National Weather Service answered at [at]; otherwise [list] was saved then. */
data class Alerts(val current: Boolean, val at: java.time.Instant, val list: List<AlertProps> = emptyList())

@Serializable
data class SavedAlerts(val at: Long, val list: List<AlertProps>)

/** One NWS active alert (GeoJSON). */
@Serializable
data class AlertFeature(val properties: AlertProps = AlertProps())

@Serializable
data class AlertProps(val event: String = "", val headline: String? = null, val description: String? = null, val instruction: String? = null, val ends: String? = null)

/** Water temperature normals (water_temp/<id>.json). */
@Serializable
data class WaterTemp(val sites: List<WaterTempSite> = emptyList(), val note: String? = null, val source: String? = null)

@Serializable
data class WaterTempSite(val name: String = "", val usgs: String = "", val years: String? = null, @SerialName("normal_by_doy") val normalByDoy: List<List<Double>?> = emptyList())

@Serializable
data class GaugeFile(val series: Map<String, List<List<Double>>> = emptyMap())
