package app.zelefin.client.evey

import app.zelefin.client.CatalogVideoKind
import android.content.Context
import app.zelefin.client.BuildConfig
import app.zelefin.client.CatalogBrowseQuery
import app.zelefin.client.CatalogFilterChoice
import app.zelefin.client.CatalogFilterOptions
import app.zelefin.client.CatalogSortField
import app.zelefin.client.CatalogStatusFilter
import app.zelefin.client.LibraryCounts
import app.zelefin.client.LibraryGenre
import app.zelefin.client.assignGenreCovers
import app.zelefin.client.fillMissingGenreCovers
import app.zelefin.client.LibraryKind
import app.zelefin.client.LibraryRoom
import app.zelefin.client.SearchHit
import app.zelefin.client.SearchHitKind
import app.zelefin.client.WatchPerson
import app.zelefin.client.WatchRecord
import app.zelefin.client.jellyfin.JellyfinLibrary
import app.zelefin.client.jellyfin.JellyfinScope
import app.zelefin.client.network.GatewayCredentials
import app.zelefin.client.plugins.JellyfinTmdbCatalog
import app.zelefin.client.session.SessionVault
import app.zelefin.core.HomeRowStyle
import app.zelefin.core.HomeSection
import app.zelefin.core.AudioFormat
import app.zelefin.core.CreditPerson
import app.zelefin.core.HomeFeed
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import app.zelefin.core.PlaybackChapter
import app.zelefin.core.PlaybackMethod
import app.zelefin.core.PlaybackPlan
import app.zelefin.core.PlaybackQueueKind
import app.zelefin.core.PlaybackResumePolicy
import app.zelefin.core.TitleDetail
import app.zelefin.core.TitleTrailer
import app.zelefin.core.TrailerLinks
import app.zelefin.core.VideoRange
import app.zelefin.core.VideoResolution
import app.zelefin.core.ZelefinException
import app.zelefin.core.arr
import app.zelefin.core.bool
import app.zelefin.core.dbl
import app.zelefin.core.int
import app.zelefin.core.obj
import app.zelefin.core.objects
import app.zelefin.core.str
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import org.jellyfin.sdk.model.api.BaseItemKind

/** The Evey counterpart of [JellyfinLibrary] for what Zelefin shows and plays. */
class EveyLibrary(
    context: Context,
    baseUrl: String,
    accessToken: String = "",
    refreshToken: String = "",
    val profileId: String = "",
    deviceId: String = SessionVault(context.applicationContext).deviceId,
    onTokens: (EveyTokens) -> Unit = {},
) {
    val watchRoom by lazy { EveyWatchRoom(api) }

    /** Approves a Quick Connect code shown on another device. */
    suspend fun authorizeQuickConnect(code: String) {
        api.post("/api/v1/auth/quick-connect/authorize", buildJsonObject { put("code", code) })
    }

    val api = EveyApi(baseUrl, accessToken, refreshToken, profileId.ifBlank { null }, deviceId, onTokens)
    private val deviceName = JellyfinLibrary.reportedDeviceName(context)
    private val seriesBySeason = ConcurrentHashMap<String, String>()

    val serverUrl: String get() = api.baseUrl

    // MARK: Mapping

    private fun art(id: String, type: String, width: Int?): String =
        api.url("/api/v1/media/$id/artwork/$type", listOf("w" to width?.toString()))

    private fun seconds(value: kotlinx.serialization.json.JsonElement?): Double? {
        val millis = (value as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull() ?: return null
        return if (millis > 0) millis / 1000 else null
    }

    private fun kind(type: String?): MediaKind? = when (type) {
        "MEDIA_ITEM_TYPE_MOVIE" -> MediaKind.Movie
        "MEDIA_ITEM_TYPE_SERIES" -> MediaKind.Series
        "MEDIA_ITEM_TYPE_SEASON" -> MediaKind.Season
        "MEDIA_ITEM_TYPE_EPISODE" -> MediaKind.Episode
        else -> null
    }

    private fun streams(raw: JsonObject, type: String) = raw.objects("streams").filter { it.str("type") == type }

    private fun item(raw: JsonObject, seriesId: String? = null, queue: PlaybackQueueKind = PlaybackQueueKind.Resume, favorites: Set<String> = emptySet()): MediaItem? {
        val id = raw.str("id") ?: return null
        val kind = kind(raw.str("type")) ?: return null
        val user = raw.obj("userData")
        val video = streams(raw, "MEDIA_STREAM_TYPE_VIDEO")
        val audio = streams(raw, "MEDIA_STREAM_TYPE_AUDIO")
        val width = video.firstOrNull()?.int("width") ?: 0
        val episode = kind == MediaKind.Episode
        val tmdb = raw.obj("providerIds")?.str("tmdb")?.toIntOrNull()
        return MediaItem(
            id = id,
            name = raw.str("title").orEmpty(),
            kind = kind,
            overview = raw.str("overview"),
            year = raw.int("year"),
            runtime = seconds(raw["durationMs"]) ?: seconds(user?.get("durationMs")),
            officialRating = raw.str("officialRating"),
            genres = raw.arr("genres")?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty(),
            seriesName = raw.str("seriesTitle"),
            seasonIndex = if (kind == MediaKind.Season) raw.int("indexNumber") else if (episode) raw.int("seasonIndexNumber") else null,
            episodeIndex = if (episode) raw.int("indexNumber") else null,
            playbackPosition = seconds(user?.get("positionMs")) ?: 0.0,
            isPlayed = user?.bool("played") == true,
            seriesId = when (kind) {
                MediaKind.Season -> seriesId ?: raw.str("parentId")
                MediaKind.Episode -> seriesId
                else -> null
            },
            queueKind = queue,
            videoRange = when (video.firstOrNull()?.str("colorTransfer")) {
                "smpte2084" -> VideoRange.Hdr10
                "arib-std-b67" -> VideoRange.Hlg
                else -> VideoRange.Sdr
            },
            audioFormat = when {
                audio.any { it.str("title").orEmpty().contains("atmos", ignoreCase = true) } -> AudioFormat.Atmos
                (audio.maxOfOrNull { it.int("channels") ?: 0 } ?: 0) > 2 -> AudioFormat.Surround
                audio.isNotEmpty() -> AudioFormat.Stereo
                else -> AudioFormat.Unknown
            },
            communityRating = raw.dbl("communityRating"),
            tmdbId = tmdb,
            imdbId = raw.obj("providerIds")?.str("imdb"),
            tvdbId = raw.obj("providerIds")?.str("thetvdb")?.toIntOrNull(),
            videoResolution = when {
                width >= 3000 -> VideoResolution.FourK
                width >= 1200 -> VideoResolution.Hd
                width > 0 -> VideoResolution.Sd
                else -> VideoResolution.Unknown
            },
            isFavorite = id in favorites,
            // Evey keeps an episode's picture under "backdrop"; its "still" route is always empty.
            posterUrl = art(id, if (episode) "backdrop" else "poster", 400),
            backdropUrl = art(id, "backdrop", 1280),
            // Evey answers an empty 204 for a title with no logo, so only point at the ones it lists.
            logoUrl = if (raw.objects("artwork").any { it.str("type") == "ARTWORK_TYPE_LOGO" }) art(id, "logo", 720) else null,
            premiereDate = raw.str("premiereDate"),
        )
    }

    private suspend fun favoriteIds(): Set<String> =
        runCatching { api.get("/api/v1/favorites").objects("items").mapNotNull { it.str("mediaItemId") ?: it.str("id") }.toSet() }
            .getOrDefault(emptySet())

    // Evey has no watchlist of its own, so Zelefin keeps one as a manual playlist named "Watchlist".
    private var watchlistPlaylist: String? = null

    private suspend fun watchlistPlaylistId(create: Boolean): String? {
        watchlistPlaylist?.let { return it }
        val found = runCatching { api.get("/api/v1/playlists").objects("playlists") }.getOrDefault(emptyList())
            .firstOrNull { it.str("name")?.equals("watchlist", ignoreCase = true) == true }?.str("id")
        if (found != null) return found.also { watchlistPlaylist = it }
        if (!create) return null
        val made = runCatching {
            api.post("/api/v1/playlists", buildJsonObject { put("name", "Watchlist"); put("type", "PLAYLIST_TYPE_MANUAL") }).str("id")
        }.getOrNull()
        return made?.also { watchlistPlaylist = it }
    }

    private suspend fun watchlistOrder(): List<String> {
        val playlist = watchlistPlaylistId(create = false) ?: return emptyList()
        return runCatching { api.get("/api/v1/playlists/$playlist/items").objects("items").mapNotNull { it.str("mediaItemId") } }
            .getOrDefault(emptyList())
    }

    suspend fun watchlistItems(): List<MediaItem> = withContext(Dispatchers.IO) {
        watchlistOrder().map { id -> async { mediaItem(id) } }.awaitAll()
            .filterNotNull()
            .filter { it.kind == MediaKind.Movie || it.kind == MediaKind.Series }
            .map { it.copy(isWatchlisted = true) }
    }

    suspend fun setWatchlisted(itemId: String, watchlisted: Boolean) = withContext(Dispatchers.IO) {
        val playlist = watchlistPlaylistId(create = watchlisted)
            ?: if (watchlisted) throw ZelefinException.server("Evey wouldn't create a Watchlist playlist.") else return@withContext
        if (watchlisted) {
            api.post("/api/v1/playlists/$playlist/items", buildJsonObject { put("mediaItemId", itemId) })
        } else {
            api.expect(api.send("DELETE", "/api/v1/playlists/$playlist/items/$itemId"))
        }
        Unit
    }

    private suspend fun seriesOfSeason(seasonId: String): String? {
        seriesBySeason[seasonId]?.let { return it }
        val parent = runCatching { api.get("/api/v1/media/$seasonId").str("parentId") }.getOrNull() ?: return null
        seriesBySeason[seasonId] = parent
        return parent
    }

    internal suspend fun mapAll(raw: List<JsonObject>, seriesId: String? = null, queue: PlaybackQueueKind = PlaybackQueueKind.Resume): List<MediaItem> {
        val favorites = favoriteIds()
        val watchlist = watchlistOrder().toSet()
        return raw.mapNotNull { row ->
            val series = seriesId ?: if (row.str("type") == "MEDIA_ITEM_TYPE_EPISODE") row.str("parentId")?.let { seriesOfSeason(it) } else null
            item(row, series, queue, favorites)?.let { if (it.id in watchlist) it.copy(isWatchlisted = true) else it }
        }
    }

    /** Pages through `/media`, reporting what has loaded so far. */
    private suspend fun list(
        libraryId: String? = null,
        type: String? = null,
        parentId: String? = null,
        personId: String? = null,
        genre: String? = null,
        sortField: String? = null,
        descending: Boolean = false,
        limit: Int? = null,
        summary: Boolean = true,
        seriesId: String? = null,
        onPage: (List<MediaItem>) -> Unit = {},
    ): List<JsonObject> {
        val all = mutableListOf<JsonObject>()
        var cursor: String? = null
        while (true) {
            val size = limit?.let { minOf(it - all.size, PageSize) } ?: PageSize
            val page = api.get(
                "/api/v1/media",
                listOf(
                    "libraryId" to libraryId, "type" to type, "parentId" to parentId, "personId" to personId, "genre" to genre,
                    "sortField" to sortField,
                    "sortOrder" to sortField?.let { if (descending) "SORT_ORDER_DESC" else "SORT_ORDER_ASC" },
                    "pagination.pageSize" to size.toString(), "pagination.cursor" to cursor,
                    "summary" to if (summary) "true" else null,
                ),
            )
            val items = page.objects("items")
            all += items
            onPage(mapAll(all, seriesId))
            if (limit != null && all.size >= limit) break
            cursor = page.obj("pagination")?.str("nextCursor")?.takeIf { it.isNotBlank() }
            if (cursor == null || items.isEmpty()) break
        }
        return all
    }

    private suspend fun total(libraryId: String?, type: String?): Int =
        runCatching {
            api.get(
                "/api/v1/media",
                listOf("libraryId" to libraryId, "type" to type, "pagination.pageSize" to "1", "summary" to "true"),
            ).obj("pagination")?.int("totalItems") ?: 0
        }.getOrDefault(0)

    // MARK: Libraries and counts

    suspend fun libraries(): List<LibraryRoom> = withContext(Dispatchers.IO) {
        api.get("/api/v1/libraries").objects("libraries").mapNotNull { raw ->
            val id = raw.str("id") ?: return@mapNotNull null
            val kind = when (raw.str("type")) {
                "LIBRARY_TYPE_MOVIES" -> LibraryKind.Movies
                "LIBRARY_TYPE_SHOWS" -> LibraryKind.Shows
                "LIBRARY_TYPE_MUSIC" -> LibraryKind.Music
                "LIBRARY_TYPE_PHOTOS" -> LibraryKind.Photos
                "LIBRARY_TYPE_BOOKS" -> LibraryKind.Books
                else -> LibraryKind.Other
            }
            LibraryRoom(id = id, name = raw.str("name") ?: "Library", kind = kind)
        }
    }

    suspend fun serverCounts(): LibraryCounts = withContext(Dispatchers.IO) {
        coroutineScope {
            val movies = async { total(null, "MEDIA_ITEM_TYPE_MOVIE") }
            val shows = async { total(null, "MEDIA_ITEM_TYPE_SERIES") }
            val episodes = async { total(null, "MEDIA_ITEM_TYPE_EPISODE") }
            LibraryCounts(movies = movies.await(), shows = shows.await(), episodes = episodes.await())
        }
    }

    suspend fun roomCounts(room: LibraryRoom): LibraryCounts = withContext(Dispatchers.IO) {
        when (room.kind) {
            LibraryKind.Movies -> LibraryCounts(movies = total(room.id, "MEDIA_ITEM_TYPE_MOVIE"))
            LibraryKind.Shows -> LibraryCounts(shows = total(room.id, "MEDIA_ITEM_TYPE_SERIES"), episodes = total(room.id, "MEDIA_ITEM_TYPE_EPISODE"))
            else -> LibraryCounts()
        }
    }

    suspend fun previewItems(room: LibraryRoom, limit: Int = 8): List<MediaItem> = withContext(Dispatchers.IO) {
        mapAll(list(libraryId = room.id, type = typeFor(room.kind), sortField = "MEDIA_SORT_FIELD_DATE_ADDED", descending = true, limit = limit))
    }

    private fun typeFor(kind: LibraryKind): String? = when (kind) {
        LibraryKind.Movies -> "MEDIA_ITEM_TYPE_MOVIE"
        LibraryKind.Shows -> "MEDIA_ITEM_TYPE_SERIES"
        else -> null
    }

    suspend fun genres(limit: Int? = null): List<LibraryGenre> = withContext(Dispatchers.IO) {
        val names = libraries().flatMap { room ->
            runCatching { api.get("/api/v1/libraries/${room.id}/genres").arr("genres")?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty() }
                .getOrDefault(emptyList())
        }.distinct().sorted()
        names.let { if (limit != null) it.take(limit) else it }.map { LibraryGenre(id = it, name = it) }
    }

    suspend fun genreCoverItems(genre: String? = null): List<MediaItem> {
        val covers = mutableListOf<MediaItem>()
        val limit = if (genre == null) 100 else 40
        for (type in listOf("MEDIA_ITEM_TYPE_MOVIE", "MEDIA_ITEM_TYPE_SERIES")) {
            covers += runCatching { mapAll(list(type = type, genre = genre, limit = limit)) }.getOrDefault(emptyList())
        }
        return covers
    }

    suspend fun tmdbCatalog(): JellyfinTmdbCatalog = JellyfinTmdbCatalog()

    // MARK: Home

    suspend fun home(hero: JellyfinLibrary.HeroContent = JellyfinLibrary.HeroContent.RecentlyAdded): HomeFeed = withContext(Dispatchers.IO) {
        coroutineScope {
            val resume = async { runCatching { resume() }.getOrDefault(emptyList()) }
            val nextUp = async { runCatching { feed("next-episode", PlaybackQueueKind.NextUp) }.getOrDefault(emptyList()) }
            val rooms = runCatching { libraries() }.getOrDefault(emptyList())
            val recent = rooms.filter { it.kind == LibraryKind.Movies || it.kind == LibraryKind.Shows }.map { room ->
                async { room to runCatching { previewItems(room, 20) }.getOrDefault(emptyList()) }
            }.awaitAll()
            val movies = recent.filter { it.first.kind == LibraryKind.Movies }.flatMap { it.second }
            val shows = recent.filter { it.first.kind == LibraryKind.Shows }.flatMap { it.second }
            val collections = async { runCatching { allCollections().take(24) }.getOrDefault(emptyList()) }
            // Evey ranks titles for the signed-in profile; it shows as one "Recommended for You" row.
            val recommended = async { runCatching { feed("recommended", PlaybackQueueKind.Resume, limit = 20) }.getOrDefault(emptyList()) }
            val genres = async {
                runCatching {
                    val items = genres(limit = 48).take(24).map { MediaItem(id = it.id, name = it.name, kind = MediaKind.Genre) }
                    fillMissingGenreCovers(assignGenreCovers(items, genreCoverItems())) { genre ->
                        genreCoverItems(genre.name)
                    }
                }.getOrDefault(emptyList())
            }
            val watched = async { runCatching { recentlyWatched() }.getOrDefault(emptyList()) }
            val feed = HomeFeed(
                genres = genres.await(),
                recentlyWatched = watched.await(),
                recommendations = recommended.await().takeIf { it.isNotEmpty() }?.let {
                    listOf(HomeSection(id = "recommend-evey", title = "Recommended for You", style = HomeRowStyle.Portrait, items = it))
                }.orEmpty(),
                collections = collections.await(),
                continueWatching = resume.await(),
                nextUp = nextUp.await(),
                recentMovies = movies,
                recentShows = shows,
            )
            feed.copy(featured = JellyfinLibrary.heroItems(feed, hero, emptyList()))
        }
    }

    /** What this profile finished or played lately, newest first, one card per title. */
    private suspend fun recentlyWatched(): List<MediaItem> = coroutineScope {
        val ids = api.get("/api/v1/playback/history", listOf("pagination.pageSize" to "40")).objects("items")
            .mapNotNull { it.str("mediaItemId") }.distinct()
        val raw = ids.map { id -> async { runCatching { api.get("/api/v1/media/$id") }.getOrNull() } }.awaitAll().filterNotNull()
        mapAll(raw).filter { it.kind == MediaKind.Movie || it.kind == MediaKind.Episode }
    }

    private suspend fun resume(): List<MediaItem> {
        val rows = api.get("/api/v1/playback/resume").objects("items")
        return mapAll(rows, queue = PlaybackQueueKind.Resume)
    }

    /** Feed rows carry only what a card shows; the full item is one fetch away. */
    private suspend fun feed(name: String, queue: PlaybackQueueKind, limit: Int = 24): List<MediaItem> = coroutineScope {
        val rows = api.get("/api/v1/feeds/$name").objects("items").take(limit)
        val raw = rows.map { row -> async { row.str("mediaItemId")?.let { runCatching { api.get("/api/v1/media/$it") }.getOrNull() } } }.awaitAll()
        mapAll(raw.filterNotNull(), queue = queue)
    }

    // MARK: Browsing

    suspend fun browse(
        scope: JellyfinScope,
        query: CatalogBrowseQuery = CatalogBrowseQuery(),
        onPage: (List<MediaItem>) -> Unit = {},
    ): List<MediaItem> = withContext(Dispatchers.IO) {
        // A Movies library asks for movies and box sets together; only a box-set-only scope is the Collections page.
        if (scope.kinds.isNotEmpty() && scope.kinds.all { it == BaseItemKind.BOX_SET }) {
            return@withContext allCollections().also(onPage)
        }
        val streamPages = query.isDefault
        val types = scope.kinds.mapNotNull {
            when (it) {
                BaseItemKind.MOVIE -> "MEDIA_ITEM_TYPE_MOVIE"
                BaseItemKind.SERIES -> "MEDIA_ITEM_TYPE_SERIES"
                else -> null
            }
        }.distinct()
        val raw = if (scope.parentId != null && types.size <= 1) {
            list(libraryId = scope.parentId, type = types.firstOrNull(), sortField = "MEDIA_SORT_FIELD_TITLE", onPage = if (streamPages) onPage else { _ -> })
        } else {
            val genre = scope.genreIds.firstOrNull()
            val person = scope.personIds.firstOrNull()
            (types.ifEmpty { listOf(null) }).flatMap { type ->
                list(type = type, genre = genre, personId = person, parentId = scope.parentId.takeIf { types.isEmpty() })
            }
        }
        val mapped = mapAll(raw).filter { it.kind == MediaKind.Movie || it.kind == MediaKind.Series }
        val result = apply(query, mapped)
        onPage(result)
        result
    }

    private fun apply(query: CatalogBrowseQuery, items: List<MediaItem>): List<MediaItem> {
        var result = items
        if (query.genres.isNotEmpty()) result = result.filter { item -> item.genres.any { it in query.genres } }
        if (query.officialRatings.isNotEmpty()) result = result.filter { it.officialRating in query.officialRatings }
        if (query.years.isNotEmpty()) result = result.filter { it.year in query.years }
        if (query.statuses.isNotEmpty()) {
            result = result.filter { item ->
                query.statuses.any { status ->
                    when (status) {
                        CatalogStatusFilter.Played -> item.isPlayed
                        CatalogStatusFilter.Unplayed -> !item.isPlayed
                        CatalogStatusFilter.Favorite -> item.isFavorite
                        CatalogStatusFilter.ContinueWatching -> item.playbackPosition > 0 && !item.isPlayed
                    }
                }
            }
        }
        // Evey reports each title's resolution, so SD, HD and 4K filter here; the other file filters need data it does not send.
        val resolutions = query.videoKinds.filter { it.isResolution }
        if (resolutions.isNotEmpty()) {
            result = result.filter { item ->
                resolutions.any { kind ->
                    when (kind) {
                        CatalogVideoKind.Sd -> item.videoResolution == VideoResolution.Sd
                        CatalogVideoKind.Hd -> item.videoResolution == VideoResolution.Hd
                        else -> item.videoResolution == VideoResolution.FourK
                    }
                }
            }
        }
        if (query.sort == CatalogSortField.Random) return result.shuffled()
        val ordered = when (query.sort) {
            CatalogSortField.CommunityRating -> result.sortedBy { it.communityRating ?: -1.0 }
            CatalogSortField.ReleaseDate -> result.sortedBy { it.year ?: 0 }
            CatalogSortField.Runtime -> result.sortedBy { it.runtime ?: 0.0 }
            CatalogSortField.ParentalRating -> result.sortedBy { it.officialRating.orEmpty() }
            else -> result.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name })
        }
        return if (query.sortAscending) ordered else ordered.reversed()
    }

    suspend fun catalogFilters(scope: JellyfinScope): CatalogFilterOptions = withContext(Dispatchers.IO) {
        val ids = scope.parentId?.let { listOf(it) } ?: libraries().map { it.id }
        val names = ids.flatMap { id ->
            runCatching { api.get("/api/v1/libraries/$id/genres").arr("genres")?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty() }
                .getOrDefault(emptyList())
        }.distinct().sorted()
        CatalogFilterOptions(genres = names.map { CatalogFilterChoice(it, it) })
    }

    suspend fun searchHints(term: String): List<SearchHit> = withContext(Dispatchers.IO) {
        val page = api.get("/api/v1/media/search", listOf("query" to term, "limit" to "40", "summary" to "true"))
        mapAll(page.objects("items")).map { item ->
            SearchHit(
                id = item.id,
                name = item.name,
                subtitle = if (item.kind == MediaKind.Episode) item.seriesName else item.year?.toString(),
                kind = SearchHitKind.Title,
                item = item,
            )
        }
    }

    // MARK: Detail

    suspend fun mediaItem(id: String): MediaItem? = withContext(Dispatchers.IO) {
        knownCollection(id)?.let { return@withContext it }
        runCatching { mapAll(listOf(api.get("/api/v1/media/$id"))).firstOrNull() }.getOrNull()
    }

    suspend fun playableItem(item: MediaItem): MediaItem = withContext(Dispatchers.IO) {
        if (item.kind != MediaKind.Series && item.kind != MediaKind.Season) return@withContext item
        val seriesId = if (item.kind == MediaKind.Season) item.seriesId ?: item.id else item.id
        val episodes = MediaItem.orderedEpisodes(episodes(seriesId))
        val hero = MediaItem.heroPlaybackItem(item, episodes)
        if (hero.kind != MediaKind.Episode) throw ZelefinException.server("This show has no playable episodes.")
        hero
    }

    private suspend fun seasons(seriesId: String): List<MediaItem> {
        val raw = list(parentId = seriesId, summary = false)
        raw.forEach { row -> row.str("id")?.let { seriesBySeason[it] = seriesId } }
        return mapAll(raw, seriesId).filter { it.kind == MediaKind.Season }.sortedBy { it.seasonIndex ?: 0 }
    }

    suspend fun showEpisodes(seriesId: String): List<MediaItem> = withContext(Dispatchers.IO) { episodes(seriesId) }

    private suspend fun episodes(seriesId: String): List<MediaItem> = coroutineScope {
        seasons(seriesId).map { season ->
            async { mapAll(list(parentId = season.id, summary = false), seriesId).filter { it.kind == MediaKind.Episode } }
        }.awaitAll().flatten()
    }

    suspend fun detail(id: String): TitleDetail = withContext(Dispatchers.IO) {
        knownCollection(id)?.let { return@withContext TitleDetail(item = it, collectionItems = collectionMembers(id)) }
        if (isEveyPlaylist(id)) {
            val playlist = playlists().firstOrNull { it.id == id } ?: throw ZelefinException.server("Evey could not find that playlist.")
            val entries = playlistItems(id)
            // Drawn as a collection page, which already lists its titles and plays the first.
            val folder = playlist.copy(kind = MediaKind.Collection, posterUrl = entries.firstOrNull()?.posterUrl, backdropUrl = entries.firstOrNull()?.backdropUrl)
            return@withContext TitleDetail(item = folder, collectionItems = entries)
        }
        val raw = api.get("/api/v1/media/$id")
        val base = mapAll(listOf(raw)).firstOrNull() ?: throw ZelefinException.server("This title could not be read.")
        val people = raw.objects("people").mapNotNull { person ->
            val personId = person.str("id") ?: return@mapNotNull null
            val name = person.str("name") ?: return@mapNotNull null
            CreditPerson(
                id = personId,
                name = name,
                roleLabel = person.str("role") ?: if (person.str("type") == "PERSON_TYPE_DIRECTOR") "Director" else "Cast",
                imageTag = null,
                imageUrl = person.str("thumbUrl"),
                rank = if (person.str("type") == "PERSON_TYPE_DIRECTOR") 1 else 8,
            )
        }
        val item = base.copy(people = people)
        coroutineScope {
            val seasons = async { if (item.kind == MediaKind.Series) runCatching { seasons(id) }.getOrDefault(emptyList()) else emptyList() }
            val episodes = async { if (item.kind == MediaKind.Series) runCatching { episodes(id) }.getOrDefault(emptyList()) else emptyList() }
            val related = async { runCatching { feed("similar/$id", PlaybackQueueKind.Resume, 16) }.getOrDefault(emptyList()) }
            TitleDetail(item = item, seasons = seasons.await(), episodes = episodes.await(), related = related.await(), trailers = trailers(raw))
        }
    }

    /** Evey lists a title's trailers as a site and a key (YouTube or Vimeo), or a plain `url` an admin added. */
    private fun trailers(raw: JsonObject): List<TitleTrailer> {
        val seen = linkedSetOf<String>()
        return raw.objects("trailers")
            .sortedByDescending { it.str("official") == "true" }
            .mapNotNull { entry ->
                val key = entry.str("key").orEmpty()
                val link = when {
                    entry.str("url").orEmpty().isNotBlank() -> entry.str("url")
                    entry.str("site").equals("YouTube", true) && key.isNotBlank() -> "https://www.youtube.com/watch?v=$key"
                    entry.str("site").equals("Vimeo", true) && key.isNotBlank() -> "https://vimeo.com/$key"
                    else -> null
                }
                val kind = entry.str("type")?.takeIf { it.isNotBlank() } ?: "Trailer"
                val title = if (entry.str("official") == "true") "Official $kind" else kind
                TrailerLinks.remote(link, title)?.takeIf { seen.add(it.id) }
            }
    }

    suspend fun person(id: String): CreditPerson? = withContext(Dispatchers.IO) {
        runCatching {
            val raw = api.get("/api/v1/people/$id")
            CreditPerson(id = id, name = raw.str("name").orEmpty(), roleLabel = "", imageTag = null, overview = raw.str("biography"))
        }.getOrNull()
    }

    suspend fun randomTitle(): MediaItem? = withContext(Dispatchers.IO) {
        // Like the other servers: any movie or series, from any of the libraries.
        val room = libraries().filter { it.kind == LibraryKind.Movies || it.kind == LibraryKind.Shows }.randomOrNull() ?: return@withContext null
        val type = if (room.kind == LibraryKind.Movies) "MEDIA_ITEM_TYPE_MOVIE" else "MEDIA_ITEM_TYPE_SERIES"
        mapAll(list(libraryId = room.id, type = type).shuffled().take(1)).firstOrNull()
    }

    // MARK: User data

    suspend fun markPlayed(itemId: String) { api.expect(api.send("POST", "/api/v1/playback/$itemId/watched", json = "{}")) }

    suspend fun markUnplayed(itemId: String) { api.expect(api.send("POST", "/api/v1/playback/$itemId/unwatched", json = "{}")) }

    suspend fun setFavorite(itemId: String, favorite: Boolean) {
        api.expect(api.send(if (favorite) "POST" else "DELETE", "/api/v1/favorites/$itemId", json = if (favorite) "{}" else null))
    }

    /** Evey's history says what was played and when; genres, year and credits come from each title's record. */
    suspend fun watchHistory(): List<WatchRecord> = withContext(Dispatchers.IO) {
        val rows = mutableListOf<JsonObject>()
        var cursor: String? = null
        while (rows.size < 20_000) {
            val page = runCatching {
                api.get(
                    "/api/v1/playback/history",
                    listOf("pagination.pageSize" to "500", "pagination.cursor" to cursor),
                )
            }.getOrNull() ?: break
            val items = page.objects("items")
            rows += items.filter { it.bool("played") == true && !it.str("mediaItemId").isNullOrBlank() }
            cursor = page.obj("pagination")?.str("nextCursor")?.takeIf { it.isNotBlank() }
            if (cursor == null || items.isEmpty()) break
        }
        rows.chunked(8).flatMap { chunk ->
            coroutineScope {
                chunk.map { row ->
                    async {
                        val raw = runCatching { api.get("/api/v1/media/${row.str("mediaItemId")}") }.getOrNull() ?: return@async null
                        val item = item(raw) ?: return@async null
                        if (item.kind != MediaKind.Movie && item.kind != MediaKind.Episode) return@async null
                        val people = raw.objects("people").mapNotNull { person ->
                            val id = person.str("id") ?: return@mapNotNull null
                            val name = person.str("name") ?: return@mapNotNull null
                            val director = person.str("type") == "PERSON_TYPE_DIRECTOR"
                            if (!director && person.str("type") != "PERSON_TYPE_ACTOR" && person.str("type") != null) return@mapNotNull null
                            WatchPerson(id, name, director)
                        }
                        val directors = people.filter { it.isDirector }
                        WatchRecord(
                            id = item.id,
                            title = item.name,
                            isEpisode = item.kind == MediaKind.Episode,
                            seriesId = item.seriesId,
                            seriesName = item.seriesName,
                            runtimeSeconds = item.runtime ?: 0.0,
                            playedAt = row.str("lastPlayedAt")?.let { runCatching { Instant.parse(it) }.getOrNull() },
                            playCount = maxOf(1, row.int("playCount") ?: 1),
                            genres = item.genres,
                            year = item.year,
                            people = directors + people.filter { !it.isDirector }.take(6),
                        )
                    }
                }.awaitAll().filterNotNull()
            }
        }
    }

    // MARK: Playback

    private val sessions = ConcurrentHashMap<String, String>()

    suspend fun playback(
        item: MediaItem,
        audioStreamIndex: Int? = null,
        subtitleStreamIndex: Int? = null,
        allowDirectPlay: Boolean = true,
        bitrate: Int = JellyfinLibrary.MAX_BITRATE,
    ): PlaybackPlan = withContext(Dispatchers.IO) {
        val resume = if (item.playbackPosition > PlaybackResumePolicy.THRESHOLD) item.playbackPosition else 0.0
        val caps = listOf(
            "videoCodecs" to "h264,hevc",
            "audioCodecs" to "aac,ac3,eac3,mp3,flac,opus",
            "containers" to "mp4,mov,m4v,mkv,webm",
            "maxAudioChannels" to "8",
            "audioTrack" to audioStreamIndex?.toString(),
            "subtitleTrack" to subtitleStreamIndex?.takeIf { it >= 0 }?.toString(),
            "maxBitrate" to bitrate.toString(),
        )
        val info = runCatching { api.get("/api/v1/media/${item.id}/playback-info", caps) }.getOrNull()
        val token = api.post("/api/v1/media/${item.id}/stream-token", query = listOf("purpose" to "native")).str("token")
            ?: throw ZelefinException.missingStreamUrl()
        val direct = allowDirectPlay && info?.str("play_method") == "direct_play"
        val url = if (direct) {
            api.url("/api/v1/media/${item.id}/stream", listOf("token" to token))
        } else {
            api.url(
                "/api/v1/media/${item.id}/hls/master.m3u8",
                caps + listOf("token" to token, "startSec" to resume.takeIf { it > 1 }?.toInt()?.toString()),
            )
        }
        val chapters = runCatching {
            api.get("/api/v1/media/${item.id}/chapters").objects("chapters").map { chapter ->
                PlaybackChapter(seconds(chapter["startMs"]) ?: 0.0, chapter.str("title") ?: chapter.str("name") ?: "Chapter")
            }
        }.getOrDefault(emptyList())
        val session = runCatching {
            api.post(
                "/api/v1/playback/start",
                buildJsonObject {
                    put("mediaItemId", item.id)
                    put("deviceName", deviceName)
                    put("clientName", "Zelefin")
                },
            ).str("id")
        }.getOrNull()
        session?.let { sessions[item.id] = it }
        PlaybackPlan(
            item = item,
            streamUrl = url,
            playSessionId = session,
            mediaSourceId = null,
            method = when {
                direct -> PlaybackMethod.DirectPlay
                info?.str("video_decision") == "transcode" -> PlaybackMethod.Transcode
                else -> PlaybackMethod.Remux
            },
            container = if (direct) null else "m3u8",
            videoCodec = info?.str("video_codec"),
            startTimeSeconds = if (direct) resume else 0.0,
            headers = GatewayCredentials.headers(),
            clientOwnsPlayhead = !direct,
            chapters = chapters,
            appliedBitrate = bitrate,
        )
    }

    suspend fun reportStart(plan: PlaybackPlan, position: Double) = report(plan, position, paused = false)

    suspend fun reportProgress(plan: PlaybackPlan, position: Double, paused: Boolean) = report(plan, position, paused)

    suspend fun reportStop(plan: PlaybackPlan, position: Double) {
        report(plan, position, paused = true)
        val id = plan.playSessionId ?: return
        runCatching { api.post("/api/v1/playback/stop", buildJsonObject { put("sessionId", id) }) }
        sessions.remove(plan.item.id)
    }

    /** A progress report, answered with any command Evey has waiting for this player. */
    suspend fun heartbeat(plan: PlaybackPlan, position: Double, paused: Boolean): String? {
        val id = plan.playSessionId ?: return null
        return runCatching {
            api.post(
                "/api/v1/playback/progress",
                buildJsonObject {
                    put("sessionId", id)
                    put("positionMs", (position * 1000).toLong())
                    put("isPaused", paused)
                },
            ).str("remoteCommand")?.takeIf { it.isNotEmpty() }
        }.getOrNull()
    }

    private suspend fun report(plan: PlaybackPlan, position: Double, paused: Boolean) {
        val id = plan.playSessionId ?: return
        runCatching {
            api.post(
                "/api/v1/playback/progress",
                buildJsonObject {
                    put("sessionId", id)
                    put("positionMs", (position * 1000).toLong())
                    put("isPaused", paused)
                },
            )
        }
    }

    companion object {
        private const val PageSize = 500
    }
}
