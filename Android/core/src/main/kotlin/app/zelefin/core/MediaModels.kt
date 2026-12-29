package app.zelefin.core

import java.util.Locale
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round
import kotlinx.serialization.Serializable

object TickClock {
    const val TICKS_PER_SECOND: Long = 10_000_000L

    fun seconds(ticks: Long): Double = ticks.toDouble() / TICKS_PER_SECOND.toDouble()

    fun ticks(seconds: Double): Long = round(seconds * TICKS_PER_SECOND.toDouble()).toLong()
}

/**
 * One of a title's files (Jellyfin's "Multiple Versions": 2160p and 1080p, a director's cut). Jellyfin
 * lists them highest resolution first and plays the first one unless another is picked.
 */
@Serializable
data class MediaVersion(val id: String, val title: String, val detail: String? = null) {
    /** A media source as the server lists it, with the facts its detail line is made of. */
    data class Source(
        val id: String?,
        val name: String?,
        val path: String?,
        val container: String?,
        val sizeBytes: Long? = null,
        val width: Int? = null,
        val height: Int? = null,
        val videoCodec: String? = null,
        val videoRange: String? = null,
        val hasVideo: Boolean = width != null || height != null || videoCodec != null,
        val atmos: Boolean = false,
        val channels: Int? = null,
        val languages: List<String?> = emptyList(),
    )

    companion object {
        /**
         * Stremio-backed servers (Remux) name every source after its add-on, as "[RD+] Torrentio\n1080p",
         * so dozens of rows read the same. Those rows take the release name from the path instead, and
         * keep the add-on line in the detail: "[RD download]" means the debrid service hasn't cached it.
         */
        fun list(sources: List<Source>): List<MediaVersion> {
            val usable = sources.filter { !it.id.isNullOrBlank() }
            val names = usable.map { nameLines(it.name).joinToString(" · ") }
            val named = names.filter { it.isNotEmpty() }
            val namesRepeat = named.toSet().size < named.size
            return usable.mapIndexed { index, source ->
                val name = names[index]
                val lines = nameLines(source.name)
                val addon = if (lines.size > 1) lines.first() else null
                val release = releaseName(source.path)
                val detail = mutableListOf<String>()
                val title = when {
                    release != null && (name.isEmpty() || namesRepeat || addon != null) -> {
                        addon?.let { detail += it }
                        release
                    }
                    name.isNotEmpty() -> name
                    !source.container.isNullOrBlank() -> source.container.trim().uppercase()
                    else -> "Version"
                }
                detail += facts(source)
                MediaVersion(source.id.orEmpty(), title, detail.takeIf { it.isNotEmpty() }?.joinToString(" · "))
            }
        }

        /** Versions worth a picker: none when the title has a single file. */
        fun pickable(versions: List<MediaVersion?>): List<MediaVersion> =
            versions.filterNotNull().takeIf { it.size > 1 }.orEmpty()

        private fun nameLines(name: String?): List<String> =
            name.orEmpty().lines().map { it.trim() }.filter { it.isNotEmpty() }

        private val videoFileExtensions = setOf(
            "mkv", "mp4", "m4v", "mov", "avi", "ts", "m2ts", "webm", "wmv", "iso", "mpg", "mpeg", "strm",
        )

        private val uuid = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

        fun releaseName(path: String?): String? {
            var name = path?.substringAfterLast('/')?.substringAfterLast('\\')?.trim().orEmpty()
            val extension = name.substringAfterLast('.', "")
            if (extension.lowercase() in videoFileExtensions) name = name.dropLast(extension.length + 1)
            return name.takeIf { it.isNotEmpty() && !uuid.matches(it) }
        }

        /** "2.5 GB · 1080p HEVC · Dolby Vision · 5.1 · English, Russian" */
        private fun facts(source: Source): List<String> {
            val facts = mutableListOf<String>()
            source.sizeBytes?.takeIf { it > 0 }?.let { facts += sizeLabel(it) }
            if (source.hasVideo) {
                listOfNotNull(resolution(source.width, source.height), codecName(source.videoCodec))
                    .joinToString(" ")
                    .takeIf { it.isNotEmpty() }
                    ?.let { facts += it }
                rangeName(source.videoRange)?.let { facts += it }
            }
            val channels = source.channels ?: 0
            when {
                source.atmos -> facts += "Atmos"
                channels >= 8 -> facts += "7.1"
                channels >= 6 -> facts += "5.1"
            }
            val languages = source.languages.mapNotNull { LanguageNames.name(it) }.distinct()
            if (languages.isNotEmpty()) {
                facts += languages.take(3).joinToString(", ") + if (languages.size > 3) " +${languages.size - 3}" else ""
            }
            return facts
        }

        private fun sizeLabel(bytes: Long): String =
            if (bytes >= 1_000_000_000L) {
                String.format(Locale.US, "%.1f GB", bytes / 1_000_000_000.0)
            } else {
                "${bytes / 1_000_000L} MB"
            }

        private fun resolution(width: Int?, height: Int?): String? {
            val w = width ?: 0
            val h = height ?: 0
            return when {
                w >= 3800 || h >= 2100 -> "4K"
                w >= 1900 || h >= 1000 -> "1080p"
                w >= 1200 || h >= 700 -> "720p"
                w > 0 || h > 0 -> "SD"
                else -> null
            }
        }

        private fun codecName(codec: String?): String? = when (val raw = codec?.trim()?.lowercase().orEmpty()) {
            "" -> null
            "h264", "avc" -> "H.264"
            "hevc", "h265" -> "HEVC"
            "av1" -> "AV1"
            "vp9" -> "VP9"
            "mpeg4" -> "MPEG-4"
            else -> raw.uppercase()
        }

        private fun rangeName(range: String?): String? {
            val raw = range?.lowercase().orEmpty()
            return when {
                raw.contains("dovi") || raw.contains("dolby") -> "Dolby Vision"
                raw.contains("hdr10plus") || raw.contains("hdr10+") -> "HDR10+"
                raw.contains("hlg") -> "HLG"
                raw.contains("hdr") -> "HDR10"
                else -> null
            }
        }
    }
}

/** A language's name from the ISO 639 codes servers send ("eng", "fre"), in the device's language. */
object LanguageNames {
    fun name(code: String?): String? {
        val trimmed = code?.trim().orEmpty()
        if (trimmed.isEmpty() || trimmed.equals("und", true)) return null
        val mapped = ISO639[trimmed.lowercase()] ?: trimmed
        val display = Locale.forLanguageTag(mapped).getDisplayLanguage(Locale.getDefault())
        return if (display.isNotBlank() && !display.equals(mapped, true)) display else trimmed
    }

    private val ISO639 = mapOf(
        "eng" to "en", "jpn" to "ja", "kor" to "ko", "fra" to "fr", "fre" to "fr",
        "spa" to "es", "deu" to "de", "ger" to "de", "ita" to "it", "por" to "pt",
        "rus" to "ru", "zho" to "zh", "chi" to "zh", "nld" to "nl", "swe" to "sv",
        "nor" to "no", "dan" to "da", "fin" to "fi", "pol" to "pl", "hun" to "hu",
        "ces" to "cs", "ara" to "ar", "hin" to "hi", "tha" to "th", "vie" to "vi",
        "tur" to "tr", "ell" to "el",
    )
}

@Serializable
data class MediaItem(
    val id: String,
    val name: String,
    val kind: MediaKind,
    val overview: String? = null,
    val year: Int? = null,
    val runtime: Double? = null,
    val officialRating: String? = null,
    val genres: List<String> = emptyList(),
    val seriesName: String? = null,
    val seasonIndex: Int? = null,
    val episodeIndex: Int? = null,
    val playbackPosition: Double = 0.0,
    val unplayedCount: Int? = null,
    val isPlayed: Boolean = false,
    val primaryImageTag: String? = null,
    val thumbImageTag: String? = null,
    val backdropImageTag: String? = null,
    val backdropImageTags: List<String> = emptyList(),
    val logoImageTag: String? = null,
    val parentBackdropItemId: String? = null,
    val parentThumbItemId: String? = null,
    val parentThumbImageTag: String? = null,
    val parentLogoItemId: String? = null,
    val parentLogoImageTag: String? = null,
    val seriesThumbImageTag: String? = null,
    val seriesId: String? = null,
    val imageItemId: String? = null,
    val queueKind: PlaybackQueueKind = PlaybackQueueKind.Resume,
    val videoRange: VideoRange = VideoRange.Sdr,
    val audioFormat: AudioFormat = AudioFormat.Unknown,
    val communityRating: Double? = null,
    val tmdbId: Int? = null,
    /** TheIntroDB keys titles by TVDB first; IMDb is its last resort. */
    val tvdbId: Int? = null,
    val imdbId: String? = null,
    val criticRating: Double? = null,
    val videoResolution: VideoResolution = VideoResolution.Unknown,
    val hasClosedCaptions: Boolean = false,
    val hasAudioDescription: Boolean = false,
    val isFavorite: Boolean = false,
    /** True liked, false disliked, null neither. */
    val likes: Boolean? = null,
    val isWatchlisted: Boolean = false,
    val posterUrl: String? = null,
    val backdropUrl: String? = null,
    val logoUrl: String? = null,
    val mediaSourceId: String? = null,
    /** Every file the title can play from, in Jellyfin's order, when there's more than one. */
    val versions: List<MediaVersion> = emptyList(),
    val people: List<CreditPerson> = emptyList(),
    /** ISO-8601 premiere date; TubeArchivist stores the YouTube publish date here. */
    val premiereDate: String? = null,
    /** Upcoming Episodes row. Those cards show the show's art and are not on the server yet. */
    val awaitsRelease: Boolean = false,
    val bannerImageTag: String? = null,
    /** YouTube channel ID (series) or video ID (episode) from the TubeArchivist Metadata plugin. */
    val youTubeId: String? = null,
) {
    val isYouTube: Boolean get() = youTubeId != null

    /** An episode that has not aired, or that Upcoming returned before a file exists. */
    val isUnreleasedEpisode: Boolean
        get() {
            if (kind != MediaKind.Episode) return false
            if (awaitsRelease) return true
            val raw = premiereDate?.trim().orEmpty()
            if (raw.isEmpty()) return false
            val instant = runCatching { java.time.Instant.parse(raw) }.getOrNull()
                ?: runCatching { java.time.OffsetDateTime.parse(raw).toInstant() }.getOrNull()
                ?: runCatching {
                    java.time.LocalDate.parse(raw.take(10)).atStartOfDay(java.time.ZoneOffset.UTC).toInstant()
                }.getOrNull()
            return instant?.isAfter(java.time.Instant.now()) == true
        }

    val youTubeUrl: String?
        get() {
            val id = youTubeId ?: return null
            return if (kind == MediaKind.Series) "https://www.youtube.com/channel/$id" else "https://www.youtube.com/watch?v=$id"
        }

    val progress: Double
        get() {
            val length = runtime ?: return 0.0
            if (length <= 0) return 0.0
            return min(1.0, max(0.0, playbackPosition / length))
        }

    val isWatched: Boolean get() = isPlayed || progress >= 0.98

    val artworkItemId: String get() = imageItemId ?: id

    val hasHeroBackdrop: Boolean
        get() = backdropUrl != null || backdropImageTag != null || backdropImageTags.isNotEmpty() || parentBackdropItemId != null

    val heroMetadataLine: String
        get() = (listOf(kindLabel) + genres.take(2)).joinToString("  ·  ")

    val showsResumeProgress: Boolean
        get() = progress > 0.02 && progress < 0.98

    val continueWatchingTitle: String
        get() = if (kind == MediaKind.Episode && !isYouTube) seriesName ?: name else name

    val episodeLabel: String?
        get() {
            if (kind != MediaKind.Episode) return null
            if (isYouTube || seasonIndex == null || episodeIndex == null) return seriesName
            val remaining = runtime?.let { " · ${minutesLabel(max(0.0, it - playbackPosition), floor = true)}" }.orEmpty()
            return "S$seasonIndex, E$episodeIndex$remaining"
        }

    val continueWatchingCaption: String?
        get() {
            val remaining = runtime?.let { minutesLabel(max(0.0, it - playbackPosition), floor = true) }
            if (isYouTube) return listOfNotNull(seriesName, remaining).joinToString(" · ").ifEmpty { null }
            if (kind == MediaKind.Episode && seasonIndex != null && episodeIndex != null) {
                return if (remaining != null) "S$seasonIndex, E$episodeIndex · $remaining" else "S$seasonIndex, E$episodeIndex"
            }
            return remaining
        }

    val runtimeLabel: String? get() = runtime?.takeIf { it > 0 }?.let { minutesLabel(it) }

    val playActionDurationLabel: String?
        get() {
            if (playbackPosition > 5) {
                val length = runtime
                if (length != null && length > 0) {
                    val remaining = max(0.0, length - playbackPosition)
                    if (remaining > 0) return minutesLabel(remaining, floor = true)
                }
            }
            val length = runtime ?: return null
            if (length <= 0) return null
            return minutesLabel(length)
        }

    val ageGateLabel: String?
        get() {
            val rating = officialRating ?: return null
            val compact = rating.uppercase().filter { !it.isWhitespace() }
            return when {
                compact.contains("NC-17") || compact == "X" -> "18+"
                compact == "R" || compact.contains("TV-MA") -> "17+"
                compact.contains("PG-13") || compact.contains("TV-14") -> "13+"
                compact.contains("TV-Y7") || compact == "PG" || compact.contains("TV-PG") -> "7+"
                compact == "G" || compact.startsWith("TV-Y") || compact.contains("TV-G") -> "All"
                compact.endsWith("+") -> rating
                else -> null
            }
        }

    val kindLabel: String
        get() = when {
            isYouTube && kind == MediaKind.Series -> "Channel"
            isYouTube -> "Video"
            else -> catalogKindLabel
        }

    private val catalogKindLabel: String
        get() = when (kind) {
            MediaKind.Movie -> "Movie"
            MediaKind.Series, MediaKind.Season, MediaKind.Episode -> "Show"
            MediaKind.Collection -> "Collection"
            MediaKind.Genre -> "Genre"
            MediaKind.Playlist -> "Playlist"
            MediaKind.LiveTV -> "Live TV"
            MediaKind.Book -> "Book"
            MediaKind.Photo -> "Photo"
            MediaKind.Unknown -> "Title"
        }

    val seriesDetailItemId: String?
        get() {
            if (kind != MediaKind.Episode && kind != MediaKind.Season) return null
            val show = seriesId ?: return null
            return show.ifEmpty { null }
        }

    /** Jellyfin seasons store the number in `IndexNumber`; older snapshots may still have it on `episodeIndex`. */
    val resolvedSeasonNumber: Int?
        get() = if (kind == MediaKind.Season) seasonIndex ?: episodeIndex else seasonIndex

    val seasonMenuTitle: String
        get() {
            val number = resolvedSeasonNumber
            return when (number) {
                null -> name
                0 -> "Specials"
                else -> "Season $number"
            }
        }

    companion object {
        fun heroPlaybackItem(title: MediaItem, episodes: List<MediaItem>): MediaItem {
            if (title.kind != MediaKind.Series && title.kind != MediaKind.Season) return title
            return preferredEpisode(episodes) ?: title
        }

        fun preferredEpisode(episodes: List<MediaItem>): MediaItem? {
            episodes.firstOrNull { !it.isWatched && it.playbackPosition > 5 }?.let { return it }
            episodes.firstOrNull { !it.isWatched }?.let { return it }
            return episodes.firstOrNull()
        }

        fun minutesLabel(interval: Double, floor: Boolean = false): String {
            val divided = interval / 60.0
            val rounded = if (floor) floor(divided) else round(divided)
            val totalMinutes = max(0, rounded.toInt())
            if (totalMinutes < 60) return "${max(1, totalMinutes)}m"
            val hours = totalMinutes / 60
            val minutes = totalMinutes % 60
            return if (minutes == 0) "${hours}h" else "${hours}h ${minutes}m"
        }

        fun orderedEpisodes(episodes: List<MediaItem>): List<MediaItem> =
            episodes.sortedWith(compareBy({ it.seasonIndex ?: Int.MAX_VALUE }, { it.episodeIndex ?: Int.MAX_VALUE }))

        /** The first episode of a show when none of [episodes] (all of that show's) has been started. Specials come after numbered seasons. */
        fun openingEpisodeOfUnstartedShow(episodes: List<MediaItem>): MediaItem? {
            if (episodes.any { it.isWatched || it.playbackPosition > 0 || it.isYouTube }) return null
            return episodes.filter { it.kind == MediaKind.Episode }.minWithOrNull(
                compareBy(
                    { if (it.seasonIndex == 0) Int.MAX_VALUE - 1 else it.seasonIndex ?: Int.MAX_VALUE },
                    { it.episodeIndex ?: Int.MAX_VALUE },
                ),
            )
        }
    }
}

/** One season the user can tick in the show download action sheet. */
data class SeasonDownloadChoice(
    val title: String,
    val seasonIndex: Int?,
) {
    val id: String get() = seasonIndex?.toString() ?: "all"

    companion object {
        const val VERSION_NOTE = "Each episode downloads the version picked for it, or the first one if none is. " +
            "To get a different version, pick it in the episode's menu first or download that episode on its own."

        fun options(seasons: List<MediaItem>, episodes: List<MediaItem>): List<SeasonDownloadChoice> {
            val numbers = seasonNumbers(seasons, episodes)
            if (numbers.isEmpty()) {
                return if (episodes.any { it.kind == MediaKind.Episode }) {
                    listOf(SeasonDownloadChoice("All Episodes", null))
                } else {
                    emptyList()
                }
            }
            return numbers.map { SeasonDownloadChoice(seasonTitle(it), it) }
        }

        fun episodes(choice: SeasonDownloadChoice, episodes: List<MediaItem>): List<MediaItem> =
            episodes(choice.seasonIndex?.let(::setOf), episodes)

        fun episodes(indexes: Set<Int>?, episodes: List<MediaItem>): List<MediaItem> {
            val playable = episodes.filter { it.kind == MediaKind.Episode }
            val scoped = if (indexes == null) playable else playable.filter { it.seasonIndex != null && it.seasonIndex in indexes }
            return MediaItem.orderedEpisodes(scoped)
        }

        private fun seasonNumbers(seasons: List<MediaItem>, episodes: List<MediaItem>): List<Int> {
            val fromEpisodes = episodes.mapNotNull { it.seasonIndex }.toSet()
            val fromSeasons = seasons.mapNotNull { it.resolvedSeasonNumber }.toSet()
            val numbers = if (fromEpisodes.isNotEmpty()) fromEpisodes else fromSeasons
            return numbers.sortedWith(compareBy { if (it == 0) Int.MAX_VALUE else it })
        }

        private fun seasonTitle(number: Int): String = if (number == 0) "Specials" else "Season $number"
    }
}

@Serializable
data class CreditPerson(
    val id: String,
    val name: String,
    val roleLabel: String,
    val imageTag: String? = null,
    val imageUrl: String? = null,
    val overview: String? = null,
    val birthYear: Int? = null,
    /** Jellyfin/Emby person Type rank; 1 is Director (matches iOS `CreditPerson.rank`). */
    val rank: Int = 8,
)

@Serializable
data class HomeSection(
    val id: String,
    val title: String,
    val style: HomeRowStyle = HomeRowStyle.Portrait,
    val items: List<MediaItem> = emptyList(),
)

@Serializable
data class HomeFeed(
    val featured: List<MediaItem> = emptyList(),
    val continueWatching: List<MediaItem> = emptyList(),
    val nextUp: List<MediaItem> = emptyList(),
    val recentMovies: List<MediaItem> = emptyList(),
    val recentShows: List<MediaItem> = emptyList(),
    val upcoming: List<MediaItem> = emptyList(),
    val recommendations: List<HomeSection> = emptyList(),
    val collections: List<MediaItem> = emptyList(),
    val genres: List<MediaItem> = emptyList(),
    val recentlyWatched: List<MediaItem> = emptyList(),
    /** Named filter shelves (`custom-<id>`); empty when the user has none. */
    val customRows: List<HomeSection> = emptyList(),
)

@Serializable
data class TitleMoreRow(val label: String, val value: String)

@Serializable
data class TitleMoreLink(val name: String, val url: String)

@Serializable
data class TitleMoreInfo(
    val information: List<TitleMoreRow> = emptyList(),
    val languages: List<TitleMoreRow> = emptyList(),
    val file: List<TitleMoreRow> = emptyList(),
    val links: List<TitleMoreLink> = emptyList(),
    val accessibilityNote: String? = null,
) {
    val hasDetails: Boolean
        get() = information.isNotEmpty() || languages.isNotEmpty() || file.isNotEmpty() || links.isNotEmpty()

    companion object {
        fun fromItem(item: MediaItem): TitleMoreInfo {
            val rows = buildList {
                item.year?.let { add(TitleMoreRow("Released", it.toString())) }
                item.runtimeLabel?.let { add(TitleMoreRow("Run Time", it)) }
                item.officialRating?.takeIf { it.isNotBlank() }?.let { add(TitleMoreRow("Rated", it)) }
                if (item.genres.isNotEmpty()) add(TitleMoreRow("Genres", item.genres.joinToString(", ")))
            }
            return TitleMoreInfo(information = rows)
        }
    }
}

@Serializable
data class TitleCollection(
    val collection: MediaItem,
    val items: List<MediaItem>,
)

@Serializable
data class TitleDetail(
    val item: MediaItem,
    val seasons: List<MediaItem> = emptyList(),
    val episodes: List<MediaItem> = emptyList(),
    val related: List<MediaItem> = emptyList(),
    val trailers: List<TitleTrailer> = emptyList(),
    val moreInfo: TitleMoreInfo = TitleMoreInfo(),
    val collections: List<TitleCollection> = emptyList(),
    val additionalParts: List<MediaItem> = emptyList(),
    /** For a YouTube channel or video: the channel and its videos, newest first. */
    val channel: MediaItem? = null,
    val channelVideos: List<MediaItem> = emptyList(),
    /** For a Jellyfin collection: its titles in release order. */
    val collectionItems: List<MediaItem> = emptyList(),
)

@Serializable
data class TitleTrailer(
    val id: String,
    val title: String,
    val caption: String,
    val watchUrl: String? = null,
    val thumbnailUrl: String? = null,
    val localItem: MediaItem? = null,
)

data class PlaybackPlan(
    val item: MediaItem,
    val streamUrl: String,
    val playSessionId: String?,
    val mediaSourceId: String?,
    val method: PlaybackMethod,
    val container: String?,
    val videoCodec: String?,
    val startTimeSeconds: Double,
    val headers: Map<String, String> = emptyMap(),
    val clientOwnsPlayhead: Boolean = false,
    val chapters: List<PlaybackChapter> = emptyList(),
    val externalSubtitles: List<ExternalSubtitle> = emptyList(),
    /** Bitrate cap this stream was requested at; null for local files. */
    val appliedBitrate: Int? = null,
    /** Source file bitrate when the server reports it. */
    val sourceBitrate: Int? = null,
    /** Audio stream Jellyfin chose for this user; null leaves it to the player. */
    val audioChoice: TrackChoice? = null,
    /** Subtitle stream Jellyfin chose for this user. */
    val subtitleChoice: TrackChoice? = null,
    /** True when the server resolved the user's subtitle settings to no subtitles at all. */
    val subtitlesOff: Boolean = false,
    val trickplay: TrickplayInfo? = null,
    /** Roku BIF scrub previews, for servers that have no trickplay tiles. */
    val bifUrl: String? = null,
)

data class TrickplayInfo(
    val width: Int,
    val interval: Double,
    val thumbnailCount: Int,
    val tileWidth: Int,
    val tileHeight: Int,
    val thumbnailWidth: Int,
    val thumbnailHeight: Int,
    val mediaSourceId: String?,
) {
    val thumbnailsPerTile: Int get() = max(1, tileWidth * tileHeight)

    fun thumbnailIndex(at: Double): Int {
        if (interval <= 0) return 0
        return min(max(0, floor(at / interval).toInt()), max(0, thumbnailCount - 1))
    }

    fun tileIndex(at: Double): Int = thumbnailIndex(at) / thumbnailsPerTile

    fun cell(at: Double): Pair<Int, Int> {
        val local = thumbnailIndex(at) % thumbnailsPerTile
        return (local % max(tileWidth, 1)) to (local / max(tileWidth, 1))
    }
}

/**
 * A stream Jellyfin's user settings (preferred language, play default audio track, subtitle
 * mode) selected. The player cannot see Jellyfin's stream indices, so this carries the track's
 * position among streams of its type plus its language, and the sideload id for a subtitle file.
 */
data class TrackChoice(
    val ordinal: Int,
    val language: String?,
    val externalId: String? = null,
)

data class PlaybackChapter(val startSeconds: Double, val name: String)

/** A subtitle file the server delivers beside the stream (saved from Open Subtitles, or extracted for a transcode). */
data class ExternalSubtitle(
    val url: String,
    val mimeType: String,
    val language: String?,
    val title: String,
    /** Stable id handed to the player so the chosen file can be found among its text tracks. */
    val id: String? = null,
)
