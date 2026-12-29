package app.zelefin.client.plugins

import android.content.Context
import android.net.Uri
import app.zelefin.core.ExternalSubtitle
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import app.zelefin.core.PlaybackPlan
import app.zelefin.core.TrackChoice
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Subtitles kept on this device only. Nothing is written to the media server, so any user can add them
 * on any server, and they follow a title across servers by its database IDs.
 */
object DeviceSubtitles {
    data class Entry(val id: String, val file: String, val language: String, val name: String, val title: String, val keys: List<String>)

    val formats = listOf("srt", "vtt", "ass", "ssa")

    /** What was picked under Select Subtitles, by item: a file's ID, or empty for a server track or Off. */
    val choices = java.util.concurrent.ConcurrentHashMap<String, String>()

    /** Every way the same title can be recognised; episodes carry their number too. */
    fun keys(item: MediaItem): List<String> {
        val episode = item.kind == MediaKind.Episode
        val number = if (episode) "|s${item.seasonIndex ?: -1}e${item.episodeIndex ?: -1}" else ""
        val keys = buildList {
            item.tmdbId?.let { add("tmdb:${if (episode) "tv" else "movie"}:$it$number") }
            item.imdbId?.takeIf { it.isNotEmpty() }?.let { add("imdb:${it.lowercase()}$number") }
            if (!episode) {
                add("name:${item.name.lowercase()}|${item.year ?: 0}")
            } else if (item.seriesName != null && item.seasonIndex != null && item.episodeIndex != null) {
                add("show:${item.seriesName!!.lowercase()}$number")
            }
        }
        // Lists don't always carry the same details as a title's own page.
        return keys + "item:${item.id}"
    }

    /** Newest first. */
    fun all(context: Context): List<Entry> = runCatching {
        val rows = JSONArray(index(context).readText())
        List(rows.length()) { position ->
            val row = rows.getJSONObject(position)
            val keys = row.getJSONArray("keys")
            Entry(
                row.getString("id"), row.getString("file"), row.getString("language"), row.getString("name"),
                row.getString("title"), List(keys.length()) { keys.getString(it) },
            )
        }.filter { File(folder(context), it.file).exists() }
    }.getOrDefault(emptyList())

    fun entries(context: Context, item: MediaItem): List<Entry> {
        val wanted = keys(item).toSet()
        return all(context).filter { entry -> entry.keys.any { it in wanted } }
    }

    // SRT and VTT put the end after the arrow; ASS puts it third on a Dialogue line.
    private val cueEnd = Regex("""(?:-->[ \t]*|Dialogue:[^,\n]*,[^,\n]*,)(?:(\d+):)?(\d{1,2}):(\d{2})[,.]\d+""")

    /**
     * Where the last line ends, when that is so far short of the video that the file was probably made
     * for something else, such as an extra or a short. Null when it looks right or can't be told.
     */
    fun earlyEnd(data: ByteArray, runtime: Double?): Double? {
        if (runtime == null || runtime <= 0) return null
        val last = cueEnd.findAll(data.decodeToString()).maxOfOrNull { match ->
            val (hours, minutes, seconds) = match.destructured
            (hours.toIntOrNull() ?: 0) * 3600.0 + minutes.toInt() * 60 + seconds.toInt()
        } ?: return null
        // Long credits leave the end silent, so only a large gap counts.
        return last.takeIf { it > 0 && it < runtime * 0.6 }
    }

    fun add(context: Context, data: ByteArray, format: String, name: String, language: String, item: MediaItem) {
        val extension = format.lowercase()
        require(extension in formats && data.isNotEmpty() && data.size < 5_000_000) {
            "That isn't a subtitle file Zelefin can play. Use SRT, VTT or ASS."
        }
        val id = UUID.randomUUID().toString()
        val title = if (item.kind == MediaKind.Episode) {
            "${item.seriesName.orEmpty()} S${item.seasonIndex ?: 0}E${item.episodeIndex ?: 0}".trim()
        } else {
            item.name
        }
        choices[item.id] = id
        folder(context).mkdirs()
        File(folder(context), "$id.$extension").writeBytes(data)
        save(context, listOf(Entry(id, "$id.$extension", language, name, title, keys(item))) + all(context))
    }

    fun remove(context: Context, entry: Entry) {
        listOf(file(context, entry), playableCopy(context, entry), timingFile(context, entry)).forEach { it.delete() }
        save(context, all(context).filter { it.id != entry.id })
    }

    /** The plan with this device's subtitles added, set to start on the newest one. */
    fun apply(context: Context, plan: PlaybackPlan): PlaybackPlan {
        val added = entries(context, plan.item).map { entry ->
            stageTiming(context, entry, DeviceSubtitleTiming.version(plan))
            ExternalSubtitle(
                url = Uri.fromFile(playableFile(context, entry)).toString(),
                mimeType = when (entry.file.substringAfterLast('.')) {
                    "vtt" -> "text/vtt"
                    "ass", "ssa" -> "text/x-ssa"
                    else -> "application/x-subrip"
                },
                language = entry.language,
                title = "On Device: ${entry.name}",
                // The "jf-ext-" start is how the player finds files loaded beside the stream.
                id = "jf-ext-device-${entry.id}",
            )
        }
        if (added.isEmpty()) return plan
        val all = plan.externalSubtitles + added
        val choice = choices[plan.item.id]
        if (choice == "") return plan.copy(externalSubtitles = all)
        val start = added.firstOrNull { it.id == "jf-ext-device-$choice" } ?: added.first()
        return plan.copy(
            externalSubtitles = all,
            subtitlesOff = false,
            subtitleChoice = TrackChoice(ordinal = -1, language = start.language, externalId = start.id),
        )
    }

    private fun folder(context: Context) = File(context.filesDir, "device-subtitles")

    fun file(context: Context, entry: Entry) = File(folder(context), entry.file)

    /** The timing measured for this subtitle against one version of the title, if it has been. */
    fun timing(context: Context, entry: Entry, version: String): SubtitleTiming.Correction? =
        timings(context, entry).optJSONArray(version)?.let { SubtitleTiming.Correction(it.optDouble(0, 0.0), it.optDouble(1, 1.0)) }

    fun saveTiming(context: Context, entry: Entry, version: String, correction: SubtitleTiming.Correction) {
        // It may have been removed while it was being measured.
        if (!file(context, entry).exists()) return
        val all = timings(context, entry).put(version, JSONArray().put(correction.delay).put(correction.scale))
        runCatching { timingFile(context, entry).writeText(all.toString()) }
    }

    /**
     * Sets the copy the player reads to the timing known for this version, or to the saved times. The
     * saved file is never changed and the copy keeps its path, so the player can read it again in place.
     * True when what the copy holds changed.
     */
    fun stageTiming(context: Context, entry: Entry, version: String): Boolean = runCatching {
        val original = file(context, entry).readBytes()
        val wanted = SubtitleTiming.rewrite(original, timing(context, entry, version) ?: SubtitleTiming.IDENTITY)
        val copy = playableCopy(context, entry)
        val before = if (copy.exists()) copy.readBytes() else original
        val changes = !before.contentEquals(wanted)
        if (changes || !copy.exists()) {
            val temporary = File(copy.path + ".tmp")
            temporary.writeBytes(wanted)
            if (!temporary.renameTo(copy)) return@runCatching false
        }
        changes
    }.getOrDefault(false)

    private fun timings(context: Context, entry: Entry) =
        runCatching { JSONObject(timingFile(context, entry).readText()) }.getOrDefault(JSONObject())

    private fun timingFile(context: Context, entry: Entry) = File(folder(context), "${entry.id}.timing.json")

    private fun playableCopy(context: Context, entry: Entry) =
        File(folder(context), "${entry.id}.play.${entry.file.substringAfterLast('.')}")

    fun playableFile(context: Context, entry: Entry): File =
        playableCopy(context, entry).takeIf { it.exists() } ?: file(context, entry)

    private fun index(context: Context) = File(folder(context), "index.json")

    private fun save(context: Context, entries: List<Entry>) {
        val rows = JSONArray()
        entries.forEach { entry ->
            rows.put(
                JSONObject().put("id", entry.id).put("file", entry.file).put("language", entry.language)
                    .put("name", entry.name).put("title", entry.title).put("keys", JSONArray(entry.keys)),
            )
        }
        folder(context).mkdirs()
        index(context).writeText(rows.toString())
    }
}
