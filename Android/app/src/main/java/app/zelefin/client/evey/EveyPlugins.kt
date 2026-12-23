package app.zelefin.client.evey

import app.zelefin.core.LenientJson
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.objects
import app.zelefin.core.str
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

// Evey's official plugins draw only inside its web page, so the app has its own screens for them
// (iOS `EveyPlugins`). Each screen appears only while its plugin is installed.

data class EveyPlugins(
    val weatherId: String? = null,
    val librarianId: String? = null,
    val switcherId: String? = null,
    val isAdmin: Boolean = false,
)

/** A number Evey may send as text. */
private fun JsonObject.number(name: String): Long =
    (this[name] as? JsonPrimitive)?.contentOrNull?.let { it.toLongOrNull() ?: it.toDoubleOrNull()?.toLong() } ?: 0L

private fun strings(values: List<String>) = JsonArray(values.map { JsonPrimitive(it) })

suspend fun EveyLibrary.installedPlugins(): EveyPlugins {
    val list = runCatching { api.get("/api/v1/plugins").objects("plugins") }.getOrDefault(emptyList())
    fun id(name: String) = list.firstOrNull { it.str("name")?.lowercase() == name }?.str("id")
    val librarian = id("librarian")
    val switcher = id("switcher")
    val admin = (librarian != null || switcher != null) && runCatching { api.get("/api/v1/users/me").bool("isAdmin") == true }.getOrDefault(false)
    return EveyPlugins(id("weather"), librarian, switcher, admin)
}

/** What a plugin may read on this user's behalf, such as file paths for an administrator. */
private suspend fun EveyLibrary.pluginToken(id: String): String =
    api.post("/api/v1/plugins/$id/token").str("token") ?: throw ZelefinException.server("Evey didn't let the app act for this plugin.")

// MARK: Weather

data class EveyPlace(
    val city: String,
    val latitude: Double? = null,
    val longitude: Double? = null,
    val fahrenheit: Boolean = false,
    /** Set when a city is picked from the search; null leaves what the server has. */
    val region: String? = null,
    val country: String? = null,
)

data class EveyCity(val name: String, val latitude: Double, val longitude: Double, val admin1: String, val country: String) {
    val region: String get() = listOf(admin1, country).filter { it.isNotEmpty() }.joinToString(", ")
}

data class EveyForecast(val city: String, val temperature: Double, val code: Int, val isDay: Boolean, val fahrenheit: Boolean) {
    val condition: String
        get() = when (code) {
            0 -> "Clear"
            1, 2 -> "Partly cloudy"
            3 -> "Cloudy"
            45, 48 -> "Fog"
            in 51..57 -> "Drizzle"
            in 61..67, in 80..82 -> "Rain"
            in 71..77, 85, 86 -> "Snow"
            in 95..99 -> "Thunderstorm"
            else -> "Weather"
        }
}

/**
 * Open-Meteo, the service the Weather plugin itself uses. Its own client: the server client adds
 * gateway secrets, which must not leave for another host.
 */
object EveyWeatherService {
    private val client = OkHttpClient.Builder().callTimeout(15, TimeUnit.SECONDS).build()

    private suspend fun get(base: String, query: Map<String, String>): JsonObject = withContext(Dispatchers.IO) {
        val url = base.toHttpUrl().newBuilder().apply { query.forEach { (name, value) -> addQueryParameter(name, value) } }.build()
        client.newCall(Request.Builder().url(url).build()).execute().use { response ->
            LenientJson.objectOrNull(response.body?.string().orEmpty()) ?: throw ZelefinException.server("The weather service didn't answer.")
        }
    }

    suspend fun cities(name: String): List<EveyCity> =
        get("https://geocoding-api.open-meteo.com/v1/search", mapOf("name" to name, "count" to "8")).objects("results").mapNotNull { raw ->
            val latitude = raw.str("latitude")?.toDoubleOrNull() ?: (raw["latitude"] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()
            val longitude = (raw["longitude"] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()
            val city = raw.str("name")
            if (latitude == null || longitude == null || city == null) return@mapNotNull null
            EveyCity(city, latitude, longitude, raw.str("admin1").orEmpty(), raw.str("country").orEmpty())
        }

    suspend fun forecast(place: EveyPlace): EveyForecast {
        var city = place.city
        var latitude = place.latitude
        var longitude = place.longitude
        if (latitude == null || longitude == null) {
            val match = cities(place.city).firstOrNull() ?: throw ZelefinException.server("No city called ${place.city}.")
            city = match.name
            latitude = match.latitude
            longitude = match.longitude
        }
        val query = buildMap {
            put("latitude", "$latitude")
            put("longitude", "$longitude")
            put("current_weather", "true")
            put("timezone", "auto")
            if (place.fahrenheit) put("temperature_unit", "fahrenheit")
        }
        val current = get("https://api.open-meteo.com/v1/forecast", query)["current_weather"] as? JsonObject
            ?: throw ZelefinException.server("The weather service didn't answer.")
        fun value(name: String) = (current[name] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull() ?: 0.0
        return EveyForecast(city, value("temperature"), value("weathercode").toInt(), value("is_day") == 1.0, place.fahrenheit)
    }
}

/** The profile's own city if it picked one, otherwise the server's default. */
suspend fun EveyLibrary.weatherPlace(pluginId: String): EveyPlace {
    val token = pluginToken(pluginId)
    suspend fun pref(key: String): String? = runCatching {
        api.plugin("GET", "/api/v1/plugin-prefs/$key", token).json().str("value")?.trim()?.takeIf { it.isNotEmpty() }
    }.getOrNull()
    val config = runCatching { api.get("/api/v1/plugins/$pluginId/config")["values"] as? JsonObject }.getOrNull()
    fun setting(key: String) = (config?.get(key) as? JsonPrimitive)?.contentOrNull
    val fahrenheit = (pref("residence.units") ?: setting("units")) == "fahrenheit"
    val city = pref("residence.city")
    return if (city != null) {
        EveyPlace(city, pref("residence.lat")?.toDoubleOrNull(), pref("residence.lon")?.toDoubleOrNull(), fahrenheit)
    } else {
        EveyPlace(setting("city") ?: "Paris", setting("lat")?.toDoubleOrNull(), setting("lon")?.toDoubleOrNull(), fahrenheit)
    }
}

/** Saved where the web page keeps it, so both show the same city. */
suspend fun EveyLibrary.saveWeatherPlace(place: EveyPlace, pluginId: String) {
    val token = pluginToken(pluginId)
    listOfNotNull(
        "residence.units" to if (place.fahrenheit) "fahrenheit" else "celsius",
        "residence.city" to place.city,
        "residence.lat" to (place.latitude?.toString() ?: ""),
        "residence.lon" to (place.longitude?.toString() ?: ""),
        // The plugin's own screens name these beside the city (Weather 1.2.0).
        place.region?.let { "residence.region" to it },
        place.country?.let { "residence.country" to it },
    ).forEach { (key, value) ->
        api.plugin("PUT", "/api/v1/plugin-prefs/$key", token, json = buildJsonObject { put("value", value) }.toString())
    }
}

// MARK: Listing

/** A film or series as a plugin sees it. File details reach only an administrator's Librarian. */
data class EveyPublicItem(
    val id: String,
    val type: String,
    val title: String,
    val year: Int,
    val filePath: String,
    val fileSize: Long,
    val height: Long,
    val codec: String,
    val hdr: String,
    val bitDepth: Long,
    val bitrate: Long,
    val durationMs: Long,
    val folder: String,
    val episodes: Long,
    val folderSize: Long,
) {
    val isSeries: Boolean get() = type == "MEDIA_ITEM_TYPE_SERIES"
}

private fun publicItem(raw: JsonObject): EveyPublicItem? {
    val quality = raw["quality"] as? JsonObject ?: JsonObject(emptyMap())
    val series = raw["series"] as? JsonObject ?: JsonObject(emptyMap())
    return EveyPublicItem(
        id = raw.str("id") ?: return null,
        type = raw.str("type").orEmpty(),
        title = raw.str("title").orEmpty(),
        year = raw.number("year").toInt(),
        filePath = raw.str("filePath").orEmpty(),
        fileSize = raw.number("fileSize"),
        height = quality.number("height"),
        codec = quality.str("videoCodec").orEmpty(),
        hdr = quality.str("hdrType").orEmpty(),
        bitDepth = quality.number("bitDepth"),
        bitrate = quality.number("bitrate"),
        durationMs = quality.number("durationMs"),
        folder = series.str("folder").orEmpty(),
        episodes = series.number("episodes"),
        folderSize = series.number("size"),
    )
}

/** Every film and series, a page at a time. */
suspend fun EveyLibrary.publicItems(token: String? = null): List<EveyPublicItem> {
    val all = mutableListOf<EveyPublicItem>()
    for (type in listOf("MEDIA_ITEM_TYPE_MOVIE", "MEDIA_ITEM_TYPE_SERIES")) {
        for (page in 1..200) {
            val query = listOf("type" to type, "pagination.page" to "$page", "pagination.pageSize" to "500")
            val answer = if (token != null) api.plugin("GET", "/api/v1/public/media", token, query).json() else api.get("/api/v1/public/media", query)
            val items = answer.objects("items")
            all += items.mapNotNull(::publicItem)
            if (items.size < 500) break
        }
    }
    return all
}

fun EveyLibrary.mediaItem(item: EveyPublicItem): MediaItem = MediaItem(
    id = item.id,
    name = item.title,
    kind = if (item.isSeries) MediaKind.Series else MediaKind.Movie,
    year = item.year.takeIf { it > 0 },
    posterUrl = api.url("/api/v1/media/${item.id}/artwork/poster", listOf("w" to "400")),
)

// MARK: Cleanup (the Librarian plugin's pages)

data class EveyMissingFilm(val title: String, val year: String, val tmdbId: Long, val requested: Boolean)

data class EveySagaGap(val name: String, val missing: List<EveyMissingFilm>)

data class EveySeriesGap(val title: String, val summary: String)

data class EveyGaps(val sagas: List<EveySagaGap>, val series: List<EveySeriesGap>)

/** What was set aside, which the plugin keeps as a list in its own preferences. */
suspend fun EveyLibrary.dismissedFindings(pluginId: String): Set<String> {
    val token = pluginToken(pluginId)
    // No preference yet answers with an error: nothing has been set aside.
    val text = runCatching { api.plugin("GET", "/api/v1/plugin-prefs/dismissed", token).json().str("value") }.getOrNull()
    val list = text?.let { runCatching { kotlinx.serialization.json.Json.parseToJsonElement(it) as? JsonArray }.getOrNull() }
    return list?.mapNotNull { (it as? JsonPrimitive)?.content }?.toSet().orEmpty()
}

suspend fun EveyLibrary.saveDismissed(keys: Set<String>, pluginId: String) {
    val value = JsonArray(keys.sorted().map { JsonPrimitive(it) }).toString()
    api.plugin("PUT", "/api/v1/plugin-prefs/dismissed", pluginToken(pluginId), json = buildJsonObject { put("value", value) }.toString())
}

suspend fun EveyLibrary.catalogGaps(pluginId: String): EveyGaps {
    val raw = api.plugin("GET", "/api/v1/public/catalog-gaps", pluginToken(pluginId)).json()
    val sagas = raw.objects("sagas").map { saga ->
        EveySagaGap(
            saga.str("name") ?: "Saga",
            saga.objects("missing").map { film ->
                val status = film.str("requestStatus")
                EveyMissingFilm(
                    film.str("title") ?: "Film",
                    film.str("releaseDate").orEmpty().take(4),
                    film.number("tmdbId"),
                    requested = status != null && status != "none",
                )
            },
        )
    }
    val series = raw.objects("series").map { entry ->
        val summary = entry.objects("seasons").joinToString(" · ") { season ->
            val number = season.number("season")
            if (season.bool("whole") == true) {
                "Season $number"
            } else {
                "S$number: " + season.objects("episodes").joinToString(", ") { it.number("episode").toString() }
            }
        }
        EveySeriesGap(entry.str("title") ?: "Series", summary)
    }
    return EveyGaps(sagas, series)
}

/** Evey answers OK even when some files failed; say so. */
private fun check(reply: EveyApi.Reply) {
    val failed = reply.json().objects("failed")
    if (failed.isNotEmpty()) throw ZelefinException.server("${failed.size} couldn't be done. ${failed.first().str("message").orEmpty()}")
}

private suspend fun EveyLibrary.change(path: String, body: JsonObject) = check(api.expect(api.send("POST", path, json = body.toString())))

suspend fun EveyLibrary.requestMissingFilm(tmdbId: Long) = change(
    "/api/v1/admin/media-requests/missing",
    buildJsonObject {
        put(
            "items",
            JsonArray(
                listOf(
                    buildJsonObject {
                        put("mediaType", "movie")
                        put("tmdbId", tmdbId)
                    },
                ),
            ),
        )
    },
)

data class EveyDuplicateGroup(val title: String, val entries: List<EveyPublicItem>) {
    val id: String get() = entries.joinToString("|") { it.id }
    val isSeries: Boolean get() = entries.first().isSeries

    /** Names the group by its copies, as the plugin does: a new copy brings it back. */
    val dismissalKey: String get() = "dup:" + entries.map { it.id }.sorted().joinToString(",")

    /** Films: the copy to keep (the chosen one, else the best) and the spare files. */
    fun plan(chosen: String?): Pair<EveyPublicItem, List<EveyPublicItem>>? {
        val files = entries.filter { it.filePath.isNotEmpty() }
        if (isSeries || files.size < 2) return null
        val keep = files.firstOrNull { it.id == chosen }
            ?: files.maxWith(compareBy<EveyPublicItem>({ it.height }, { it.hdr.isNotEmpty() }, { it.bitDepth }, { it.bitrate }, { it.fileSize }))
        return keep to files.filter { it.id != keep.id }
    }
}

/** The Librarian plugin's rules for telling copies apart from films that only share a name. */
object EveyDuplicates {
    private val noise = (
        "2160p 1080p 1080i 720p 576p 480p 4k uhd hd sd fhd bluray bdrip brrip bdremux remux web webrip webdl dl hdtv " +
            "dvdrip dvd dvdscr hdrip x264 x265 h264 h265 hevc avc xvid divx mpeg4 aac ac3 eac3 dts dtshd truehd atmos mp3 " +
            "flac hdr hdr10 dv dolby vision 10bit 8bit multi vff vfq vf vo vostfr truefrench french english subfrench " +
            "proper repack internal limited mkv avi mp4 m4v ts"
        ).split(" ").toSet()

    private val editions = mapOf(
        "3d" to "3d", "imax" to "imax", "extended" to "extended", "unrated" to "unrated", "uncut" to "uncut",
        "remastered" to "remastered", "theatrical" to "theatrical", "directors" to "directors", "director" to "directors",
    )

    private fun normal(text: String): String = java.text.Normalizer.normalize(text.lowercase(), java.text.Normalizer.Form.NFD)
        .replace(Regex("\\p{Mn}+"), "")
        .replace(Regex("[^a-z0-9]+"), " ")
        .replace(Regex("^(le|la|les|l|the|a|an|un|une|der|die|das) "), "")
        .trim()

    private fun words(path: String): Pair<Set<String>, String> {
        val name = path.split('/', '\\').last().replace(Regex("\\.[A-Za-z0-9]{2,4}$"), "")
        val words = mutableSetOf<String>()
        val found = mutableListOf<String>()
        normal(name).split(" ").forEach { word ->
            if (word.isEmpty() || word in noise || Regex("(19|20)\\d\\d").matches(word)) return@forEach
            editions[word]?.let(found::add) ?: words.add(word)
        }
        return words to found.sorted().joinToString("+")
    }

    private fun sameWork(a: EveyPublicItem, b: EveyPublicItem): Boolean {
        if (a.filePath.isNotEmpty() && b.filePath.isNotEmpty()) {
            val (one, oneEdition) = words(a.filePath)
            val (two, twoEdition) = words(b.filePath)
            if (oneEdition != twoEdition) return false
            if (!two.containsAll(one) && !one.containsAll(two)) return false
        }
        if (a.durationMs > 0 && b.durationMs > 0) {
            val longest = maxOf(a.durationMs, b.durationMs).toDouble()
            if (kotlin.math.abs(a.durationMs - b.durationMs) / longest > 0.08) return false
        }
        return true
    }

    fun find(items: List<EveyPublicItem>): List<EveyDuplicateGroup> = items
        .filter { it.title.isNotEmpty() }
        .groupBy { "${it.type}:${normal(it.title)}:${it.year}" }
        .values
        .flatMap { sameTitle ->
            val clusters = mutableListOf<MutableList<EveyPublicItem>>()
            sameTitle.forEach { item ->
                clusters.firstOrNull { members -> members.any { sameWork(item, it) } }?.add(item) ?: clusters.add(mutableListOf(item))
            }
            clusters.filter { it.size > 1 }.map { EveyDuplicateGroup(it.first().title, it) }
        }
}

suspend fun EveyLibrary.duplicates(pluginId: String): List<EveyDuplicateGroup> =
    EveyDuplicates.find(publicItems(pluginToken(pluginId)))

/** Moves spare copies to the library trash, noting which copy was kept. */
suspend fun EveyLibrary.trashCopies(spares: List<String>, kept: String) = change(
    "/api/v1/admin/media/trash",
    buildJsonObject {
        put("ids", strings(spares))
        put("reason", "duplicate")
        put(
            "kept",
            JsonArray(
                spares.map { spare ->
                    buildJsonObject {
                        put("id", spare)
                        put("keptId", kept)
                    }
                },
            ),
        )
    },
)

private fun mergeBody(source: String, target: String) = buildJsonObject {
    put("sourceId", source)
    put("targetId", target)
}

/** How many files a merge would move, as Evey works it out before anything happens. */
suspend fun EveyLibrary.previewMerge(source: String, target: String): Int {
    val raw = api.post("/api/v1/admin/media/series/merge/preview", mergeBody(source, target))
    val state = raw.str("state")
    val movable = raw.objects("moves").count { it.str("state") == "ok" }
    if (state != "ok" || movable == 0) throw ZelefinException.server("Evey can't merge these (${state ?: "no reason given"}).")
    return movable
}

suspend fun EveyLibrary.mergeSeries(source: String, target: String) = change("/api/v1/admin/media/series/merge", mergeBody(source, target))

data class EveyTrashedFile(val trashedPath: String, val originalPath: String, val name: String, val size: Long, val why: String)

suspend fun EveyLibrary.trashedFiles(): List<EveyTrashedFile> = api.get("/api/v1/admin/media/trash").objects("items").mapNotNull { raw ->
    val path = raw.str("trashedPath") ?: return@mapNotNull null
    val original = raw.str("originalPath").orEmpty()
    val series = raw.str("seriesTitle").orEmpty()
    val name = when {
        series.isNotEmpty() -> "$series S${raw.number("season")}E${raw.number("episode")}"
        else -> raw.str("title")?.takeIf { it.isNotEmpty() } ?: original.substringAfterLast('/')
    }
    val cause = when (raw.str("reason")) {
        "duplicate" -> "Duplicate"
        "duplicate_episode" -> "Duplicate episode"
        "manual" -> "Removed by hand"
        else -> null
    }
    val by = raw.str("trashedBy")?.takeIf { it.isNotEmpty() }?.let { "by $it" }
    EveyTrashedFile(path, original, name, raw.number("size"), listOfNotNull(cause, by).joinToString(" "))
}

suspend fun EveyLibrary.restoreTrashed(paths: List<String>) =
    change("/api/v1/admin/media/trash/restore-batch", buildJsonObject { put("trashedPaths", strings(paths)) })

/** Deletes for good. */
suspend fun EveyLibrary.purgeTrashed(paths: List<String>) =
    change("/api/v1/admin/media/trash/purge", buildJsonObject { put("trashedPaths", strings(paths)) })
