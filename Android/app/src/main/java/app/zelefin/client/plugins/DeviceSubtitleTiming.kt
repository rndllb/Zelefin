package app.zelefin.client.plugins

import android.content.Context
import android.net.ConnectivityManager
import android.net.Uri
import android.os.SystemClock
import app.zelefin.client.PlaybackLanguage
import app.zelefin.client.ZelefinLog
import app.zelefin.client.network.GatewayHttp
import app.zelefin.client.network.ServerRoute
import app.zelefin.core.PlaybackMethod
import app.zelefin.core.PlaybackPlan
import app.zelefin.core.SavedSession
import app.zelefin.core.ServerUrl
import dev.jdtech.mpv.MPVLib
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Locale
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext

/**
 * Measures device subtitles against the file being played while it plays, against a subtitle the file
 * already has or, failing that, against its speech. The result is kept per version of the title.
 */
object DeviceSubtitleTiming {
    // Taking text out of a large file can take the server a while.
    private val http by lazy { GatewayHttp.client.newBuilder().readTimeout(120, TimeUnit.SECONDS).build() }
    private val oneAtATime = Mutex()
    private const val END_FILE = 7

    /** Names one version of a title. Media source IDs are unique, and survive a change of server address. */
    fun version(plan: PlaybackPlan): String =
        if (isLocal(plan)) "download:${plan.item.id}" else "stream:${plan.mediaSourceId ?: plan.item.id}"

    private fun isLocal(plan: PlaybackPlan) = plan.streamUrl.startsWith("file:")

    /** [changed] gets the path of each file whose copy for the player was rewritten. */
    suspend fun measure(context: Context, session: SavedSession?, plan: PlaybackPlan, changed: (String) -> Unit) {
        try {
            withContext(Dispatchers.IO) {
                oneAtATime.withLock {
                    val version = version(plan)
                    val pending = DeviceSubtitles.entries(context, plan.item)
                        .filter { DeviceSubtitles.timing(context, it, version) == null }
                    if (pending.isEmpty()) return@withLock
                    // Let playback get going first.
                    delay(3_000)
                    val source = find(session, plan)
                    val references = HashMap<String, List<SubtitleTiming.Cue>?>()
                    var heard: List<SubtitleTiming.SpeechWindow>? = null
                    for (entry in pending) {
                        val cues = SubtitleTiming.cues(DeviceSubtitles.file(context, entry).readBytes())
                        if (cues.size < 12) continue
                        var fix: SubtitleTiming.Correction? = null
                        var compared = false
                        var how = "a subtitle in the file"
                        source.reference(entry.language)?.let { url ->
                            val known = references.getOrPut(url) { fetch(url)?.let(SubtitleTiming::cues) }
                            if (known != null && known.size >= 12) {
                                compared = true
                                fix = withContext(Dispatchers.Default) { SubtitleTiming.align(cues, known) }
                            }
                        }
                        val audio = source.audio
                        if (fix == null && audio != null) {
                            if (heard == null && (isLocal(plan) || unmetered(context))) {
                                heard = listen(context, audio, plan.headers, source.audioTrack, SubtitleTiming.listeningStarts(cues))
                            }
                            val windows = heard.orEmpty()
                            if (windows.size >= 4) {
                                compared = true
                                how = "speech"
                                fix = withContext(Dispatchers.Default) { SubtitleTiming.alignToSpeech(cues, windows) }
                            }
                        }
                        // With nothing to compare against this time, the next play tries again.
                        ensureActive()
                        if (!compared) continue
                        ZelefinLog.info(
                            "Subtitle",
                            fix?.let {
                                String.format(Locale.US, "Timed \"%s\" against %s: %+.2fs, rate ×%.4f", entry.name, how, it.delay, it.scale)
                            } ?: "No confident timing for \"${entry.name}\"; left as it is",
                        )
                        DeviceSubtitles.saveTiming(context, entry, version, fix ?: SubtitleTiming.IDENTITY)
                        if (DeviceSubtitles.stageTiming(context, entry, version)) {
                            changed(DeviceSubtitles.playableFile(context, entry).path)
                        }
                    }
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (failure: Exception) {
            // Syncing is a nicety; playback carries on without it.
            ZelefinLog.info("Subtitle", "Couldn't time device subtitles: ${failure.message}")
        }
    }

    private class Track(val url: String, val language: String, val sdh: Boolean)

    private class Source(val tracks: List<Track> = emptyList(), val audio: String? = null, val audioTrack: Int? = null) {
        /** Same language where there is one. */
        fun reference(language: String): String? = tracks.minByOrNull {
            (if (PlaybackLanguage.matches(it.language, language)) 0 else 2) + (if (it.sdh) 1 else 0)
        }?.url
    }

    private suspend fun find(session: SavedSession?, plan: PlaybackPlan): Source {
        val id = plan.item.id
        if (isLocal(plan)) return Source(audio = Uri.parse(plan.streamUrl).path)
        val direct = plan.streamUrl.takeIf { plan.method == PlaybackMethod.DirectPlay }
        if (session == null) return Source(audio = direct)

        if (session.isEveyServer) {
            // The token playback already holds opens the same file and its subtitles.
            val token = Uri.parse(plan.streamUrl).getQueryParameter("token") ?: return Source()
            fun url(path: String) = ServerUrl.resolve(
                session.serverUrl, "/api/v1/media/$id/$path?token=${Uri.encode(token)}", null,
            )?.let(ServerRoute::rewrite)
            val media = ServerUrl.resolve(session.serverUrl, "/api/v1/media/$id", null)
                ?.let { fetch(it, mapOf("Authorization" to "Bearer ${session.accessToken}")) }
            val streams = json(media?.decodeToString()).optJSONArray("streams").objects()
                .filter { it.optString("type") == "MEDIA_STREAM_TYPE_SUBTITLE" }
            val tracks = streams.mapIndexedNotNull { offset, stream ->
                track(
                    stream.optString("codec"), stream.optBoolean("isForced"), stream.optString("title"),
                    stream.optString("language"), stream.optBoolean("isHearingImpaired"),
                ) { url("subtitle/$offset") }
            }
            return Source(tracks, direct ?: url("stream"), plan.audioChoice?.ordinal?.takeIf { it >= 0 }?.plus(1))
        }

        val lookup = plan.mediaSourceId?.takeIf { it.isNotBlank() && !session.isEmbyServer } ?: id
        val response = PluginHttp.sendOrNull(
            session.serverUrl, session.accessToken, "GET",
            "/Users/${PluginHttp.segment(session.userId)}/Items/${PluginHttp.segment(lookup)}",
        )
        val sources = json(response?.takeIf { it.isSuccess }?.body).optJSONArray("MediaSources").objects()
        val file = sources.firstOrNull { it.optString("Id") == plan.mediaSourceId }
            ?: sources.firstOrNull()?.takeIf { plan.mediaSourceId == null }
        val fileId = file?.optString("Id").orEmpty()
        if (file == null || fileId.isEmpty()) return Source(audio = direct)
        fun url(path: String) = ServerUrl.resolve(session.serverUrl, path, session.accessToken)?.let(ServerRoute::rewrite)
        val tracks = file.optJSONArray("MediaStreams").objects()
            .filter { it.optString("Type").equals("Subtitle", ignoreCase = true) }
            .mapNotNull { stream ->
                track(
                    stream.optString("Codec"), stream.optBoolean("IsForced"), stream.optString("DisplayTitle"),
                    stream.optString("Language"), stream.optBoolean("IsHearingImpaired"),
                ) { url("/Videos/$id/$fileId/Subtitles/${stream.optInt("Index")}/Stream.vtt") }
            }
        return Source(
            tracks,
            direct ?: url("/Videos/$id/stream?static=true&MediaSourceId=$fileId"),
            plan.audioChoice?.ordinal?.takeIf { it >= 0 }?.plus(1),
        )
    }

    /** Forced tracks and signs are too sparse to measure against. */
    private fun track(
        codec: String, forced: Boolean, title: String, language: String, sdh: Boolean, url: () -> String?,
    ): Track? {
        if (forced || title.contains("forced", true) || title.contains("signs", true)) return null
        if (listOf("pgs", "vobsub", "dvdsub", "dvd_sub", "dvb", "xsub").any { codec.contains(it, true) }) return null
        return url()?.let { Track(it, language, sdh) }
    }

    private fun json(text: String?) = runCatching { JSONObject(text.orEmpty()) }.getOrDefault(JSONObject())

    private fun JSONArray?.objects(): List<JSONObject> =
        if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }

    private fun fetch(url: String, headers: Map<String, String> = emptyMap()): ByteArray? = runCatching {
        val request = Request.Builder().url(url).apply { headers.forEach { (name, value) -> header(name, value) } }.build()
        http.newCall(request).execute().use { if (it.isSuccessful) it.body?.bytes() else null }
    }.getOrNull()

    /** Listening streams several minutes of the file on top of playback, so not over mobile data. */
    private fun unmetered(context: Context): Boolean =
        context.getSystemService(ConnectivityManager::class.java)?.isActiveNetworkMetered == false

    /** A second mpv with no picture that writes audio out as fast as it decodes. */
    private suspend fun listen(
        context: Context, address: String, headers: Map<String, String>, track: Int?, starts: List<Double>,
    ): List<SubtitleTiming.SpeechWindow> {
        if (starts.isEmpty()) return emptyList()
        val mpv = runCatching { MPVLib.create(context) }.getOrNull() ?: return emptyList()
        val file = File(context.cacheDir, "speech-${UUID.randomUUID()}.pcm")
        val ended = Channel<Unit>(Channel.CONFLATED)
        val windows = ArrayList<SubtitleTiming.SpeechWindow>()
        try {
            val silent = mpv.setOptionString("ao", "pcm") >= 0 && mpv.setOptionString("ao-pcm-file", file.path) >= 0
            mapOf(
                "vo" to "null", "force-window" to "no", "vid" to "no", "sid" to "no", "sub-auto" to "no",
                "audio-file-auto" to "no", "cover-art-auto" to "no", "aid" to (track?.toString() ?: "auto"),
                "ao-pcm-waveheader" to "no", "audio-format" to "s16",
                "audio-samplerate" to SubtitleTiming.SAMPLE_RATE.toString(), "audio-channels" to "mono",
                "idle" to "yes", "keep-open" to "no", "hr-seek" to "yes",
                // Only as much of the file as each stretch needs.
                "cache" to "no", "demuxer-readahead-secs" to "0.5", "demuxer-max-bytes" to "8MiB",
                "demuxer-max-back-bytes" to "0", "network-timeout" to "10",
                "http-header-fields" to headers.entries.joinToString(",") { "${it.key}: ${it.value}" },
            ).forEach { (name, value) -> mpv.setOptionString(name, value) }
            mpv.addObserver(EndObserver { ended.trySend(Unit) })
            mpv.init()
            // Never let this one reach the speakers.
            if (!silent) return emptyList()
            val giveUp = SystemClock.elapsedRealtime() + 150_000
            for (start in starts) {
                if (!coroutineContext.isActive || SystemClock.elapsedRealtime() > giveUp) break
                file.delete()
                // Each stretch is opened afresh, since audio seeks in one sitting drift a little every time.
                mpv.setPropertyString("start", start.toString())
                mpv.setPropertyString("end", (start + SubtitleTiming.WINDOW_LENGTH).toString())
                mpv.command(arrayOf("loadfile", address))
                withTimeoutOrNull(25_000) { ended.receive() } ?: break
                if (!file.exists()) break
                // Half a stretch at least; each sample is two bytes.
                if (file.length() < SubtitleTiming.SAMPLE_RATE * 30) continue
                val bytes = file.readBytes()
                val samples = ShortArray(bytes.size / 2)
                ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(samples)
                windows += SubtitleTiming.SpeechWindow(start, SubtitleTiming.envelope(samples))
            }
        } finally {
            runCatching { mpv.destroy() }
            file.delete()
        }
        return windows
    }

    private class EndObserver(private val ended: () -> Unit) : MPVLib.EventObserver {
        override fun event(eventId: Int) {
            if (eventId == END_FILE) ended()
        }
        override fun eventProperty(property: String) = Unit
        override fun eventProperty(property: String, value: Long) = Unit
        override fun eventProperty(property: String, value: Double) = Unit
        override fun eventProperty(property: String, value: Boolean) = Unit
        override fun eventProperty(property: String, value: String) = Unit
    }
}
