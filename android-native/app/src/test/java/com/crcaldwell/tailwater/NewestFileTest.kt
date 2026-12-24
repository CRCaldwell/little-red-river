package com.crcaldwell.tailwater

import com.crcaldwell.tailwater.data.Clock
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.data.FeedWhole
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.time.Instant
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit

/** The app, its widget and the refresh button can ask for the same file at the same time. Whatever finishes last, the newest good
 *  file stays saved. All files here are simulated. */
class NewestFileTest {
    private val cache = Files.createTempDirectory("newest").toFile()
    private fun resource(p: String) = javaClass.classLoader!!.getResource(p)!!.readText()
    private fun json(p: String) = Json.parseToJsonElement(resource(p)).jsonObject
    private val river = json("feed/greers_ferry.json")

    @Before fun clock() { Clock.now = { Instant.parse("2026-12-22T23:00:00Z") } }
    @After fun reset() { Clock.now = { Instant.now() }; cache.deleteRecursively() }

    /** The file made at [minute] past 4 PM, with a release that tells it apart. */
    private fun file(minute: Int, vararg gone: String): String = JsonObject(river + mapOf(
        "generated_at" to JsonPrimitive("2026-12-22T22:${"%02d".format(minute)}:00+00:00"),
        "current" to JsonObject(river.getValue("current").jsonObject + ("release_cfs" to JsonPrimitive(90_000 + minute))),
    ) - gone.toSet()).let(::seal).toString()

    /** A network that answers request number n only when told to. */
    private val asked = CopyOnWriteArrayList<CompletableFuture<String>>()
    private val repo = FeedRepository(cache, { CompletableFuture<String>().also { asked += it }.get(20, TimeUnit.SECONDS) })
    private suspend fun waitFor(n: Int) { while (asked.size < n) kotlinx.coroutines.delay(5) }
    private val savedFile get() = java.io.File(cache, "greers_ferry.json").readText()

    private fun overlap(first: String?, second: String?): Pair<FeedRepository.Read<Double?>, FeedRepository.Read<Double?>> = runBlocking {
        asked.clear()
        // Two readers of one folder: that the lock belongs to the file, not to the reader, is part of the test.
        val a = async(Dispatchers.IO) { repo.dam("greers_ferry") }
        waitFor(1)
        val b = async(Dispatchers.IO) { repo.dam("greers_ferry") }
        waitFor(2)
        fun answer(n: Int, t: String?) = if (t == null) asked[n].completeExceptionally(java.io.IOException("offline")) else asked[n].complete(t)
        answer(1, second); val y = b.await()
        answer(0, first); val x = a.await()
        fun of(r: FeedRepository.Read<com.crcaldwell.tailwater.data.DamFeed>) = FeedRepository.Read(r.value.current?.releaseCfs, r.offline)
        of(x) to of(y)
    }

    @Test fun theAnswerThatArrivesLastIsComparedWithWhatIsSavedByThen() {
        // The request that started first answers last, with something worse than what the other one has just saved.
        for (late in listOf(file(40), file(55, "hourly"), file(55, "generated_at"), "<html>", null)) {
            cache.listFiles()?.forEach { it.delete() }
            val (x, y) = overlap(late, file(50))
            assertEquals(90_050.0, y.value!!, 0.0)
            assertEquals("the late one gets the saved copy", 90_050.0, x.value!!, 0.0)
            assertFalse("it was saved a moment ago, so it is not marked as old", x.offline)
            assertEquals(file(50), savedFile)
            assertFalse(java.io.File(cache, "greers_ferry.json.failed").exists())
        }
        val (x, _) = overlap(file(55), file(52))
        assertEquals(90_055.0, x.value!!, 0.0)
        assertEquals(file(55), savedFile)
    }

    /** Many at once: without a lock around comparing and saving, an older one slips in after a newer one was compared. */
    @Test fun manyAtOnceLeaveTheNewest() = runBlocking {
        val order = java.util.concurrent.atomic.AtomicInteger()
        val minutes = (0 until 48).shuffled(java.util.Random(7))
        repeat(6) { round ->
            order.set(0)
            cache.listFiles()?.forEach { it.delete() }
            val readers = List(2) { FeedRepository(cache, { file(minutes[order.getAndIncrement()]) }) }
            withContext(Dispatchers.IO) { minutes.indices.map { i -> async { readers[i % 2].dam("greers_ferry") } }.awaitAll() }
            assertEquals("round $round", file(47), savedFile)
        }
    }

    /** Every kind of file needs the time it was published: without one, an old copy could take a new one's place. */
    @Test fun aFileWithoutAPublicationTimeIsNeverSaved() {
        val dir = java.io.File(javaClass.classLoader!!.getResource("feed/index.json")!!.toURI()).parentFile!!
        val all = dir.walkTopDown().filter { it.extension == "json" }.associate { it.relativeTo(dir).path to Json.parseToJsonElement(it.readText()).jsonObject } +
            ("norfork_history.json" to Json.parseToJsonElement("""{"dam":"norfork","columns":["date","lake_ft","gen_mwh"],"rows":[["2026-12-21",553.0,120.5]],"generated_at":"2026-12-22T09:00:00+00:00"}""").jsonObject.let(::seal))
        for ((path, f) in all) {
            assertTrue(path, FeedWhole.check(path, f))
            assertFalse(path, FeedWhole.check(path, seal(JsonObject(f - "generated_at"))))
            for (bad in listOf("", "yesterday", "2026-12-22T09:00:00")) assertFalse("$path $bad", FeedWhole.check(path, JsonObject(f + ("generated_at" to JsonPrimitive(bad)))))
        }
    }

    /** A map without its closed water, or rules without their text, would mislead: they are neither saved nor shown. */
    @Test fun incompleteRegulationDataIsRefused() = runBlocking {
        val path = "maps/bull_shoals.json"
        val map = json("feed/$path")
        val served = mutableMapOf(path to map.toString())
        val repo = FeedRepository(cache, { served[it.removePrefix(FeedRepository.BASE)] ?: error("404") })
        val one = map.getValue("closures").let { it as kotlinx.serialization.json.JsonArray }[0].jsonObject
        fun put(k: String, v: String) = JsonObject(map + (k to Json.parseToJsonElement(v)))
        val bad = listOf("areas", "closures").flatMap { k -> listOf(JsonObject(map - k)) + listOf("null", "[]", "{}", "[\"x\"]", "[{}]", "[${JsonObject(one - "line")}]", "[${JsonObject(one - "toMile")}]").map { put(k, it) } } +
            JsonObject(map - "areas" - "closures") + put("closures", "[${JsonObject(one + ("season" to JsonPrimitive("winter")))}]")
        for (b in bad) for (sealed in listOf(b, seal(b))) { served[path] = sealed.toString(); assertNull("nothing saved yet", repo.jsonFile(path)); assertNull(repo.map("bull_shoals")); assertFalse(java.io.File(cache, "maps_bull_shoals.json").exists()) }
        served[path] = map.toString()
        assertEquals(map, repo.jsonFile(path)!!.value)
        for (b in bad.map(::seal)) {
            served[path] = b.toString()
            java.io.File(cache, "maps_bull_shoals.json").setLastModified(1)
            assertEquals(map, repo.jsonFile(path)!!.let { assertTrue(it.offline); it.value })
        }
        // A river without closed water says so with an empty list.
        assertTrue(FeedWhole.check("maps/ouachita.json", json("feed/maps/ouachita.json")))
        assertFalse(FeedWhole.check("maps/ouachita.json", seal(JsonObject(json("feed/maps/ouachita.json") - "closures"))))
        val rules = json("feed/fishing/ouachita.json").getValue("regulations").jsonObject
        assertTrue(FeedWhole.rules(rules))
        for (s in listOf("[]", "[{}]", "[{\"name\":\"Trout\"}]", "[{\"name\":\"Trout\",\"rules\":[]}]", "[{\"rules\":[\"Five a day\"]}]", "[{\"name\":\"Trout\",\"rules\":[null]}]")) assertFalse(s, FeedWhole.rules(seal(JsonObject(mapOf("regulations" to JsonObject(rules + ("sections" to Json.parseToJsonElement(s)))))).getValue("regulations")))
    }

    /** With nothing whole saved, a damaged file is shown as far as it goes, but never an older one after a newer one. */
    @Test fun damagedFilesKeepTheirOrderToo() = runBlocking {
        var next = ""
        val repo = FeedRepository(cache, { next })
        suspend fun shown(t: String): Double? { next = t; return repo.dam("greers_ferry").value.current?.releaseCfs }
        assertEquals(90_050.0, shown(file(50, "hourly"))!!, 0.0)
        for (late in listOf(file(40, "hourly"), file(55, "hourly", "generated_at"), file(40), "<html>")) assertEquals(90_050.0, shown(late)!!, 0.0)
        assertEquals(90_052.0, shown(file(52, "hourly"))!!, 0.0)
        assertFalse(java.io.File(cache, "greers_ferry.json").exists())
        // None of them says when it was made: the first one stays.
        val undated = FeedRepository(File(cache, "undated"), { next })
        suspend fun seen(t: String): Double? { next = t; return undated.dam("greers_ferry").value.current?.releaseCfs }
        assertEquals(90_050.0, seen(file(50, "hourly", "generated_at"))!!, 0.0)
        assertEquals(90_050.0, seen(file(55, "hourly", "generated_at"))!!, 0.0)
        assertEquals("one that does say it", 90_040.0, seen(file(40, "hourly"))!!, 0.0)
        assertEquals("a whole file ends it", 90_055.0, shown(file(55))!!, 0.0)
        assertEquals(90_055.0, shown(file(57, "hourly"))!!, 0.0)
        assertEquals(file(55), savedFile)
    }

    /** The phone's storage is full: what could not be saved still holds back what is older. */
    @Test fun anAnswerThatCouldNotBeSavedIsNotTakenBack() = runBlocking {
        val folder = java.io.File(cache, "full").apply { writeText("not a folder, so nothing can be saved here") }
        var next = file(50)
        val repo = FeedRepository(folder, { next })
        assertEquals(90_050.0, repo.dam("greers_ferry").value.current!!.releaseCfs!!, 0.0)
        next = file(40)
        assertEquals(90_050.0, repo.dam("greers_ferry").value.current!!.releaseCfs!!, 0.0)
    }

    /** Fishing rules that lost a part are left out, and the rest of the river's page still opens. */
    @Test fun aRiverWithIncompleteRulesStillOpens() = runBlocking {
        val whole = json("feed/fishing/ouachita.json")
        var next = JsonObject(whole + ("regulations" to JsonObject(whole.getValue("regulations").jsonObject - "sections"))).toString()
        val repo = FeedRepository(cache, { next })
        val f = repo.jsonFile("fishing/ouachita.json")!!.value
        assertEquals(whole["water"], f["water"]); assertEquals("left empty, so the screen says they could not be read", JsonObject(emptyMap()), f["regulations"])
        next = json("feed/fishing/spring_river.json").toString()
        assertNull("another river's file", FeedRepository(java.io.File(cache, "b"), { next }).jsonFile("fishing/ouachita.json"))
    }

    /** Nothing whole is saved, so the damaged file on screen is the newest there is: an older damaged one or a lost network keeps it. */
    @Test fun aDamagedFileOnScreenIsNotReplacedByAnOlderOne() = runBlocking {
        val whole = json("feed/fishing/ouachita.json")
        val rules = JsonObject(whole.getValue("regulations").jsonObject - "sections")
        fun damaged(minute: Int) = JsonObject(whole + mapOf("regulations" to rules, "generated_at" to JsonPrimitive("2026-12-22T22:$minute:00+00:00"))).toString()
        var next: String? = damaged(50)
        val repo = FeedRepository(File(cache, "c"), { next ?: throw java.io.IOException("offline") })
        suspend fun made() = repo.jsonFile("fishing/ouachita.json")!!.let { assertEquals(JsonObject(emptyMap()), it.value["regulations"]); (it.value.getValue("generated_at") as JsonPrimitive).content.substring(14, 16) to it.offline }
        assertEquals("50" to false, made())
        for (n in listOf(damaged(40), "<html>", null, json("feed/fishing/spring_river.json").toString())) { next = n; assertEquals("50" to true, made()) }
        next = damaged(55)
        assertEquals("55" to false, made())
    }

    /** A file for another river or gauge is no answer, whatever kind it is. */
    @Test fun anotherRiversFileIsNoAnswer() {
        val good = mapOf("greers_ferry.json" to "{'dam':{'id':'greers_ferry'}}", "greers_ferry_history.json" to "{'dam':'greers_ferry'}", "maps/ouachita.json" to "{'id':'ouachita'}", "gauges/07076000.json" to "{'site':'07076000'}",
            "fishing/greers_ferry.json" to "{'dam':{'id':'greers_ferry'}}", "fishing/ouachita.json" to "{'water':{'id':'ouachita'}}", "guides/norfork.json" to "{'dam_id':'norfork'}",
            "local/norfork.json" to "{'river':'norfork'}", "hatches/norfork.json" to "{'river':'norfork'}", "water_temp/norfork.json" to "{'river':'norfork'}", "weather/norfork.json" to "{'river':'norfork'}")
        fun ours(path: String, t: String) = FeedWhole.ours(path, Json.parseToJsonElement(t.replace('\'', '"')))
        for ((path, t) in good) {
            assertTrue(path, ours(path, t))
            for (bad in listOf(t.replace(Regex(":'(greers_ferry|ouachita|norfork|07076000)'"), ":'beaver'"), "{}", "null", "[]").filter { it != "{}" || !path.startsWith("weather/") }) assertFalse("$path $bad", ours(path, bad))
        }
        assertTrue(ours("index.json", "{'dams':[]}")); assertFalse(ours("index.json", "null"))
    }

    /** The collector writes how many parts a file has. Whatever is lost after that shows, whether or not the number is lost with it. */
    @Test fun aFileThatLostOneEntryIsRefused() = runBlocking {
        val dir = File(javaClass.classLoader!!.getResource("feed/index.json")!!.toURI()).parentFile!!
        /** Copies of [e] in which one list has lost its last entry. */
        fun shorter(e: kotlinx.serialization.json.JsonElement): List<kotlinx.serialization.json.JsonElement> = when (e) {
            is JsonObject -> e.flatMap { (k, v) -> shorter(v).map { JsonObject(e + (k to it)) } }
            is JsonArray -> (if (e.isEmpty()) emptyList() else listOf(JsonArray(e.dropLast(1)))) + (if (e.size > 40) emptyList() else e.flatMapIndexed { i, v -> shorter(v).take(2).map { n -> JsonArray(e.toMutableList().also { it[i] = n }) } })
            else -> emptyList()
        }
        var tried = 0
        for (path in listOf("index.json", "norfork.json", "maps/bull_shoals.json", "fishing/bull_shoals.json", "local/norfork.json", "hatches/bull_shoals.json", "guides/bull_shoals.json", "water_temp/norfork.json", "weather/bull_shoals.json")) {
            val f = Json.parseToJsonElement(File(dir, path).readText()).jsonObject
            assertTrue(path, FeedWhole.check(path, f)); assertFalse("$path without its count", FeedWhole.check(path, JsonObject(f - "parts")))
            for (bad in shorter(f)) { tried++; assertFalse(path, FeedWhole.check(path, bad)) }
        }
        assertTrue("$tried", tried > 100)
        // With nothing saved yet, rules that lost one area are not shown either, with or without the number.
        val good = json("feed/fishing/bull_shoals.json"); val rules = good.getValue("regulations").jsonObject
        val less = JsonObject(rules + ("sections" to JsonArray((rules.getValue("sections") as JsonArray).filterNot { "Seasonal Brown Trout" in it.toString() })))
        for (r in listOf(less, JsonObject(less - "parts"))) {
            assertTrue(FeedWhole.rules(rules)); assertFalse(FeedWhole.rules(r))
            val shown = FeedRepository(File(cache, "r${r.size}"), { seal(JsonObject(good + ("regulations" to JsonPrimitive("x")))).let { o -> JsonObject(o + ("regulations" to r)) }.toString() }).jsonFile("fishing/bull_shoals.json")!!.value
            assertEquals(JsonObject(emptyMap()), shown["regulations"])
        }
        // A copy saved by an earlier version has no number of parts: without a network the river still opens, without its rules.
        val old = File(cache, "o").apply { mkdirs() }
        File(old, "fishing_bull_shoals.json").writeText(JsonObject(good + ("regulations" to JsonObject(rules - "parts")) - "parts").toString())
        val offline = FeedRepository(old, { throw java.io.IOException("offline") }).jsonFile("fishing/bull_shoals.json")!!
        assertTrue(offline.offline); assertEquals(good["dam"], offline.value["dam"]); assertEquals(JsonObject(emptyMap()), offline.value["regulations"])
        // A list of rivers that lost one still names all four.
        val list = json("feed/index.json"); val short = JsonObject(list + ("dams" to JsonArray((list.getValue("dams") as JsonArray).drop(1))))
        assertEquals(FeedWhole.DAMS, FeedRepository(File(cache, "i"), { short.toString() }).index().value.dams.map { it.id }.toSet())
        // A map without its count is not shown while nothing is saved.
        assertNull(FeedRepository(File(cache, "m"), { JsonObject(json("feed/maps/bull_shoals.json") - "parts").toString() }).jsonFile("maps/bull_shoals.json"))
    }

    /** National Weather Service answers can overlap too. */
    @Test fun anEarlierAlertAnswerDoesNotReplaceALaterOne() = runBlocking {
        val answers = CopyOnWriteArrayList<CompletableFuture<String>>()
        val repo = FeedRepository(cache, { error("not used") }, { CompletableFuture<String>().also { answers += it }.get(20, TimeUnit.SECONDS) })
        val a = async(Dispatchers.IO) { repo.alerts(35.5, -92.0) }
        while (answers.size < 1) kotlinx.coroutines.delay(5)
        Clock.now = { Instant.parse("2026-12-22T23:01:00Z") }
        val b = async(Dispatchers.IO) { repo.alerts(35.5, -92.0) }
        while (answers.size < 2) kotlinx.coroutines.delay(5)
        answers[1].complete("""{"features":[{"properties":{"event":"Flash Flood Warning","ends":"2026-12-23T03:00:00Z"}}]}"""); assertEquals(1, b.await().list.size)
        answers[0].complete("""{"features":[]}""")
        assertEquals("the warning stays", 1, a.await().list.size)
        assertTrue(cache.listFiles()!!.single { it.name.startsWith("alerts_") }.readText().contains("Flash Flood Warning"))
    }
}
