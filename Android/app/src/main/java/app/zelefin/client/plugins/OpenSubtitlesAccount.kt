package app.zelefin.client.plugins

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import app.zelefin.client.BuildConfig
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.io.IOException

/** The person's own OpenSubtitles.com account, used from this device. Separate from the server plugin. */
class OpenSubtitlesAccount(context: Context) {
    private val prefs = prefs(context.applicationContext)

    val apiKey: String? get() = BuildConfig.OPENSUBTITLES_API_KEY.ifEmpty { prefs.getString("key", null) }
    val userName: String? get() = prefs.getString("user", null)
    val isSignedIn: Boolean get() = prefs.getString("token", null) != null

    /** Returns how many downloads a day the account allows. */
    suspend fun signIn(user: String, password: String, key: String = ""): Int? = withContext(Dispatchers.IO) {
        if (key.isNotEmpty()) prefs.edit().putString("key", key).apply()
        prefs.edit().remove("token").remove("host").apply()
        val answer = JSONObject(send("login", body = JSONObject().put("username", user).put("password", password)))
        val edit = prefs.edit().putString("user", user).putString("password", password).putString("token", answer.getString("token"))
        answer.optString("base_url").takeIf { it.endsWith("opensubtitles.com") }?.let { edit.putString("host", it) }
        edit.apply()
        answer.optJSONObject("user")?.optInt("allowed_downloads", -1)?.takeIf { it >= 0 }
    }

    suspend fun signOut() = withContext(Dispatchers.IO) {
        if (isSignedIn) runCatching { send("logout", method = "DELETE") }
        prefs.edit().remove("user").remove("password").remove("token").remove("host").apply()
    }

    suspend fun search(
        item: MediaItem,
        language: String,
        movieHash: String? = null,
        fileName: String? = null,
    ): List<RemoteSubtitle> = withContext(Dispatchers.IO) {
        val query = sortedMapOf(
            "languages" to when (language) {
                "pt" -> "pt-br,pt-pt"
                "zh" -> "zh-cn,zh-tw"
                "nb" -> "no"
                else -> language
            },
        )
        val imdb = item.imdbId?.filter(Char::isDigit)?.toIntOrNull()
        if (item.kind == MediaKind.Episode && item.seriesName != null && item.seasonIndex != null && item.episodeIndex != null) {
            query["query"] = item.seriesName
            query["season_number"] = item.seasonIndex.toString()
            query["episode_number"] = item.episodeIndex.toString()
        } else if (imdb != null) {
            query["imdb_id"] = imdb.toString()
        } else if (item.tmdbId != null) {
            query["tmdb_id"] = item.tmdbId.toString()
        } else {
            query["query"] = item.name
        }
        // Hash matches come back marked. The list is sorted again so the closest release stays on top.
        if (movieHash != null && movieHash.length == 16) query["moviehash"] = movieHash
        val rows = JSONObject(send("subtitles", method = "GET", query = query)).getJSONArray("data")
        List(rows.length()) { rows.getJSONObject(it).getJSONObject("attributes") }.mapNotNull { info ->
            val file = info.optJSONArray("files")?.optJSONObject(0) ?: return@mapNotNull null
            val title = listOf(info.optString("release"), file.optString("file_name"))
                .firstOrNull { it.isNotEmpty() && it != "null" } ?: "Subtitle"
            RemoteSubtitle(
                id = file.getInt("file_id").toString(),
                name = title,
                providerName = null,
                language = null,
                format = null,
                author = null,
                comment = null,
                dateCreated = null,
                communityRating = null,
                frameRate = null,
                downloadCount = info.optInt("download_count"),
                isHashMatch = info.optBoolean("moviehash_match"),
                isAiTranslated = info.optBoolean("ai_translated"),
                isMachineTranslated = info.optBoolean("machine_translated"),
                isForced = info.optBoolean("foreign_parts_only"),
                isHearingImpaired = info.optBoolean("hearing_impaired"),
            )
        }.let { OpenSubtitlesMatch.ranked(it, fileName) }
    }

    /** The subtitle file itself, as SRT. Counts against the account's daily downloads. */
    suspend fun download(fileId: String): ByteArray = withContext(Dispatchers.IO) {
        val answer = send("download", body = JSONObject().put("file_id", fileId.toInt()).put("sub_format", "srt"))
        http.newCall(Request.Builder().url(JSONObject(answer).getString("link")).build()).execute().use { response ->
            if (!response.isSuccessful) throw IOException("OpenSubtitles didn't send the file. Try again.")
            response.body!!.bytes()
        }
    }

    private fun send(
        path: String,
        method: String = "POST",
        query: Map<String, String> = emptyMap(),
        body: JSONObject? = null,
        mayRetry: Boolean = true,
    ): String {
        val key = apiKey ?: throw IOException("This build has no OpenSubtitles API key. Add one when signing in.")
        val url = HttpUrl.Builder().scheme("https").host(prefs.getString("host", null) ?: "api.opensubtitles.com")
            .addPathSegments("api/v1/$path")
            // The API redirects unless parameters are lowercase and in alphabetical order.
            .apply { query.toSortedMap().forEach { (name, value) -> addQueryParameter(name, value.lowercase()) } }
            .build()
        val content = body?.toString()?.toRequestBody("application/json".toMediaType())
            ?: if (method == "POST") "".toRequestBody() else null
        val request = Request.Builder().url(url).method(method, content)
            .header("Api-Key", key)
            .header("User-Agent", "Zelefin v${BuildConfig.VERSION_NAME}")
            .header("Accept", "application/json")
            .apply { prefs.getString("token", null)?.let { header("Authorization", "Bearer $it") } }
            .build()
        val (status, text) = http.newCall(request).execute().use { it.code to it.body?.string().orEmpty() }
        if (status in 200..299) return text
        // Sign-ins last a day; get a new one with the saved password, once.
        val user = userName
        val password = prefs.getString("password", null)
        if (status == 401 && mayRetry && path != "login" && path != "logout" && user != null && password != null) {
            prefs.edit().remove("token").remove("host").apply()
            val answer = JSONObject(send("login", body = JSONObject().put("username", user).put("password", password), mayRetry = false))
            prefs.edit().putString("token", answer.getString("token")).apply()
            return send(path, method, query, body, mayRetry = false)
        }
        val message = runCatching { JSONObject(text).optString("message") }.getOrNull()
        if (status == 403 && message == "You cannot consume this service") {
            throw IOException("OpenSubtitles didn't accept the API key. Check that you copied the key from your API consumer page, not your password.")
        }
        throw IOException(message?.takeIf { it.isNotEmpty() } ?: "OpenSubtitles answered $status.")
    }

    private companion object {
        val http = OkHttpClient()

        fun prefs(context: Context): SharedPreferences = try {
            val key = MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
            EncryptedSharedPreferences.create(
                context, "zelefin.opensubtitles", key,
                EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
            )
        } catch (_: Exception) {
            context.getSharedPreferences("zelefin.opensubtitles.fallback", Context.MODE_PRIVATE)
        }
    }
}
