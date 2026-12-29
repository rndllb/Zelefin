package app.zelefin.client.plugins

import app.zelefin.client.downloads.SessionDownloadBackend
import app.zelefin.client.network.GatewayHttp
import app.zelefin.core.MediaItem
import app.zelefin.core.SavedSession
import app.zelefin.core.ServerUrl
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import okhttp3.Request
import org.json.JSONObject
import java.util.Locale

/** Picks the subtitle that belongs to the file being watched, and keeps the rest in a stable order. */
object OpenSubtitlesMatch {
    const val chunkSize = 65_536

    data class Context(val hash: String?, val fileName: String?)

    /** OpenSubtitles movie hash: file size plus the first and last 64 KiB, as little-endian 64-bit words. */
    fun movieHash(size: ULong, head: ByteArray, tail: ByteArray): String? {
        if (size < (chunkSize * 2).toULong() || head.size != chunkSize || tail.size != chunkSize) return null
        var hash = size
        for (chunk in listOf(head, tail)) {
            var offset = 0
            while (offset < chunkSize) {
                var word = 0uL
                for (byte in 0 until 8) {
                    word = word or ((chunk[offset + byte].toULong() and 0xffuL) shl (8 * byte))
                }
                hash += word
                offset += 8
            }
        }
        return hash.toString(16).padStart(16, '0')
    }

    /** Hash and file name of the title being watched. Either can be missing; search still runs. */
    suspend fun context(session: SavedSession, item: MediaItem): Context = withContext(Dispatchers.IO) {
        val fileName = runCatching { fileName(session, item) }.getOrNull()
        val asset = runCatching { SessionDownloadBackend().prepare(item, session) }.getOrNull()
        val hash = asset?.let { runCatching { hashOfRemoteFile(it.url, it.headers) }.getOrNull() }
        Context(hash, fileName)
    }

    /** Hash of the original file. Null when the server will not return byte ranges. */
    suspend fun hashOfRemoteFile(url: String, headers: Map<String, String>): String? = coroutineScope {
        val head = async { range(url, headers, "bytes=0-${chunkSize - 1}") }
        val tail = async { range(url, headers, "bytes=-$chunkSize") }
        val first = head.await() ?: return@coroutineScope null
        val last = tail.await() ?: return@coroutineScope null
        val size = first.second ?: last.second ?: return@coroutineScope null
        movieHash(size, first.first, last.first)
    }

    /** Hash matches first, then releases whose name fits this file, then the most downloaded. */
    fun ranked(matches: List<RemoteSubtitle>, fileName: String?): List<RemoteSubtitle> =
        matches.map { match ->
            match.copy(isLikelyMatch = !match.hashMatch && isLikelyMatch(fileName, match.title))
        }.sortedWith(
            compareByDescending<RemoteSubtitle> { it.hashMatch }
                .thenByDescending { releaseScore(fileName, it.title) }
                .thenByDescending { it.downloadCount ?: 0 }
                .thenBy { it.title.lowercase(Locale.US) },
        )

    /** Shared release words, with a penalty when the file and the subtitle name different sources. */
    fun releaseScore(fileName: String?, release: String): Int {
        if (fileName.isNullOrEmpty()) return 0
        val file = tags(fileName)
        val subtitle = tags(release)
        var score = file.intersect(subtitle).size * 4
        val sources = setOf("webdl", "webrip", "hdtv", "bluray", "dvdrip", "remux")
        val fileSource = file.intersect(sources)
        val subtitleSource = subtitle.intersect(sources)
        if (fileSource.isNotEmpty() && subtitleSource.isNotEmpty() && fileSource.intersect(subtitleSource).isEmpty()) {
            score -= 6
        }
        return score
    }

    /** A likely match shares release words with this file and names the same source, such as WEB or BluRay. */
    fun isLikelyMatch(fileName: String?, release: String): Boolean {
        if (releaseScore(fileName, release) <= 0 || fileName.isNullOrEmpty()) return false
        val sources = setOf("webdl", "webrip", "hdtv", "bluray", "dvdrip", "remux")
        val fileSource = tags(fileName).intersect(sources)
        val subtitleSource = tags(release).intersect(sources)
        return fileSource.isEmpty() || subtitleSource.isEmpty() || fileSource.intersect(subtitleSource).isNotEmpty()
    }

    fun fileName(path: String?, name: String?): String? {
        val last = path?.split('/', '\\')?.lastOrNull { it.isNotEmpty() }
        if (!last.isNullOrEmpty()) return last
        return name?.trim()?.takeIf { it.isNotEmpty() }
    }

    private suspend fun fileName(session: SavedSession, item: MediaItem): String? {
        if (session.isEveyServer) {
            val url = ServerUrl.resolve(session.serverUrl, "/api/v1/media/${item.id}", null) ?: return null
            val body = get(url, mapOf("Authorization" to "Bearer ${session.accessToken}")) ?: return null
            val json = runCatching { JSONObject(body) }.getOrNull() ?: return null
            return fileName(
                listOf("filePath", "path", "fileName", "originalFileName").firstNotNullOfOrNull { key ->
                    json.optString(key).takeIf { it.isNotEmpty() && it != "null" }
                },
                null,
            )
        }
        val lookup = if (!session.isEmbyServer) item.mediaSourceId?.takeIf { it.isNotBlank() } ?: item.id else item.id
        val response = PluginHttp.sendOrNull(
            session.serverUrl,
            session.accessToken,
            "GET",
            "/Users/${PluginHttp.segment(session.userId)}/Items/${PluginHttp.segment(lookup)}",
        ) ?: return null
        if (!response.isSuccess) return null
        val json = runCatching { JSONObject(response.body) }.getOrNull() ?: return null
        val sources = json.optJSONArray("MediaSources")
        var path: String? = null
        var name: String? = null
        if (sources != null) {
            for (index in 0 until sources.length()) {
                val source = sources.optJSONObject(index) ?: continue
                val id = source.optString("Id")
                if (item.mediaSourceId.isNullOrBlank() || id == item.mediaSourceId || path == null) {
                    path = source.optString("Path").takeIf { it.isNotEmpty() } ?: path
                    name = source.optString("Name").takeIf { it.isNotEmpty() } ?: name
                    if (id == item.mediaSourceId) break
                }
            }
        }
        return fileName(path ?: json.optString("Path").takeIf { it.isNotEmpty() }, name)
    }

    private fun get(url: String, headers: Map<String, String>): String? {
        val request = Request.Builder().url(url).apply {
            headers.forEach { (name, value) -> header(name, value) }
        }.build()
        return GatewayHttp.client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) null else response.body?.string()
        }
    }

    private fun range(url: String, headers: Map<String, String>, value: String): Pair<ByteArray, ULong?>? {
        val request = Request.Builder().url(url).header("Range", value).apply {
            headers.forEach { (name, header) -> header(name, header) }
        }.build()
        return GatewayHttp.client.newCall(request).execute().use { response ->
            // A server that ignores Range would otherwise send the whole movie.
            if (response.code != 206) return@use null
            val declared = response.header("Content-Length")?.toIntOrNull()
            if (declared != null && declared != chunkSize) return@use null
            val stream = response.body?.byteStream() ?: return@use null
            val data = ByteArray(chunkSize)
            var read = 0
            while (read < chunkSize) {
                val count = stream.read(data, read, chunkSize - read)
                if (count < 0) break
                read += count
            }
            if (read != chunkSize || stream.read() != -1) return@use null
            data to totalSize(response.header("Content-Range"))
        }
    }

    private fun totalSize(contentRange: String?): ULong? {
        val slash = contentRange?.lastIndexOf('/') ?: return null
        if (slash < 0) return null
        return contentRange.substring(slash + 1).toULongOrNull()
    }

    private fun tags(text: String): Set<String> {
        val folded = text.lowercase(Locale.US)
            .replace("web-dl", "webdl")
            .replace("web.dl", "webdl")
            .replace("blu-ray", "bluray")
            .replace("blu.ray", "bluray")
        val words = folded.split(Regex("[^a-z0-9]+")).filter { it.isNotEmpty() }.toMutableSet()
        if ("bdrip" in words || "brrip" in words) words += "bluray"
        return words
    }
}
