package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.Background
import kotlinx.coroutines.Dispatchers
import org.junit.rules.ExternalResource

/** Files are read on the test's own thread, so that a screen never changes on two threads at once. */
class InPlace : ExternalResource() {
    override fun before() { Background.files = Dispatchers.Unconfined; Background.maps = Dispatchers.Unconfined }
    override fun after() = background()
    /** For a test of loads that overlap. */
    fun background() { Background.files = Dispatchers.IO; Background.maps = Dispatchers.Default }
}
