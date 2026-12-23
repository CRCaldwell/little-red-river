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
 * no signal on the river; a fresh copy replaces it whenever the network answers.
 */
class FeedRepository(
    private val cacheDir: File,
    private val fetcher: (String) -> String = ::httpGet,
    private val alertFetcher: (String) -> String = ::httpGet,
) {

    companion object {
        const val BASE = "https://data.arkansastailwaters.com/data/"
        val json = Json { ignoreUnknownKeys = true; isLenient = true; coerceInputValues = true }

        /** For answers where a mistake must not pass as good news: a field of the wrong type is an error here, not a guess. */
        private val strict = Json { ignoreUnknownKeys = true }
        private val number = Regex("-?(0|[1-9][0-9]*)([.][0-9]+)?([eE][+-]?[0-9]+)?")

        /** The warnings in a National Weather Service answer. Throws unless all of it is valid JSON of the expected shape. */
        fun warnings(answer: String): List<AlertProps> {
            val root = strict.parseToJsonElement(answer)
            check(valid(root)) { "not JSON" }
            val list = ((root as JsonObject)["features"] as JsonArray).map { strict.decodeFromJsonElement(AlertFeature.serializer(), it).properties }
            check(list.all { it.event.isNotBlank() }) { "a warning without a name" }
            return list
        }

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

    /** Result of a read: the data and whether it came from the offline copy. */
    data class Read<T>(val value: T, val offline: Boolean)

    private suspend fun text(path: String, preferCache: Boolean, maxAgeMs: Long = 10 * 60_000L): Read<String> = withContext(Dispatchers.IO) {
        val f = File(cacheDir, path.replace('/', '_'))
        if (preferCache && f.exists() && System.currentTimeMillis() - f.lastModified() < maxAgeMs) return@withContext Read(f.readText(), false)
        try {
            val t = fetcher(BASE + path)
            cacheDir.mkdirs()
            f.writeText(t)
            Read(t, false)
        } catch (e: Exception) {
            if (f.exists()) Read(f.readText(), true) else throw e
        }
    }

    suspend fun index(preferCache: Boolean = false) = text("index.json", preferCache).let { Read(json.decodeFromString<FeedIndex>(it.value), it.offline) }
    suspend fun dam(id: String, preferCache: Boolean = false) = text("$id.json", preferCache).let { Read(FeedCheck.parse(it.value, id), it.offline) }
    suspend fun map(id: String): RiverMap? = runCatching { json.decodeFromString<RiverMap>(text("maps/$id.json", true, 24 * 3600_000L).value) }.getOrNull()?.takeIf { it.id == id }   // never another river's map
    suspend fun weather(id: String): Weather? = runCatching { json.decodeFromString<Weather>(text("weather/$id.json", true).value) }.getOrNull()
    suspend fun waterTemp(id: String): WaterTemp? = runCatching { json.decodeFromString<WaterTemp>(text("water_temp/$id.json", true, 3600_000L).value) }.getOrNull()
    suspend fun gauge(site: String): GaugeFile? = runCatching { json.decodeFromString<GaugeFile>(text("gauges/$site.json", true).value) }.getOrNull()

    /** NWS warnings for a point. Only a complete, readable answer counts as an answer ([Alerts.current]); otherwise these
     *  are the last warnings seen that have not ended, with the time they were seen. */
    suspend fun alerts(lat: Double?, lon: Double?): Alerts = withContext(Dispatchers.IO) {
        val now = Clock.now()
        if (lat == null || lon == null) return@withContext Alerts(false, now)
        val at = String.format(java.util.Locale.US, "%.4f,%.4f", lat, lon)
        val saved = File(cacheDir, "alerts_$at.json")
        try {
            val list = warnings(alertFetcher("https://api.weather.gov/alerts/active?point=$at"))
            runCatching { cacheDir.mkdirs(); saved.writeText(json.encodeToString(SavedAlerts.serializer(), SavedAlerts(now.toEpochMilli(), list))) }
            Alerts(true, now, list)
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            val seen = runCatching { json.decodeFromString<SavedAlerts>(saved.readText()) }.getOrNull()?.takeIf { it.at <= now.toEpochMilli() + 5 * 60_000L }
                ?: return@withContext Alerts(false, now)
            // A saved warning is kept until its own end time; one without an end time, for a day.
            Alerts(false, Instant.ofEpochMilli(seen.at), seen.list.filter { (FeedCheck.time(it.ends)?.toEpochMilli() ?: (seen.at + 86_400_000L)) > now.toEpochMilli() })
        }
    }

    suspend fun jsonFile(path: String, maxAgeMs: Long = 3600_000L): kotlinx.serialization.json.JsonObject? =
        runCatching { json.parseToJsonElement(text(path, true, maxAgeMs).value) as kotlinx.serialization.json.JsonObject }.getOrNull()

    suspend fun raw(path: String, preferCache: Boolean = false): String? = runCatching { text(path, preferCache).value }.getOrNull()
}
