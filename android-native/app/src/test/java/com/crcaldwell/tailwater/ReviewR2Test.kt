package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.ForecastDay
import com.crcaldwell.tailwater.data.forecastWords
import com.crcaldwell.tailwater.data.gaugesSeen
import com.crcaldwell.tailwater.data.hoursInWords
import com.crcaldwell.tailwater.data.noHours
import com.crcaldwell.tailwater.ui.tabs.Pt
import com.crcaldwell.tailwater.ui.tabs.genWords
import com.crcaldwell.tailwater.ui.tabs.lakeWords
import com.crcaldwell.tailwater.ui.tabs.recordLine
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

/** Gauge times per value, and the charts in words. */
class ReviewR2Test {
    @After fun clock() { Clock.now = { Instant.now() } }

    @Test fun everyGaugeValueHasItsOwnTime() {
        Clock.now = { Instant.parse("2026-12-18T20:00:00Z") }
        val fresh = Instant.parse("2026-12-18T19:30:00Z").epochSecond; val old = Instant.parse("2026-12-18T13:00:00Z").epochSecond
        gaugesSeen(listOf("Flow" to fresh, "Water temp" to old)).let {
            assertEquals(listOf(false, true), it.map { s -> s.late })
            assertEquals(listOf("Flow: measured", "Water temp: data delayed · measured"), it.map { s -> s.text.substringBefore("easured") + "easured" })
        }
        val same = gaugesSeen(listOf("Flow" to fresh, "Water temp" to fresh))
        assertEquals(1, same.size); assertEquals("Measured", same[0].text.take(8))
        assertEquals(0, gaugesSeen(emptyList()).size)
    }

    @Test fun hoursThatSayTheSameAreSaidOnce() {
        assertEquals("nothing scheduled 12am–2pm; 48 MW scheduled 2pm–4pm; schedule missing 4pm–12am",
            hoursInWords(List(24) { if (it < 14) "nothing scheduled" else if (it < 16) "48 MW scheduled" else "schedule missing" }))
        assertEquals("schedule missing all day", hoursInWords(List(24) { "schedule missing" }))
        assertEquals("", hoursInWords(List(24) { "" }))
    }

    @Test fun everyForecastHourIsSaid() {
        val p = List(24) { if (it < 20) 0.03 else if (it < 23) 0.62 else null }
        assertEquals("Hourly forecast: 3% chance of generation 12am–8pm; 62% chance of generation 8pm–11pm; no forecast 11pm–12am.", forecastWords(ForecastDay(date = "2026-12-29", hourlyP = p)))
        val both = ForecastDay(date = "2026-12-29", hourlyP = List(24) { 0.5 }, likelyUnits = List(24) { if (it == 0) 0.0 else if (it == 1) 1.0 else 2.0 })
        assertEquals("Hourly forecast: 0 unit-equivalents predicted, 50% chance of generation 12am–1am; 1 unit-equivalent predicted, 50% chance of generation 1am–2am; " +
            "2 unit-equivalents predicted, 50% chance of generation 2am–12am.", forecastWords(both))
    }

    @Test fun noUnitsWithAHighChanceIsNotNoGeneration() =
        assertEquals("Hourly forecast: 0 unit-equivalents predicted, 90% chance of generation all day.",
            forecastWords(ForecastDay(date = "2026-12-29", hourlyP = List(24) { 0.9 }, likelyUnits = List(24) { 0.0 })))

    /** The headline of a day without expected hours never denies a real chance. */
    @Test fun noHoursKeepsTheChance() {
        fun says(day: Double?, hour: Double?) = noHours(ForecastDay(date = "2026-12-29", pGenerate = day, hourlyP = List(24) { hour }, likelyUnits = List(24) { 0.0 }))
        assertEquals("No particular hours predicted. Chance of generation: 49%", says(0.49, 0.2))
        assertEquals("No particular hours predicted. Chance of generation: 5% (highest hour 30%)", says(0.05, 0.3))
        assertEquals("No particular hours predicted. Chance of generation: 4%", says(0.04, 0.02))
        assertEquals("No particular hours predicted. Chance of generation: under 1%", says(0.003, null))
        assertEquals("No particular hours predicted. Highest hourly chance: 30%", says(null, 0.3))
        assertEquals("No particular hours predicted", says(null, null))
    }

    @Test fun theRecordIsShownOnceItMeansSomething() {
        fun says(t: String) = recordLine(Json.parseToJsonElement(t).jsonObject)
        assertEquals("Since Dec 1, 2026, the forecasts shown here were right on 91% of 100 calls, one to seven days ahead. \"Same as yesterday\" would have been right on 80%.",
            says("""{"since":"2026-12-01","calls":100,"right":91,"yesterday_right":80}"""))
        assertEquals("", says("""{"since":"2026-12-01","calls":60,"right":50,"yesterday_right":40}"""))
        assertEquals("", says("""{"calls":100,"right":91,"yesterday_right":80}"""))
        assertEquals("", recordLine(null))
    }

    @Test fun lakeAndGenerationInWords() {
        val t = Instant.parse("2026-12-18T18:00:00Z").toEpochMilli()
        val pts = listOf(Pt(t, 460.0, 0.0), Pt(t + 3_600_000, 459.5, null), Pt(t + 7_200_000, 459.75, 96.0))
        assertEquals("Line chart of the lake level from December 18, 2026 to December 18, 2026. Latest 459.75 ft on December 18, 2026. " +
            "Lowest 459.50 ft on December 18, 2026, highest 460.00 ft on December 18, 2026. Full pool is 462.04 ft.", lakeWords(pts, 462.04))
        assertEquals("Bar chart of generation: 96 MWh in all, in 1 of the 2 hours with a reading, at most 96 MWh in one hour. The Data tab lists every hour.", genWords(pts, true))
        assertEquals("No generation readings.", genWords(listOf(Pt(t, 460.0, null)), false))
    }
}
