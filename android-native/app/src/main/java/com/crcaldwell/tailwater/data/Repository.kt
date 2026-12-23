package com.crcaldwell.tailwater.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant

/**
 * Reads the shared feed. Each file is cached on disk, so the app opens instantly and still works with
 * no signal on the river; a fresh copy replaces it whenever the network answers with a complete file.
 */
class FeedRepository(
    private val cacheDir: File,
    private val fetcher: (String) -> String = ::httpGet,
    private val alertFetcher: (String) -> String = ::httpGet,
    /** The rivers that a whole list of rivers names (tests use fewer). */
    private val rivers: Set<String> = FeedWhole.DAMS + FeedWhole.WATERS,
) {

    companion object {
        const val BASE = "https://data.arkansastailwaters.com/data/"
        val json = Json { ignoreUnknownKeys = true; isLenient = true; coerceInputValues = true }

        /** For answers where a mistake must not pass as good news: a field of the wrong type is an error here, not a guess. */
        private val strict = Json { ignoreUnknownKeys = true }
        private val number = Regex("-?(0|[1-9][0-9]*)([.][0-9]+)?([eE][+-]?[0-9]+)?")

        /** The warnings in a National Weather Service answer. Throws unless all of it is valid JSON of the expected shape. */
        fun warnings(answer: String): List<AlertProps> {
            val list = ((parse(answer) as JsonObject)["features"] as JsonArray).map { strict.decodeFromJsonElement(AlertFeature.serializer(), it).properties }
            check(list.all { it.event.isNotBlank() }) { "a warning without a name" }
            return list
        }

        /** Valid JSON or an exception. */
        private fun parse(text: String): JsonElement = strict.parseToJsonElement(text).also { check(valid(it)) { "not JSON" } }

        /** The parser lets a bare word through as a value ({"a":oops}); JSON does not. */
        private fun valid(e: JsonElement): Boolean = when (e) {
            is JsonObject -> e.values.all(::valid)
            is JsonArray -> e.all(::valid)
            is JsonPrimitive -> e.isString || e.content in listOf("true", "false", "null") || number.matches(e.content)
        }

        @Volatile private var instance: FeedRepository? = null
        fun get(context: Context): FeedRepository = instance ?: synchronized(this) {
            instance ?: FeedRepository(File(context.cacheDir, "feed")).also { instance = it }
        }

        fun httpGet(url: String): String {
            val c = URL(url).openConnection() as HttpURLConnection
            c.connectTimeout = 15_000
            c.readTimeout = 30_000
            c.setRequestProperty("Cache-Control", "no-cache")
            c.setRequestProperty("User-Agent", "ArkansasTailwaters-Android (arkansastailwaters.com)")
            c.setRequestProperty("Accept", "application/geo+json, application/json")
            try {
                if (c.responseCode !in 200..299) error("HTTP ${c.responseCode} for $url")
                return c.inputStream.bufferedReader().use { it.readText() }
            } finally {
                c.disconnect()
            }
        }
    }

    /** Result of a read: the data, and whether it is the saved copy because the live update failed. */
    data class Read<T>(val value: T, val offline: Boolean)

    /** A file's mark that its latest update failed or was refused. It is on disk beside the saved copy, because the app and the
     *  widget open that copy without asking the network while it is new, also after a restart. */
    private fun mark(f: File) = File(cacheDir, f.name + ".failed")
    private fun failed(f: File) { runCatching { cacheDir.mkdirs(); mark(f).createNewFile() } }

    /** One feed file. An answer replaces the saved copy only if it is not older and it is whole: valid JSON that [FeedWhole] finds complete and
     *  [read] accepts. Otherwise the saved copy stays and is used. With no usable saved copy, whatever [read] could still
     *  make of the answer is shown (missing parts are then unknown) but not saved. */
    private suspend fun <T> file(path: String, preferCache: Boolean, maxAgeMs: Long = 10 * 60_000L, read: (String) -> T): Read<T> = withContext(Dispatchers.IO) {
        val f = File(cacheDir, path.replace('/', '_'))
        fun saved(): Read<T>? = runCatching { Read(read(f.readText()), true) }.getOrNull()
        if (preferCache && f.exists() && System.currentTimeMillis() - f.lastModified() in 0 until maxAgeMs) saved()?.let { return@withContext it.copy(offline = mark(f).exists()) }
        try {
            val t = fetcher(BASE + path)
            val good = runCatching { parse(t).takeIf { FeedWhole.check(path, it, rivers) } }.getOrNull()
            // An answer older than the saved copy is no update either.
            if (good != null && FeedCheck.replaces(good, runCatching { parse(f.readText()) }.getOrNull())) {
                val value = read(t)
                // The mark goes only once the new copy is in place. If it can't be written, the old copy is still there and still marked.
                if (save(f, t)) mark(f).delete() else failed(f)
                Read(value, false)
            } else { failed(f); saved() ?: Read(read(t), false) }
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            failed(f)
            saved() ?: throw e
        }
    }

    /** Written beside the old copy and then swapped in, so an app killed halfway through can't leave half a file. */
    private fun save(f: File, text: String): Boolean = runCatching {
        cacheDir.mkdirs()
        val t = File.createTempFile("new", ".tmp", cacheDir)
        t.writeText(text)
        t.renameTo(f).also { if (!it) t.delete() }
    }.getOrDefault(false)

    suspend fun index(preferCache: Boolean = false) = file("index.json", preferCache) { json.decodeFromString<FeedIndex>(it) }
    suspend fun dam(id: String, preferCache: Boolean = false) = file("$id.json", preferCache) { FeedCheck.parse(it, id) }

    /** The river's outline, for drawing only. The map tab reads the same file with [jsonFile]. */
    suspend fun map(id: String): RiverMap? = runCatching { file("maps/$id.json", true, 24 * 3600_000L) { json.decodeFromString<RiverMap>(it) }.value }.getOrNull()?.takeIf { it.id == id }   // never another river's map
    suspend fun weather(id: String): Read<Weather>? = runCatching { file("weather/$id.json", true) { json.decodeFromString<Weather>(it) } }.getOrNull()
    suspend fun waterTemp(id: String): Read<WaterTemp>? = runCatching { file("water_temp/$id.json", true, 3600_000L) { json.decodeFromString<WaterTemp>(it) } }.getOrNull()
    suspend fun gauge(site: String): Read<GaugeFile>? = runCatching { file("gauges/$site.json", true) { json.decodeFromString<GaugeFile>(it) } }.getOrNull()

    /** NWS warnings for a point. Only a complete, readable answer counts as an answer ([Alerts.current]); otherwise these
     *  are the last warnings seen that have not ended, with the time they were seen. */
    suspend fun alerts(lat: Double?, lon: Double?): Alerts = withContext(Dispatchers.IO) {
        val now = Clock.now()
        if (lat == null || lon == null) return@withContext Alerts(false, now)
        val at = String.format(java.util.Locale.US, "%.4f,%.4f", lat, lon)
        val saved = File(cacheDir, "alerts_$at.json")
        try {
            val list = warnings(alertFetcher("https://api.weather.gov/alerts/active?point=$at"))
            save(saved, json.encodeToString(SavedAlerts.serializer(), SavedAlerts(now.toEpochMilli(), list)))
            Alerts(true, now, list)
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            val seen = runCatching { json.decodeFromString<SavedAlerts>(saved.readText()) }.getOrNull()?.takeIf { it.at <= now.toEpochMilli() + 5 * 60_000L }
                ?: return@withContext Alerts(false, now)
            // A saved warning is kept until its own end time; one without an end time, for a day.
            Alerts(false, Instant.ofEpochMilli(seen.at), seen.list.filter { (FeedCheck.time(it.ends)?.toEpochMilli() ?: (seen.at + 86_400_000L)) > now.toEpochMilli() })
        }
    }

    suspend fun jsonFile(path: String, maxAgeMs: Long = 3600_000L): Read<JsonObject>? =
        runCatching { file(path, true, maxAgeMs) { json.parseToJsonElement(it) as JsonObject } }.getOrNull()
}
