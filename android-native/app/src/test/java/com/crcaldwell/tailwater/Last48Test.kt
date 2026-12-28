package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.Dam
import com.crcaldwell.tailwater.data.DamFeed
import com.crcaldwell.tailwater.data.Hourly
import com.crcaldwell.tailwater.data.last48
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** "Last 48 hours" ends at the newest reading, but at the last full hour once that reading is late. */
class Last48Test {
    private val now = Instant.parse("2026-12-22T23:00:00Z")
    private fun rows(newest: String, n: Int = 48) = DamFeed(dam = Dam("greers_ferry", "Greers Ferry"), hourly = Hourly(rows = List(n) { i ->
        JsonArray(listOf(JsonPrimitive(Instant.parse(newest).minusSeconds((n - 1L - i) * 3600).toString()), JsonPrimitive(0.0)))
    })).last48(now)

    @Test fun newestReadingInTime() = listOf("2026-12-22T21:00:00Z", "2026-12-22T19:00:00Z").forEach { t -> // over at most 3 hours ago
        val r = rows(t)
        assertEquals(48, r.size)
        assertEquals(Instant.parse(t), r.last().start.toInstant())
        assertTrue(r.all { it.gen == 0.0 })
    }

    @Test fun lateReadingsLeaveGaps() {
        val r = rows("2026-12-22T18:00:00Z") // over 4 hours ago
        assertEquals(48, r.size)
        assertEquals(Instant.parse("2026-12-22T22:00:00Z"), r.last().start.toInstant())
        assertEquals(List(44) { false } + List(4) { true }, r.map { it.gen == null })
    }

    @Test fun missingHoursStayGaps() {
        assertEquals(8, rows("2026-12-22T21:00:00Z", 40).count { it.gen == null })
        assertTrue(rows("2026-12-18T18:00:00Z").all { it.gen == null })
        assertTrue(rows("2026-12-22T21:00:00Z", 0).isEmpty())
    }
}
