package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.HourCell
import com.crcaldwell.tailwater.data.dayWords
import com.crcaldwell.tailwater.data.stretches
import org.junit.Assert.assertEquals
import org.junit.Test

/** The hours of a day in words. */
class DayWordsTest {
    private fun cell(on: Boolean = false, scheduled: Boolean = false, old: Boolean = false, unknown: Boolean = false) =
        HourCell(on = on, low = false, units = if (on) 1 else 0, mw = null, p = null, scheduled = scheduled, old = old, unknown = unknown, chance = false)

    @Test fun wholeDay() {
        assertEquals("all day", stretches((0..23).toList()))
        assertEquals("12am–11pm", stretches((0..22).toList()))
        assertEquals("6am–8am, 11pm–12am", stretches(listOf(6, 7, 23)))
    }

    @Test fun stripInWords() {
        val off = cell(scheduled = true)
        assertEquals("no generation scheduled", dayWords(List(24) { off }))
        assertEquals("generation scheduled 2pm–4pm (schedule not verified)", dayWords(List(24) { if (it in 14..15) cell(on = true, scheduled = true, old = true) else off }))
        assertEquals("no schedule or forecast all day", dayWords(List(24) { cell(unknown = true) }))
    }
}
