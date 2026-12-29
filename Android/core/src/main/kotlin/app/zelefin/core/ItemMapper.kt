package app.zelefin.core

data class JellyfinStreamSnapshot(
    val type: String,
    val videoRange: String? = null,
    val codec: String? = null,
    val channels: Int? = null,
    val width: Int? = null,
    val height: Int? = null,
    val isDefault: Boolean = false,
    val title: String? = null,
    val displayTitle: String? = null,
    val channelLayout: String? = null,
)

data class JellyfinItemSnapshot(
    val id: String? = null,
    val name: String? = null,
    val type: String? = null,
    val overview: String? = null,
    val productionYear: Int? = null,
    val runTimeTicks: Long? = null,
    val officialRating: String? = null,
    val genres: List<String> = emptyList(),
    val seriesName: String? = null,
    val seriesId: String? = null,
    val indexNumber: Int? = null,
    val parentIndexNumber: Int? = null,
    val playbackPositionTicks: Long = 0,
    val unplayedItemCount: Int? = null,
    val played: Boolean = false,
    val favorite: Boolean = false,
    val likes: Boolean? = null,
    val watchlisted: Boolean = false,
    val primaryImageTag: String? = null,
    val imageTags: Map<String, String> = emptyMap(),
    val backdropImageTags: List<String> = emptyList(),
    val parentBackdropItemId: String? = null,
    val parentThumbItemId: String? = null,
    val parentThumbImageTag: String? = null,
    val parentLogoItemId: String? = null,
    val parentLogoImageTag: String? = null,
    val seriesThumbImageTag: String? = null,
    val parentPrimaryImageItemId: String? = null,
    val parentPrimaryImageTag: String? = null,
    val seriesPrimaryImageTag: String? = null,
    val communityRating: Double? = null,
    val criticRating: Double? = null,
    val providerIds: Map<String, String> = emptyMap(),
    val people: List<CreditPerson> = emptyList(),
    val streams: List<JellyfinStreamSnapshot> = emptyList(),
    val width: Int? = null,
    val height: Int? = null,
    val premiereDate: String? = null,
    val mediaSourceId: String? = null,
    val versions: List<MediaVersion> = emptyList(),
)

object ItemMapper {
    const val TUBE_ARCHIVIST_PROVIDER = "TubeArchivist"

    fun mediaItem(snapshot: JellyfinItemSnapshot, queueKind: PlaybackQueueKind = PlaybackQueueKind.Resume): MediaItem? {
        val id = snapshot.id ?: return null
        val name = snapshot.name ?: return null
        val kind = kind(snapshot.type) ?: return null
        val ownPrimary = snapshot.primaryImageTag ?: snapshot.imageTags["Primary"] ?: snapshot.imageTags["primary"]
        val borrowedStill = kind == MediaKind.LiveTV && ownPrimary == null
        val stillItemId = if (borrowedStill) snapshot.parentPrimaryImageItemId ?: snapshot.seriesId else null
        val stillTag = ownPrimary ?: if (borrowedStill) {
            snapshot.parentPrimaryImageTag ?: snapshot.seriesPrimaryImageTag
        } else {
            null
        }
        val width = snapshot.width ?: snapshot.streams.firstOrNull { it.type.equals("Video", true) }?.width
        val height = snapshot.height ?: snapshot.streams.firstOrNull { it.type.equals("Video", true) }?.height
        return MediaItem(
            id = id,
            name = name,
            kind = kind,
            overview = snapshot.overview?.trim()?.ifEmpty { null },
            year = snapshot.productionYear,
            runtime = snapshot.runTimeTicks?.let(TickClock::seconds),
            officialRating = snapshot.officialRating,
            genres = snapshot.genres,
            seriesName = snapshot.seriesName,
            seasonIndex = if (kind == MediaKind.Season) snapshot.indexNumber else snapshot.parentIndexNumber,
            episodeIndex = if (kind == MediaKind.Episode) snapshot.indexNumber else null,
            playbackPosition = TickClock.seconds(snapshot.playbackPositionTicks),
            unplayedCount = snapshot.unplayedItemCount,
            isPlayed = snapshot.played,
            primaryImageTag = stillTag,
            thumbImageTag = snapshot.imageTags["Thumb"] ?: snapshot.imageTags["Screenshot"],
            backdropImageTag = snapshot.backdropImageTags.firstOrNull(),
            backdropImageTags = snapshot.backdropImageTags,
            logoImageTag = snapshot.imageTags["Logo"],
            parentBackdropItemId = snapshot.parentBackdropItemId,
            parentThumbItemId = snapshot.parentThumbItemId,
            parentThumbImageTag = snapshot.parentThumbImageTag,
            parentLogoItemId = snapshot.parentLogoItemId,
            parentLogoImageTag = snapshot.parentLogoImageTag,
            seriesThumbImageTag = snapshot.seriesThumbImageTag,
            seriesId = snapshot.seriesId,
            imageItemId = stillItemId,
            queueKind = queueKind,
            videoRange = videoRange(snapshot.streams),
            audioFormat = audioFormat(snapshot.streams),
            communityRating = snapshot.communityRating,
            tmdbId = tmdbId(snapshot.providerIds),
            tvdbId = providerId(snapshot.providerIds, "tvdb")?.toIntOrNull(),
            imdbId = providerId(snapshot.providerIds, "imdb")?.takeIf { it.startsWith("tt") },
            criticRating = snapshot.criticRating,
            videoResolution = videoResolution(width, height),
            hasClosedCaptions = snapshot.streams.any { it.type.equals("Subtitle", true) },
            hasAudioDescription = hasAudioDescription(snapshot.streams),
            isFavorite = snapshot.favorite,
            likes = snapshot.likes,
            isWatchlisted = snapshot.watchlisted,
            mediaSourceId = snapshot.mediaSourceId,
            versions = snapshot.versions,
            people = snapshot.people,
            premiereDate = snapshot.premiereDate,
            bannerImageTag = snapshot.imageTags["Banner"],
            youTubeId = snapshot.providerIds.entries
                .firstOrNull { it.key.equals(TUBE_ARCHIVIST_PROVIDER, true) }
                ?.value?.trim()?.takeIf { it.isNotEmpty() },
        )
    }

    fun kind(type: String?): MediaKind? = when (type?.lowercase()) {
        "movie" -> MediaKind.Movie
        "series" -> MediaKind.Series
        "season" -> MediaKind.Season
        "episode" -> MediaKind.Episode
        "boxset" -> MediaKind.Collection
        "genre" -> MediaKind.Genre
        "playlist" -> MediaKind.Playlist
        "tvchannel", "livetvprogram", "tvprogram" -> MediaKind.LiveTV
        "recording", "video" -> MediaKind.Movie
        "book" -> MediaKind.Book
        "photo" -> MediaKind.Photo
        "photoalbum" -> MediaKind.Collection
        "collectionfolder", "userview", "userrootfolder", "aggregatefolder", "basepluginfolder" -> null
        null -> null
        else -> MediaKind.Unknown
    }

    /** Jellyfin and Emby spell provider keys differently ("Imdb", "IMDB"), so letters are compared only. */
    fun providerId(providerIds: Map<String, String>, key: String): String? =
        providerIds.entries.firstOrNull { (name, _) -> name.lowercase().filter(Char::isLetter) == key }
            ?.value?.trim()?.takeIf { it.isNotEmpty() }

    fun tmdbId(providerIds: Map<String, String>): Int? {
        val raw = providerIds.entries.firstOrNull { it.key.equals("Tmdb", true) }?.value ?: return null
        return raw.trim().toIntOrNull()
    }

    private fun videoRange(streams: List<JellyfinStreamSnapshot>): VideoRange {
        val raw = streams.firstOrNull { it.type.equals("Video", true) }?.videoRange?.lowercase().orEmpty()
        return when {
            raw.contains("dolbyvision") || raw.contains("dovi") -> VideoRange.DolbyVision
            raw.contains("hdr10+") || raw.contains("hdr10plus") -> VideoRange.Hdr10Plus
            raw.contains("hlg") -> VideoRange.Hlg
            raw.contains("hdr") -> VideoRange.Hdr10
            else -> VideoRange.Sdr
        }
    }

    private fun audioFormat(streams: List<JellyfinStreamSnapshot>): AudioFormat {
        val audio = streams.filter { it.type.equals("Audio", true) }
        val joined = audio.joinToString(" ") { stream ->
            listOfNotNull(stream.codec, stream.channelLayout, stream.title, stream.displayTitle).joinToString(" ")
        }.lowercase()
        if (joined.contains("atmos") || joined.contains("joc")) return AudioFormat.Atmos
        if (audio.any { (it.channels ?: 0) >= 6 }) return AudioFormat.Surround
        if (audio.isEmpty()) return AudioFormat.Unknown
        return AudioFormat.Stereo
    }

    private fun hasAudioDescription(streams: List<JellyfinStreamSnapshot>): Boolean =
        streams.any { stream ->
            stream.type.equals("Audio", true) &&
                listOfNotNull(stream.title, stream.displayTitle).joinToString(" ").lowercase().let { blob ->
                    blob.contains("audio description") || blob.contains("described") ||
                        blob.contains("ad -") || blob.startsWith("ad ") || blob.contains(" visually")
                }
        }

    private fun videoResolution(width: Int?, height: Int?): VideoResolution {
        val edge = maxOf(width ?: 0, height ?: 0)
        return when {
            edge >= 3800 -> VideoResolution.FourK
            edge >= 1200 -> VideoResolution.Hd
            edge > 0 -> VideoResolution.Sd
            else -> VideoResolution.Unknown
        }
    }
}

/** Credit wording and order shared by every server's person list. */
object CreditRoles {
    fun label(type: String): String = when (type.lowercase()) {
        "director" -> "Director"
        "writer" -> "Writer"
        "producer" -> "Producer"
        "creator" -> "Creator"
        "composer" -> "Composer"
        "gueststar" -> "Guest Star"
        else -> "Cast"
    }

    fun rank(type: String): Int = when (type.lowercase()) {
        "actor", "gueststar" -> 0
        "director" -> 1
        "creator" -> 2
        "writer" -> 3
        "producer" -> 4
        "composer" -> 5
        else -> 8
    }

    /** Crew keeps a stable Type label; cast keeps the character `Role` when present. */
    fun displayLabel(type: String, role: String?): String {
        val kind = type.lowercase()
        if (kind in setOf("director", "creator", "writer", "producer", "composer")) {
            return label(type)
        }
        val trimmed = role?.trim().orEmpty()
        if (trimmed.isNotEmpty()) return trimmed
        return label(type)
    }
}

/**
 * “Directed by …” / “Created by …” for the title page, matching iOS `TitleDirectors`.
 * Series use Jellyfin `Creator`; movies use `Director`.
 */
object TitleDirectors {
    data class Byline(val label: String, val people: List<CreditPerson>) {
        val lineText: String?
            get() {
                val names = people.map { it.name }
                if (names.isEmpty()) return null
                return when (names.size) {
                    1 -> "$label ${names[0]}"
                    2 -> "$label ${names[0]} and ${names[1]}"
                    else -> "$label ${names.dropLast(1).joinToString(", ")}, and ${names.last()}"
                }
            }
    }

    fun people(people: List<CreditPerson>): List<CreditPerson> =
        byline(people, MediaKind.Movie)?.people.orEmpty()

    fun directors(people: List<CreditPerson>): List<CreditPerson> = matching(people, ::isDirector)

    fun creators(people: List<CreditPerson>): List<CreditPerson> = matching(people, ::isCreator)

    fun names(people: List<CreditPerson>): List<String> = people(people).map { it.name }

    fun line(people: List<CreditPerson>): String? = byline(people, MediaKind.Movie)?.lineText

    fun byline(people: List<CreditPerson>, itemKind: MediaKind): Byline? {
        val directors = directors(people)
        val creators = creators(people)
        return when (itemKind) {
            MediaKind.Series, MediaKind.Season -> when {
                creators.isNotEmpty() -> Byline("Created by", creators)
                directors.isNotEmpty() -> Byline("Directed by", directors)
                else -> null
            }
            else -> when {
                directors.isNotEmpty() -> Byline("Directed by", directors)
                creators.isNotEmpty() -> Byline("Created by", creators)
                else -> null
            }
        }
    }

    private fun matching(
        people: List<CreditPerson>,
        matches: (CreditPerson) -> Boolean,
    ): List<CreditPerson> {
        val seen = linkedSetOf<String>()
        val out = mutableListOf<CreditPerson>()
        for (person in people) {
            if (!matches(person)) continue
            val name = person.name.trim()
            if (name.isEmpty() || !seen.add(name.lowercase())) continue
            out += person
        }
        return out
    }

    private fun isDirector(person: CreditPerson): Boolean {
        if (person.rank == 1) return true
        return roleMatches(person.roleLabel, "director")
    }

    private fun isCreator(person: CreditPerson): Boolean {
        if (person.rank == 2) return true
        return roleMatches(person.roleLabel, "creator")
    }

    private fun roleMatches(roleLabel: String, stem: String): Boolean {
        val role = roleLabel.trim().lowercase()
        if (role.isEmpty()) return false
        // "Director", "Director of …", "Film Director", and hyphenated "Co-Director".
        return role == stem ||
            role.startsWith(stem) ||
            role.endsWith(" $stem") ||
            role.contains(" $stem") ||
            role.endsWith("-$stem") ||
            role.contains("-$stem")
    }
}

object ArtworkUrls {
    const val POSTER_MAX_HEIGHT = 420

    fun requestsPrimary(kind: MediaKind, tag: String?): Boolean =
        tag != null || kind == MediaKind.Series || kind == MediaKind.Collection || kind == MediaKind.Photo ||
            kind == MediaKind.Playlist || kind == MediaKind.LiveTV || kind == MediaKind.Genre

    fun primary(base: String, item: MediaItem, token: String?, maxHeight: Int = POSTER_MAX_HEIGHT): String? {
        if (item.kind == MediaKind.Genre && item.imageItemId == null) return null
        if (!requestsPrimary(item.kind, item.primaryImageTag)) return null
        return image(base, item.artworkItemId, "Primary", item.primaryImageTag, token, maxHeight = maxHeight, format = "jpg")
    }

    fun backdrop(base: String, item: MediaItem, token: String?, maxWidth: Int, allowPosterFallback: Boolean = true): String? {
        if (item.backdropUrl != null) return item.backdropUrl
        if (item.backdropImageTag != null) {
            return image(base, item.artworkItemId, "Backdrop", item.backdropImageTag, token, maxWidth = maxWidth, format = "jpg")
        }
        if (item.parentBackdropItemId != null) {
            return image(base, item.parentBackdropItemId, "Backdrop", null, token, maxWidth = maxWidth, format = "jpg")
        }
        if (allowPosterFallback) return item.posterUrl ?: primary(base, item, token, maxHeight = maxWidth)
        return null
    }

    fun thumb(base: String, item: MediaItem, token: String?, maxWidth: Int): String? {
        if (item.thumbImageTag != null) {
            return image(base, item.artworkItemId, "Thumb", item.thumbImageTag, token, maxWidth = maxWidth, format = "jpg")
        }
        if (item.parentThumbItemId != null) {
            return image(base, item.parentThumbItemId, "Thumb", item.parentThumbImageTag, token, maxWidth = maxWidth, format = "jpg")
        }
        if (item.seriesId != null && item.seriesThumbImageTag != null) {
            return image(base, item.seriesId, "Thumb", item.seriesThumbImageTag, token, maxWidth = maxWidth, format = "jpg")
        }
        // An untagged Thumb 404s for most episodes and series, and a failed request
        // hides the backdrop or poster that does exist.
        return null
    }

    fun person(base: String, person: CreditPerson, token: String?): String? {
        person.imageUrl?.let { return it }
        if (person.id.isBlank()) return null
        return image(base, person.id, "Primary", person.imageTag, token, maxHeight = 360, format = "jpg")
    }

    fun logo(base: String, item: MediaItem, token: String?, maxHeight: Int = 240): String? {
        if (item.logoUrl != null) return item.logoUrl
        if (item.logoImageTag != null) {
            return image(base, item.id, "Logo", item.logoImageTag, token, maxHeight = maxHeight, format = "png")
        }
        if (item.parentLogoItemId != null) {
            return image(base, item.parentLogoItemId, "Logo", item.parentLogoImageTag, token, maxHeight = maxHeight, format = "png")
        }
        return null
    }

    fun image(
        base: String,
        itemId: String,
        type: String,
        tag: String?,
        token: String?,
        maxHeight: Int? = null,
        maxWidth: Int? = null,
        format: String? = null,
    ): String? {
        val query = mutableListOf("quality=90")
        if (format != null) query += "format=$format"
        if (maxHeight != null) query += "maxHeight=$maxHeight"
        if (maxWidth != null) query += "maxWidth=$maxWidth"
        if (!tag.isNullOrEmpty()) query += "tag=$tag"
        if (!token.isNullOrEmpty()) query += "api_key=$token"
        return ServerUrl.resolve(base, "/Items/$itemId/Images/$type?${query.joinToString("&")}")
    }

    fun trickplayTile(
        base: String,
        itemId: String,
        info: TrickplayInfo,
        time: Double,
        token: String?,
    ): String? {
        val query = mutableListOf("quality=90")
        if (!info.mediaSourceId.isNullOrBlank()) query += "mediaSourceId=${info.mediaSourceId}"
        if (!token.isNullOrEmpty()) query += "api_key=$token"
        return ServerUrl.resolve(base, "/Videos/$itemId/Trickplay/${info.width}/${info.tileIndex(time)}.jpg?${query.joinToString("&")}")
    }
}
