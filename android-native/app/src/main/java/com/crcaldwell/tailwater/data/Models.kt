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
    @SerialName("trout_waters") val troutWaters: List<DamRef> = emptyList(),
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
    @SerialName("fly_report") val flyReport: FlyReport? = null,
    @SerialName("river_report") val riverReport: JsonObject? = null,
    val flies: List<Fly> = emptyList(),
    val regulations: JsonElement? = null,
    val research: JsonElement? = null,
    val hourly: Hourly? = null,
    val sources: JsonElement? = null,
)

@Serializable
data class Dam(
    val id: String,
    val name: String,
    val river: String = "",
    val units: Int = 1,
    @SerialName("unit_mw") val unitMw: Double = 1.0,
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
    @SerialName("lake_ft") val lakeFt: Double? = null,
    @SerialName("lake_at") val lakeAt: String? = null,
    @SerialName("tailwater_ft") val tailwaterFt: Double? = null,
    @SerialName("lake_vs_top_conservation_ft") val lakeVsTopConservationFt: Double? = null,
)

@Serializable
data class ScheduleDay(
    val date: String,
    val weekday: String? = null,
    @SerialName("scheduled_mw") val scheduledMw: List<Double>? = null,
    @SerialName("scheduled_mwh") val scheduledMwh: Double? = null,
    @SerialName("actual_mwh") val actualMwh: List<Double?>? = null,
    val versions: Int? = null,
    @SerialName("fetched_at") val fetchedAt: String? = null,
)

@Serializable
data class ForecastDay(
    val date: String,
    val lead: Int? = null,
    @SerialName("p_generate") val pGenerate: Double = 0.0,
    @SerialName("expected_mwh") val expectedMwh: Double? = null,
    @SerialName("hourly_p") val hourlyP: List<Double>? = null,
    @SerialName("likely_units") val likelyUnits: List<Int>? = null,
    @SerialName("expected_units") val expectedUnits: List<Double>? = null,
    @SerialName("unit_hours") val unitHours: Double? = null,
    @SerialName("gen_window") val genWindow: GenWindow? = null,
)

@Serializable
data class GenWindow(
    @SerialName("start_hour") val startHour: Int,
    @SerialName("end_hour") val endHour: Int,
    @SerialName("max_units") val maxUnits: Int = 0,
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
)
