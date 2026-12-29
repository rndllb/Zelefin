package app.zelefin.client.plugins

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import app.zelefin.client.BuildConfig
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.URLEncoder
import java.util.Locale

enum class SubtitleProvider(val title: String) {
    OpenSubtitles("OpenSubtitles"),
    SubDL("SubDL"),
    SubSource("SubSource"),
    Subvault("Subvault"),
}

/** Keys and the Subvault switch. OpenSubtitles keeps its own sign-in. */
class SubtitleProviderStore(context: Context) {
    private val app = context.applicationContext
    private val secrets = secrets(app)
    private val flags = app.getSharedPreferences("zelefin.subtitles", Context.MODE_PRIVATE)

    fun key(provider: SubtitleProvider): String? {
        val name = when (provider) {
            SubtitleProvider.SubDL -> "subdl"
            SubtitleProvider.SubSource -> "subsource"
            else -> return null
        }
        return secrets.getString(name, null)?.trim()?.takeIf { it.isNotEmpty() }
    }

    fun saveKey(provider: SubtitleProvider, key: String) {
        val name = when (provider) {
            SubtitleProvider.SubDL -> "subdl"
            SubtitleProvider.SubSource -> "subsource"
            else -> return
        }
        secrets.edit().putString(name, key.trim()).apply()
    }

    fun removeKey(provider: SubtitleProvider) {
        val name = when (provider) {
            SubtitleProvider.SubDL -> "subdl"
            SubtitleProvider.SubSource -> "subsource"
            else -> return
        }
        secrets.edit().remove(name).apply()
    }

    /** Subvault needs no account, so it starts on. */
    var subvaultEnabled: Boolean
        get() = if (!flags.contains("subvault")) true else flags.getBoolean("subvault", true)
        set(value) { flags.edit().putBoolean("subvault", value).apply() }

    fun isReady(provider: SubtitleProvider): Boolean = when (provider) {
        SubtitleProvider.OpenSubtitles -> OpenSubtitlesAccount(app).apiKey != null
        SubtitleProvider.SubDL, SubtitleProvider.SubSource -> key(provider) != null
        SubtitleProvider.Subvault -> subvaultEnabled
    }

    fun ready(): List<SubtitleProvider> = SubtitleProvider.entries.filter(::isReady)

    private companion object {
        fun secrets(context: Context): SharedPreferences = try {
            val key = MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
            EncryptedSharedPreferences.create(
                context, "zelefin.subtitle.keys", key,
                EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
            )
        } catch (_: Exception) {
            context.getSharedPreferences("zelefin.subtitle.keys.fallback", Context.MODE_PRIVATE)
        }
    }
}

object SubtitleLanguage {
    fun subDL(code: String): String = when (code) {
        "pt" -> "PT,BR_PT"
        "zh" -> "ZH,ZH_BG"
        "nb" -> "NO"
        else -> code.uppercase(Locale.US)
    }

    fun subSource(code: String): List<String> = when (code) {
        "en" -> listOf("english")
        "es" -> listOf("spanish")
        "fr" -> listOf("french")
        "de" -> listOf("german")
        "it" -> listOf("italian")
        "pt" -> listOf("portuguese", "brazilian_portuguese")
        "nl" -> listOf("dutch")
        "sv" -> listOf("swedish")
        "nb" -> listOf("norwegian")
        "da" -> listOf("danish")
        "fi" -> listOf("finnish")
        "pl" -> listOf("polish")
        "cs" -> listOf("czech")
        "hu" -> listOf("hungarian")
        "ro" -> listOf("romanian")
        "el" -> listOf("greek")
        "tr" -> listOf("turkish")
        "ru" -> listOf("russian")
        "uk" -> listOf("ukrainian")
        "ar" -> listOf("arabic")
        "he" -> listOf("hebrew")
        "hi" -> listOf("hindi")
        "ja" -> listOf("japanese")
        "ko" -> listOf("korean")
        "zh" -> listOf("chinese_bg_code", "big_5_code")
        else -> listOf(code)
    }

    fun subvault(code: String): List<String> = when (code) {
        "pt" -> listOf("Portuguese", "Portuguese (Brazilian)")
        "zh" -> listOf("Chinese (Simplified)", "Chinese (Traditional)")
        "es" -> listOf("Spanish", "Spanish (Latin America)")
        "nb" -> listOf("Norwegian")
        else -> listOf(Locale.forLanguageTag(code).getDisplayLanguage(Locale.ENGLISH).ifEmpty { code })
    }
}

class SubtitleProviders(context: Context) {
    private val store = SubtitleProviderStore(context)

    suspend fun check(provider: SubtitleProvider, key: String) = withContext(Dispatchers.IO) {
        when (provider) {
            SubtitleProvider.SubDL -> {
                val url = "https://api.subdl.com/api/v1/me".toHttpUrl().newBuilder()
                    .addQueryParameter("api_key", key).build()
                val (status, body) = get(url.toString(), emptyMap())
                if (status == 401 || status == 403) throw IOException("SubDL didn't accept that API key.")
                if (status !in 200..299) throw IOException(message(body) ?: "SubDL answered $status.")
            }
            SubtitleProvider.SubSource -> {
                val url = "https://api.subsource.net/api/v1/movies/search".toHttpUrl().newBuilder()
                    .addQueryParameter("searchType", "text")
                    .addQueryParameter("q", "Inception")
                    .addQueryParameter("type", "movie")
                    .build()
                val (status, body) = get(url.toString(), mapOf("X-API-Key" to key))
                if (status == 401 || status == 403) throw IOException("SubSource didn't accept that API key.")
                if (status !in 200..299) throw IOException(message(body) ?: "SubSource answered $status.")
            }
            else -> Unit
        }
    }

    suspend fun search(provider: SubtitleProvider, item: MediaItem, language: String): List<RemoteSubtitle> =
        withContext(Dispatchers.IO) {
            when (provider) {
                SubtitleProvider.SubDL -> searchSubDL(item, language)
                SubtitleProvider.SubSource -> searchSubSource(item, language)
                SubtitleProvider.Subvault -> searchSubvault(item, language)
                SubtitleProvider.OpenSubtitles -> emptyList()
            }
        }

    suspend fun download(match: RemoteSubtitle, season: Int?, episode: Int?): SubtitleFile = withContext(Dispatchers.IO) {
        val parts = match.id.split("|", limit = 2)
        if (parts.size != 2) throw IOException("That subtitle can't be downloaded.")
        val data = when (parts[0]) {
            "subdl" -> downloadSubDL(parts[1])
            "subsource" -> downloadSubSource(parts[1])
            "subvault" -> downloadSubvault(parts[1])
            else -> throw IOException("That subtitle can't be downloaded.")
        }
        SubtitleArchive.subtitle(data, season, episode)
    }

    private fun searchSubDL(item: MediaItem, language: String): List<RemoteSubtitle> {
        val key = store.key(SubtitleProvider.SubDL) ?: return emptyList()
        val url = "https://api.subdl.com/api/v1/subtitles".toHttpUrl().newBuilder()
            .addQueryParameter("api_key", key)
            .addQueryParameter("languages", SubtitleLanguage.subDL(language))
            .addQueryParameter("subs_per_page", "30")
            .addQueryParameter("unpack", "1")
            .addQueryParameter("releases", "1")
            .addQueryParameter("client", "custom_integration")
        val episode = item.kind == MediaKind.Episode
        if (episode) {
            val series = item.seriesName?.takeIf { it.isNotEmpty() } ?: return emptyList()
            url.addQueryParameter("film_name", series).addQueryParameter("type", "tv")
            item.seasonIndex?.let { url.addQueryParameter("season_number", it.toString()) }
            item.episodeIndex?.let { url.addQueryParameter("episode_number", it.toString()) }
        } else {
            val imdb = imdb(item.imdbId)
            when {
                imdb != null -> url.addQueryParameter("imdb_id", imdb).addQueryParameter("type", "movie")
                item.tmdbId != null -> url.addQueryParameter("tmdb_id", item.tmdbId.toString()).addQueryParameter("type", "movie")
                else -> {
                    url.addQueryParameter("film_name", item.name).addQueryParameter("type", "movie")
                    item.year?.let { url.addQueryParameter("year", it.toString()) }
                }
            }
        }
        val (status, body) = get(url.build().toString(), emptyMap())
        if (status !in 200..299) throw IOException(message(body) ?: "SubDL answered $status.")
        return subDLMatches(body, item.seasonIndex, item.episodeIndex)
    }

    private fun searchSubSource(item: MediaItem, language: String): List<RemoteSubtitle> {
        val key = store.key(SubtitleProvider.SubSource) ?: return emptyList()
        val movieId = subSourceMovie(item, key) ?: return emptyList()
        val found = mutableListOf<RemoteSubtitle>()
        for (code in SubtitleLanguage.subSource(language)) {
            val url = "https://api.subsource.net/api/v1/subtitles".toHttpUrl().newBuilder()
                .addQueryParameter("movieId", movieId.toString())
                .addQueryParameter("language", code)
                .addQueryParameter("limit", "40")
                .addQueryParameter("sort", "popular")
                .build()
            val (status, body) = get(url.toString(), mapOf("X-API-Key" to key))
            if (status !in 200..299) throw IOException(message(body) ?: "SubSource answered $status.")
            found += subSourceMatches(body, item.seasonIndex, if (item.kind == MediaKind.Episode) item.episodeIndex else null)
        }
        return found.distinctBy { it.id }
    }

    private suspend fun searchSubvault(item: MediaItem, language: String): List<RemoteSubtitle> {
        if (item.kind != MediaKind.Episode) return emptyList()
        val series = item.seriesName?.takeIf { it.length >= 3 } ?: return emptyList()
        val season = item.seasonIndex ?: return emptyList()
        val episode = item.episodeIndex ?: return emptyList()
        val showId = subvaultShow(series, season) ?: return emptyList()
        val found = mutableListOf<RemoteSubtitle>()
        for (name in SubtitleLanguage.subvault(language)) {
            val encoded = URLEncoder.encode(name, Charsets.UTF_8.name()).replace("+", "%20")
            val url = "https://api.subvault.tv/subtitles/get/$showId/$season/$episode/$encoded"
            var (status, body) = get(url, emptyMap())
            repeat(2) {
                if (status != 423) return@repeat
                delay(2_000)
                val again = get(url, emptyMap())
                status = again.first
                body = again.second
            }
            if (status == 404) continue
            if (status == 423) throw IOException("Subvault is still updating this show. Try again in a minute.")
            if (status !in 200..299) throw IOException("Subvault answered $status.")
            found += subvaultMatches(body, season, episode)
        }
        return found.distinctBy { it.id }
    }

    private fun subSourceMovie(item: MediaItem, key: String): Int? {
        val episode = item.kind == MediaKind.Episode
        val title = if (episode) item.seriesName.orEmpty() else item.name
        if (!episode) {
            imdb(item.imdbId)?.let { id ->
                val url = "https://api.subsource.net/api/v1/movies/search".toHttpUrl().newBuilder()
                    .addQueryParameter("searchType", "imdb")
                    .addQueryParameter("imdb", id)
                    .build()
                pickMovie(url.toString(), key, title, null, false)?.let { return it }
            }
        }
        if (title.isEmpty()) return null
        val url = "https://api.subsource.net/api/v1/movies/search".toHttpUrl().newBuilder()
            .addQueryParameter("searchType", "text")
            .addQueryParameter("q", title)
            .addQueryParameter("type", if (episode) "series" else "movie")
        if (episode) item.seasonIndex?.let { url.addQueryParameter("season", it.toString()) }
        if (!episode) item.year?.let { url.addQueryParameter("year", it.toString()) }
        return pickMovie(url.build().toString(), key, title, if (episode) item.seasonIndex else null, episode)
    }

    private fun pickMovie(url: String, key: String, title: String, season: Int?, series: Boolean): Int? {
        val (status, body) = get(url, mapOf("X-API-Key" to key))
        if (status !in 200..299) throw IOException(message(body) ?: "SubSource answered $status.")
        val rows = JSONObject(body).optJSONArray("data") ?: return null
        val wanted = title.lowercase(Locale.US)
        var best: Pair<Int, Int>? = null
        for (index in 0 until rows.length()) {
            val row = rows.optJSONObject(index) ?: continue
            val id = row.optInt("movieId", 0).takeIf { it != 0 } ?: continue
            if (season != null && row.has("season") && !row.isNull("season") && row.optInt("season") != season) continue
            val name = row.optString("title").lowercase(Locale.US)
            val alternate = row.optString("alternateTitle").lowercase(Locale.US)
            val score = when {
                name == wanted || alternate == wanted -> 2
                name.contains(wanted) || wanted.contains(name) -> 1
                else -> 0
            }
            if (series && score == 0) continue
            if (best == null || score > best.second) best = id to score
        }
        return best?.first
    }

    private fun subvaultShow(series: String, season: Int): String? {
        val encoded = URLEncoder.encode(series, Charsets.UTF_8.name()).replace("+", "%20")
        val (status, body) = get("https://api.subvault.tv/shows/search/$encoded", emptyMap())
        if (status == 404) return null
        if (status !in 200..299) throw IOException("Subvault answered $status.")
        val shows = JSONObject(body).optJSONArray("shows") ?: return null
        val wanted = series.lowercase(Locale.US)
        var best: Pair<String, Int>? = null
        for (index in 0 until shows.length()) {
            val show = shows.optJSONObject(index) ?: continue
            val id = show.optString("id").takeIf { it.isNotEmpty() } ?: continue
            val name = show.optString("name").lowercase(Locale.US)
            val seasons = show.optJSONArray("seasons")
            if (seasons != null && seasons.length() > 0) {
                val listed = (0 until seasons.length()).map { seasons.optInt(it) }
                if (season !in listed) continue
            }
            val score = when {
                name == wanted -> 3
                name.startsWith(wanted) || wanted.startsWith(name) -> 1
                else -> 0
            }
            if (score == 0) continue
            if (best == null || score > best.second) best = id to score
        }
        return best?.first
    }

    private fun downloadSubDL(path: String): ByteArray {
        if (!path.startsWith("/subtitle/")) throw IOException("That subtitle can't be downloaded.")
        val headers = store.key(SubtitleProvider.SubDL)?.let { mapOf("x-api-key" to it) }.orEmpty()
        val (status, bytes) = getBytes("https://dl.subdl.com$path", headers)
        if (status != 200 || bytes.isEmpty()) throw IOException("SubDL didn't send the file. Try again.")
        return bytes
    }

    private fun downloadSubSource(id: String): ByteArray {
        val key = store.key(SubtitleProvider.SubSource) ?: throw IOException("Add a SubSource key to download.")
        if (id.toIntOrNull() == null) throw IOException("That subtitle can't be downloaded.")
        val (status, bytes) = getBytes("https://api.subsource.net/api/v1/subtitles/$id/download", mapOf("X-API-Key" to key))
        if (status != 200 || bytes.isEmpty()) throw IOException("SubSource didn't send the file. Try again.")
        return bytes
    }

    private fun downloadSubvault(path: String): ByteArray {
        if (!path.startsWith("/subtitles/download/")) throw IOException("That subtitle can't be downloaded.")
        val (status, bytes) = getBytes("https://api.subvault.tv$path", emptyMap())
        if (status != 200 || bytes.isEmpty()) throw IOException("Subvault didn't send the file. Try again.")
        return bytes
    }

    companion object {
        private val http = OkHttpClient()

        fun subDLMatches(body: String, season: Int?, episode: Int?): List<RemoteSubtitle> {
            val root = JSONObject(body)
            if (root.has("status") && !root.optBoolean("status", true)) {
                throw IOException(root.optString("error").ifEmpty { root.optString("message") }.ifEmpty { "SubDL didn't return subtitles." })
            }
            val rows = root.optJSONArray("subtitles") ?: return emptyList()
            val matches = mutableListOf<RemoteSubtitle>()
            for (index in 0 until rows.length()) {
                val row = rows.optJSONObject(index) ?: continue
                val unpacked = row.optJSONArray("unpack_files") ?: JSONArray()
                val episodeFiles = (0 until unpacked.length()).mapNotNull { unpacked.optJSONObject(it) }.filter { file ->
                    if (episode == null) return@filter true
                    val fileSeason = file.optIntOrNull("season")
                    val number = file.optIntOrNull("episode")
                    (season == null || fileSeason == null || fileSeason == season) && (number == null || number == episode)
                }
                if (episodeFiles.isNotEmpty()) {
                    for (file in episodeFiles) {
                        val path = file.optString("url")
                        if (!path.startsWith("/subtitle/")) continue
                        val title = file.text("release_name") ?: file.text("name") ?: row.text("release_name") ?: "Subtitle"
                        matches += remote("subdl|$path", title, "SubDL", file.optBoolean("hi") || row.optBoolean("hi"), 0)
                    }
                    continue
                }
                if (row.optBoolean("full_season") && episode != null) continue
                val rowSeason = row.optIntOrNull("season")
                val rowEpisode = row.optIntOrNull("episode")
                if (season != null && rowSeason != null && rowSeason != season) continue
                if (episode != null && rowEpisode != null && rowEpisode != episode && !row.optBoolean("full_season")) continue
                val path = row.optString("url")
                if (!path.startsWith("/subtitle/")) continue
                matches += remote("subdl|$path", row.text("release_name") ?: row.text("name") ?: "Subtitle", "SubDL", row.optBoolean("hi"), 0)
            }
            return matches
        }

        fun subSourceMatches(body: String, season: Int?, episode: Int?): List<RemoteSubtitle> {
            val rows = JSONObject(body).optJSONArray("data") ?: return emptyList()
            return (0 until rows.length()).mapNotNull { index ->
                val row = rows.optJSONObject(index) ?: return@mapNotNull null
                val id = row.optInt("subtitleId", 0).takeIf { it != 0 } ?: return@mapNotNull null
                val releases = row.optJSONArray("releaseInfo").strings()
                val names = releases + fileNames(row.opt("files"))
                if (episode != null && !fits(names, season, episode)) return@mapNotNull null
                val downloads = row.optInt("downloads")
                remote(
                    "subsource|$id",
                    releases.firstOrNull() ?: names.firstOrNull() ?: "Subtitle",
                    "SubSource",
                    row.optBoolean("hearingImpaired"),
                    downloads,
                    forced = row.optBoolean("foreignParts"),
                )
            }
        }

        fun subvaultMatches(body: String, season: Int, episode: Int): List<RemoteSubtitle> {
            val root = JSONObject(body)
            root.optJSONObject("episode")?.let { info ->
                val title = info.optString("title").trim().lowercase(Locale.US)
                if (title in setOf("", "n/a", "na", "unknown", "tbd", "tba", "-")) return emptyList()
                if (info.has("season") && info.optInt("season") != season) return emptyList()
                if (info.has("number") && info.optInt("number") != episode) return emptyList()
            }
            val rows = root.optJSONArray("matchingSubtitles") ?: return emptyList()
            return (0 until rows.length()).mapNotNull { index ->
                val row = rows.optJSONObject(index) ?: return@mapNotNull null
                if (row.has("completed") && !row.optBoolean("completed")) return@mapNotNull null
                val uri = row.optString("downloadUri")
                if (!uri.startsWith("/subtitles/download/")) return@mapNotNull null
                val title = listOf(row.text("release"), row.text("version"), row.optJSONArray("qualities").strings().joinToString(" "))
                    .filterNotNull().filter { it.isNotEmpty() }.joinToString(" ")
                val source = row.text("source")
                remote(
                    "subvault|$uri",
                    title.ifEmpty { "Subtitle" },
                    listOfNotNull("Subvault", source).joinToString(" · "),
                    row.optBoolean("hearingImpaired"),
                    row.optInt("downloadCount"),
                )
            }
        }

        fun fits(names: List<String>, season: Int?, episode: Int): Boolean {
            val markers = names.flatMap { name ->
                Regex("""(?:s(\d{1,2})e(\d{1,3})|(\d{1,2})x(\d{1,3}))""", RegexOption.IGNORE_CASE).findAll(name).map { match ->
                    val seasonText = match.groupValues[1].ifEmpty { match.groupValues[3] }
                    val episodeText = match.groupValues[2].ifEmpty { match.groupValues[4] }
                    seasonText.toInt() to episodeText.toInt()
                }.toList()
            }
            if (markers.isEmpty()) return true
            return markers.any { (foundSeason, foundEpisode) ->
                foundEpisode == episode && (season == null || foundSeason == season)
            }
        }

        private fun remote(
            id: String,
            title: String,
            provider: String,
            hearingImpaired: Boolean,
            downloads: Int,
            forced: Boolean = false,
        ) = RemoteSubtitle(
            id = id,
            name = title,
            providerName = provider,
            language = null,
            format = null,
            author = null,
            comment = null,
            dateCreated = null,
            communityRating = null,
            frameRate = null,
            downloadCount = downloads,
            isHashMatch = false,
            isAiTranslated = false,
            isMachineTranslated = false,
            isForced = forced,
            isHearingImpaired = hearingImpaired,
        )

        private fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
            val (status, bytes) = getBytes(url, headers)
            return status to bytes.decodeToString()
        }

        private fun getBytes(url: String, headers: Map<String, String>): Pair<Int, ByteArray> {
            val request = Request.Builder().url(url)
                .header("User-Agent", "Zelefin v${BuildConfig.VERSION_NAME}")
                .header("Accept", "application/json")
                .apply { headers.forEach { (name, value) -> header(name, value) } }
                .build()
            return http.newCall(request).execute().use { response ->
                response.code to (response.body?.bytes() ?: ByteArray(0))
            }
        }

        private fun message(body: String): String? =
            runCatching { JSONObject(body).optString("message").ifEmpty { JSONObject(body).optString("error") } }
                .getOrNull()?.takeIf { it.isNotEmpty() }

        private fun imdb(raw: String?): String? {
            val digits = raw?.filter(Char::isDigit).orEmpty()
            return digits.takeIf { it.isNotEmpty() }?.let { "tt$it" }
        }

        private fun JSONObject.text(key: String): String? =
            optString(key).trim().takeIf { it.isNotEmpty() && it != "null" }

        private fun JSONObject.optIntOrNull(key: String): Int? =
            if (!has(key) || isNull(key)) null else optInt(key)

        private fun JSONArray?.strings(): List<String> {
            if (this == null) return emptyList()
            return (0 until length()).mapNotNull { optString(it).takeIf { value -> value.isNotEmpty() && value != "null" } }
        }

        private fun fileNames(value: Any?): List<String> = when (value) {
            is JSONArray -> (0 until value.length()).mapNotNull { index ->
                value.optString(index).takeIf { it.isNotEmpty() && it != "null" }
                    ?: value.optJSONObject(index)?.text("name")
                    ?: value.optJSONObject(index)?.text("fileName")
            }
            else -> emptyList()
        }
    }
}
