import Foundation

/// Catalog, artwork, and playback for an Evey server.
final class EveyLibraryClient: @unchecked Sendable {
    let api: EveyAPI
    /// The signed-in profile's id; watch progress and what is listed follow it.
    let userID: String
    let watchRoom: EveyWatchRoom
    private let lock = NSLock()
    private var seriesBySeason: [String: String] = [:]
    private var favoritesCache: (ids: Set<String>, at: Date)?
    private var watchlistCache: (ids: Set<String>, at: Date)?
    private var watchlistPlaylist: String?
    /// Collections seen so far, and the pictures they carry, which aren't on the media artwork routes.
    private var collectionsByID: [String: MediaItem] = [:]
    private var outsideArtwork: [String: (poster: URL?, backdrop: URL?)] = [:]

    init(api: EveyAPI, userID: String) {
        self.api = api
        self.userID = userID
        watchRoom = EveyWatchRoom(api: api)
    }

    // MARK: Helpers

    private static let pageSize = 500

    private func unsupported(_ what: String = "This") -> ZelefinError {
        ZelefinError.server("\(what) isn't available on Evey yet.")
    }

    private func cachedSeries(for seasonID: String) -> String? {
        lock.withLock { seriesBySeason[seasonID] }
    }

    private func remember(seasonID: String, seriesID: String) {
        lock.withLock { seriesBySeason[seasonID] = seriesID }
    }

    func rememberCollection(_ item: MediaItem) {
        lock.withLock { collectionsByID[item.id] = item }
    }

    func rememberArtwork(id: String, poster: URL?, backdrop: URL?) {
        lock.withLock { outsideArtwork[id] = (poster, backdrop) }
    }

    func knownCollection(_ id: String) -> MediaItem? {
        lock.withLock { collectionsByID[id] }
    }

    private func favoriteIDs() async -> Set<String> {
        if let cached = lock.withLock({ favoritesCache }), Date().timeIntervalSince(cached.at) < 60 {
            return cached.ids
        }
        guard let data = try? await api.data("GET", "/api/v1/favorites"),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["items"] as? [[String: Any]] else { return [] }
        let ids = Set(rows.compactMap { ($0["mediaItemId"] ?? $0["id"]) as? String })
        lock.withLock { favoritesCache = (ids, Date()) }
        return ids
    }

    // MARK: Watchlist
    // Evey has no watchlist of its own, so Zelefin keeps one as a manual playlist named "Watchlist".

    private func watchlistPlaylistID(create: Bool) async -> String? {
        if let known = lock.withLock({ watchlistPlaylist }) { return known }
        if let data = try? await api.data("GET", "/api/v1/playlists"),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rows = object["playlists"] as? [[String: Any]],
           let match = rows.first(where: { ($0["name"] as? String)?.lowercased() == "watchlist" }),
           let id = match["id"] as? String {
            lock.withLock { watchlistPlaylist = id }
            return id
        }
        guard create,
              let body = try? JSONSerialization.data(withJSONObject: ["name": "Watchlist", "type": "PLAYLIST_TYPE_MANUAL"]),
              let data = try? await api.data("POST", "/api/v1/playlists", body: body),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["id"] as? String else { return nil }
        lock.withLock { watchlistPlaylist = id }
        return id
    }

    private func watchlistOrder() async -> [String] {
        guard let playlist = await watchlistPlaylistID(create: false),
              let data = try? await api.data("GET", "/api/v1/playlists/\(playlist)/items"),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["items"] as? [[String: Any]] else { return [] }
        return rows.compactMap { $0["mediaItemId"] as? String }
    }

    private func watchlistIDs() async -> Set<String> {
        if let cached = lock.withLock({ watchlistCache }), Date().timeIntervalSince(cached.at) < 60 {
            return cached.ids
        }
        let ids = Set(await watchlistOrder())
        lock.withLock { watchlistCache = (ids, Date()) }
        return ids
    }

    func mapped(_ raw: [EveyMedia], seriesID: String? = nil, queueKind: PlaybackQueueKind = .resume) async -> [MediaItem] {
        let favorites = await favoriteIDs()
        let watchlist = await watchlistIDs()
        var result: [MediaItem] = []
        for media in raw {
            var series = seriesID
            if series == nil, media.type == "MEDIA_ITEM_TYPE_EPISODE", let season = media.parentId, !season.isEmpty {
                series = await resolveSeries(ofSeason: season)
            }
            guard var item = EveyMapper.item(media, seriesID: series, queueKind: queueKind) else { continue }
            if favorites.contains(item.id) { item.isFavorite = true }
            if watchlist.contains(item.id) { item.isWatchlisted = true }
            result.append(item)
        }
        return result
    }

    private func resolveSeries(ofSeason seasonID: String) async -> String? {
        if let known = cachedSeries(for: seasonID) { return known }
        guard let season = try? await api.decode(EveyMedia.self, "/api/v1/media/\(seasonID)"),
              let parent = season.parentId, !parent.isEmpty else { return nil }
        remember(seasonID: seasonID, seriesID: parent)
        return parent
    }

    /// One page-through of `/media`, reporting each page so a grid can paint early.
    private func listMedia(
        libraryID: String? = nil,
        type: String? = nil,
        parentID: String? = nil,
        personID: String? = nil,
        genre: String? = nil,
        sortField: String? = nil,
        descending: Bool = false,
        limit: Int? = nil,
        summary: Bool = true,
        seriesID: String? = nil,
        onPage: CatalogPageHandler? = nil
    ) async throws -> [EveyMedia] {
        var all: [EveyMedia] = []
        var cursor: String?
        var first = true
        while true {
            let size = limit.map { min($0 - all.count, Self.pageSize) } ?? (first && onPage != nil ? 60 : Self.pageSize)
            first = false
            let page = try await api.decode(EveyMediaPage.self, "/api/v1/media", query: [
                ("libraryId", libraryID),
                ("type", type),
                ("parentId", parentID),
                ("personId", personID),
                ("genre", genre),
                ("sortField", sortField),
                ("sortOrder", sortField == nil ? nil : (descending ? "SORT_ORDER_DESC" : "SORT_ORDER_ASC")),
                ("pagination.pageSize", String(size)),
                ("pagination.cursor", cursor),
                ("summary", summary ? "true" : nil)
            ])
            let items = page.items ?? []
            all.append(contentsOf: items)
            if let onPage {
                let mappedItems = await mapped(all, seriesID: seriesID)
                await onPage(CatalogPageUpdate(items: mappedItems, totalCount: page.pagination?.totalItems))
            }
            if let limit, all.count >= limit { break }
            guard let next = page.pagination?.nextCursor, !next.isEmpty, !items.isEmpty else { break }
            cursor = next
        }
        return all
    }

    private func total(libraryID: String?, type: String?) async -> Int {
        let page = try? await api.decode(EveyMediaPage.self, "/api/v1/media", query: [
            ("libraryId", libraryID), ("type", type), ("pagination.pageSize", "1"), ("summary", "true")
        ])
        return page?.pagination?.totalItems ?? 0
    }

    private func typeFilter(for library: MediaLibrary) -> String? {
        switch library.libraryKind {
        case .movies: "MEDIA_ITEM_TYPE_MOVIE"
        case .shows: "MEDIA_ITEM_TYPE_SERIES"
        default: nil
        }
    }

    /// Filters a fetched list in the app: Evey's list route has no status, rating, or multi-value filters.
    private func apply(_ query: CatalogBrowseQuery, to items: [MediaItem]) -> [MediaItem] {
        var result = items
        if !query.genres.isEmpty {
            result = result.filter { !Set($0.genres).isDisjoint(with: query.genres) }
        }
        if !query.officialRatings.isEmpty {
            result = result.filter { query.officialRatings.contains($0.officialRating ?? "") }
        }
        if !query.years.isEmpty {
            result = result.filter { $0.year.map(query.years.contains) ?? false }
        }
        if !query.statuses.isEmpty {
            result = result.filter { item in
                query.statuses.contains { status in
                    switch status {
                    case .played: item.isPlayed
                    case .unplayed: !item.isPlayed
                    case .favorite: item.isFavorite
                    case .continueWatching: item.playbackPosition > 0 && !item.isPlayed
                    }
                }
            }
        }
        return query.sorted(result)
    }

    private func browse(
        libraries: [MediaLibrary],
        query: CatalogBrowseQuery,
        onPage: CatalogPageHandler?
    ) async -> [MediaItem] {
        var gathered: [MediaItem] = []
        let stream = libraries.count == 1 && query.isDefault
        for library in libraries {
            let raw = (try? await listMedia(
                libraryID: library.id,
                type: typeFilter(for: library),
                sortField: "MEDIA_SORT_FIELD_TITLE",
                onPage: stream ? onPage : nil
            )) ?? []
            gathered += await mapped(raw)
        }
        let result = apply(query, to: gathered)
        if !stream { await onPage?(CatalogPageUpdate(items: result, totalCount: result.count)) }
        return result
    }

    /// A feed row names an item; the full item is one fetch away.
    private func items(from feed: EveyFeed?, queueKind: PlaybackQueueKind = .resume, limit: Int = 24) async -> [MediaItem] {
        let rows = Array((feed?.items ?? []).prefix(limit))
        var raw: [Int: EveyMedia] = [:]
        await withTaskGroup(of: (Int, EveyMedia?).self) { group in
            for (index, row) in rows.enumerated() {
                group.addTask { (index, try? await self.api.decode(EveyMedia.self, "/api/v1/media/\(row.mediaItemId)")) }
            }
            for await (index, media) in group { raw[index] = media }
        }
        let ordered = rows.indices.compactMap { raw[$0] }
        return await withEpisodeSeries(await mapped(ordered, queueKind: queueKind))
    }

    private func withEpisodeSeries(_ items: [MediaItem]) async -> [MediaItem] { items }

    private func artworkURL(_ id: String, _ type: String, width: Int?) -> URL? {
        if let outside = lock.withLock({ outsideArtwork[id] }) {
            return type == "backdrop" ? outside.backdrop ?? outside.poster : outside.poster
        }
        return api.url("/api/v1/media/\(id)/artwork/\(type)", query: [("w", width.map(String.init))])
    }
}

// MARK: - LibraryServing

extension EveyLibraryClient: LibraryServing {
    func updateServerVersion(_ raw: String?) {}

    // Artwork

    func artworkURL(for item: MediaItem, style: HomeSection.Style) -> URL? {
        if item.kind == .collection, let own = item.posterURL { return own }
        switch style {
        case .portrait, .ranked, .labeledPortrait:
            if item.kind == .genre {
                guard let coverID = item.imageItemID else { return nil }
                return artworkURL(coverID, "poster", width: 400)
            }
            return artworkURL(item.id, item.kind == .episode ? "backdrop" : "poster", width: 400)
        case .landscape, .replayLandscape:
            if item.kind == .episode { return artworkURL(item.id, "backdrop", width: 640) }
            return artworkURL(item.id, "backdrop", width: 640)
        }
    }

    func programStillURL(for item: MediaItem, channel: MediaItem?) -> URL? { nil }

    func primaryURL(for item: MediaItem, maxHeight: Int) -> URL? {
        if item.kind == .collection, let own = item.posterURL { return own }
        if item.kind == .genre {
            guard let coverID = item.imageItemID else { return nil }
            return artworkURL(coverID, "poster", width: max(200, maxHeight * 2 / 3))
        }
        return artworkURL(item.id, item.kind == .episode ? "backdrop" : "poster", width: max(200, maxHeight * 2 / 3))
    }

    func backdropURL(for item: MediaItem, maxWidth: Int) -> URL? {
        artworkURL(item.id, "backdrop", width: maxWidth)
    }

    func bannerURL(for item: MediaItem, maxWidth: Int) -> URL? { backdropURL(for: item, maxWidth: maxWidth) }

    func logoURL(for item: MediaItem, maxHeight: Int) -> URL? {
        guard item.logoImageTag != nil, item.kind != .collection else { return nil }
        return api.url("/api/v1/media/\(item.id)/artwork/logo", query: [("w", String(max(240, maxHeight * 3)))])
    }

    func userAvatarURL(userID: String, tag: String?) -> URL? { nil }

    func personImageURL(id: String, tag: String?, maxHeight: Int) -> URL? { nil }

    func searchHitImageURL(_ hit: LibrarySearchHit) -> URL? {
        if let url = hit.imageURL { return url }
        guard case let .title(kind) = hit.kind else { return nil }
        return artworkURL(hit.id, kind == .episode ? "backdrop" : "poster", width: 300)
    }

    func cacheableArtworkURLs(for item: MediaItem) -> [URL] {
        [primaryURL(for: item, maxHeight: ArtworkURLBuilder.posterMaxHeight)].compactMap { $0 }
    }

    func chapterImageURL(itemID: String, index: Int, tag: String?) -> URL? { nil }

    func trickplayTileURL(itemID: String, info: TrickplayInfo, time: TimeInterval) -> URL? { nil }

    // Home

    func resumeItemsIgnoringErrors() async -> [MediaItem] {
        guard let data = try? await api.data("GET", "/api/v1/playback/resume"),
              let list = try? EveyAPI.decoder.decode(EveyResumeList.self, from: data) else { return [] }
        var positions: [String: TimeInterval] = [:]
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rows = object["progress"] as? [[String: Any]] {
            for row in rows {
                guard let id = row["mediaItemId"] as? String else { continue }
                if let text = row["positionMs"] as? String, let ms = Double(text) { positions[id] = ms / 1000 }
                if let ms = row["positionMs"] as? Double { positions[id] = ms / 1000 }
            }
        }
        let items = await mapped(list.items ?? [], queueKind: .resume).map { item -> MediaItem in
            guard item.playbackPosition == 0, let position = positions[item.id] else { return item }
            var copy = item
            copy.playbackPosition = position
            return copy
        }
        return await withEpisodeSeries(items)
    }

    func nextUpItemsIgnoringErrors() async -> [MediaItem] {
        let feed = try? await api.decode(EveyFeed.self, "/api/v1/feeds/next-episode")
        return await items(from: feed, queueKind: .nextUp)
    }

    func recentlyWatchedIgnoringErrors() async -> [MediaItem] {
        guard let data = try? await api.data("GET", "/api/v1/playback/history", query: [("pagination.pageSize", "40")]),
              let list = try? EveyAPI.decoder.decode(EveyResumeList.self, from: data) else { return [] }
        return await withEpisodeSeries(await mapped(list.items ?? []))
    }

    func featuredItemsIgnoringErrors() async -> [MediaItem] {
        let feed = try? await api.decode(EveyFeed.self, "/api/v1/feeds/recently-added")
        let rows = (feed?.items ?? []).filter { $0.type == "MEDIA_ITEM_TYPE_MOVIE" || $0.type == "MEDIA_ITEM_TYPE_SERIES" }
        return await items(from: EveyFeed(items: Array(rows.prefix(8))), limit: 8)
    }

    func libraryHomeIgnoringErrors() async -> (libraries: [MediaLibrary], sections: [HomeSection]) {
        let rooms = (try? await libraries()) ?? []
        var sections: [HomeSection] = []
        for room in rooms where room.libraryKind == .movies || room.libraryKind == .shows {
            let raw = (try? await listMedia(
                libraryID: room.id,
                type: typeFilter(for: room),
                sortField: "MEDIA_SORT_FIELD_DATE_ADDED",
                descending: true,
                limit: 20
            )) ?? []
            let items = await mapped(raw)
            guard !items.isEmpty else { continue }
            // Ids the Home order recognizes, so each row sits where the Home settings put it.
            let rowID = room.libraryKind == .shows ? "library-shows-\(room.id)" : "library-\(room.id)"
            sections.append(HomeSection(id: rowID, title: "Recently Added in \(room.displayName)", style: .portrait, items: items))
        }
        return (rooms, sections)
    }

    func collectionsSectionIgnoringErrors() async -> HomeSection? {
        guard let collections = try? await allCollections(), !collections.isEmpty else { return nil }
        return HomeSection(
            id: "collections",
            title: AppLanguage.string("ui.browse_by_collection", default: "Browse by Collection"),
            style: .labeledPortrait,
            items: Array(collections.prefix(24))
        )
    }
    func genresSectionIgnoringErrors() async -> HomeSection? {
        var names = Set<String>()
        for library in (try? await libraries()) ?? [] where library.libraryKind == .movies || library.libraryKind == .shows {
            let list = try? await api.decode(EveyGenreList.self, "/api/v1/libraries/\(library.id)/genres")
            names.formUnion(list?.genres ?? [])
        }
        let genres: [MediaItem] = names.sorted().compactMap {
            EveyMapper.item(EveyMedia(id: $0, title: $0), as: .genre)
        }
        guard !genres.isEmpty else { return nil }
        var covers: [MediaItem] = []
        for type in ["MEDIA_ITEM_TYPE_MOVIE", "MEDIA_ITEM_TYPE_SERIES"] {
            covers += await mapped(((try? await listMedia(type: type, limit: 100)) ?? []))
        }
        let assigned = await HomeLayoutPreferences.fillMissingGenreCovers(
            HomeLayoutPreferences.applyGenreCovers(
                HomeLayoutPreferences.collapsedGenres(genres).prefix(24).map { $0 },
                covers: covers.shuffled()
            )
        ) { genre in
            await self.mapped(((try? await self.listMedia(genre: genre.name, limit: 40)) ?? []))
        }
        return HomeSection(
            id: "genres",
            title: AppLanguage.string("ui.browse_by_genre", default: "Browse by Genre"),
            style: .labeledPortrait,
            items: assigned
        )
    }
    /// Evey ranks titles for the signed-in profile; it comes back as one "Recommended for You" row.
    func movieRecommendationsIgnoringErrors() async -> [HomeSection] {
        let feed = try? await api.decode(EveyFeed.self, "/api/v1/feeds/recommended", query: [("limit", "20")])
        let items = await items(from: feed, limit: 20)
        guard !items.isEmpty else { return [] }
        return [HomeSection(
            id: "recommend-evey",
            title: AppLanguage.string("home.recommended_for_you", default: "Recommended for You"),
            style: .portrait,
            items: items
        )]
    }
    func upcomingEpisodesIgnoringErrors() async -> [MediaItem] { [] }

    // Catalog

    func libraries() async throws -> [MediaLibrary] {
        let list = try await api.decode(EveyLibraryList.self, "/api/v1/libraries")
        return (list.libraries ?? []).map(EveyMapper.library)
    }

    func tmdbCatalog() async -> JellyfinTmdbCatalog { JellyfinTmdbCatalog() }

    func items(in library: MediaLibrary, query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] {
        await browse(libraries: [library], query: query, onPage: onPage)
    }

    func items(inLibraries libraries: [MediaLibrary], query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async -> [MediaItem] {
        await browse(libraries: libraries, query: query, onPage: onPage)
    }

    func browseCatalog(
        kind: LibraryKind,
        libraries: [MediaLibrary],
        query: CatalogBrowseQuery,
        onPage: CatalogPageHandler?
    ) async -> [MediaItem] {
        switch kind {
        case .collections:
            return (try? await collectionItems(query: query, onPage: onPage)) ?? []
        case .watchlist:
            var found = await watchlistItems()
            for index in found.indices { found[index].isWatchlisted = true }
            let result = apply(query, to: found)
            await onPage?(CatalogPageUpdate(items: result, totalCount: result.count))
            return result
        case .favorites:
            let ids = await favoriteIDs()
            var found: [MediaItem] = []
            for id in ids {
                if let raw = try? await api.decode(EveyMedia.self, "/api/v1/media/\(id)"),
                   let item = EveyMapper.item(raw) {
                    var copy = item
                    copy.isFavorite = true
                    found.append(copy)
                }
            }
            let result = apply(query, to: found)
            await onPage?(CatalogPageUpdate(items: result, totalCount: result.count))
            return result
        default:
            let matches = libraries.filter { $0.libraryKind == kind }
            return await browse(libraries: matches, query: query, onPage: onPage)
        }
    }

    func catalogCount(kind: LibraryKind, libraries: [MediaLibrary]) async -> Int {
        var count = 0
        for library in libraries where library.libraryKind == kind {
            count += await total(libraryID: library.id, type: typeFilter(for: library))
        }
        return count
    }

    func serverCatalogCounts() async -> ServerCatalogCounts {
        let rooms = (try? await libraries()) ?? []
        var movies = 0
        var shows = 0
        for room in rooms {
            if room.libraryKind == .movies { movies += await total(libraryID: room.id, type: "MEDIA_ITEM_TYPE_MOVIE") }
            if room.libraryKind == .shows { shows += await total(libraryID: room.id, type: "MEDIA_ITEM_TYPE_SERIES") }
        }
        let episodes = await total(libraryID: nil, type: "MEDIA_ITEM_TYPE_EPISODE")
        return ServerCatalogCounts(movies: movies, shows: shows, episodes: episodes)
    }

    func roomCounts(for library: MediaLibrary) async -> LibraryRoomCounts {
        switch library.libraryKind {
        case .movies:
            return LibraryRoomCounts(movies: await total(libraryID: library.id, type: "MEDIA_ITEM_TYPE_MOVIE"), shows: 0, episodes: 0)
        case .shows:
            return LibraryRoomCounts(
                movies: 0,
                shows: await total(libraryID: library.id, type: "MEDIA_ITEM_TYPE_SERIES"),
                episodes: await total(libraryID: library.id, type: "MEDIA_ITEM_TYPE_EPISODE")
            )
        default:
            return LibraryRoomCounts(movies: 0, shows: 0, episodes: 0)
        }
    }

    func catalogFilterOptions(for library: MediaLibrary) async -> CatalogFilterOptions {
        let list = try? await api.decode(EveyGenreList.self, "/api/v1/libraries/\(library.id)/genres")
        return CatalogFilterOptions(genres: CatalogFilterLists.choices(from: list?.genres))
    }

    func catalogFilterOptions(for kind: LibraryKind) async -> CatalogFilterOptions {
        var names: [String] = []
        for library in (try? await libraries()) ?? [] where library.libraryKind == kind {
            let list = try? await api.decode(EveyGenreList.self, "/api/v1/libraries/\(library.id)/genres")
            names += list?.genres ?? []
        }
        return CatalogFilterOptions(genres: CatalogFilterLists.choices(from: Array(Set(names)).sorted()))
    }

    func mixedCatalogFilterOptions(parentID: String?) async -> CatalogFilterOptions {
        var names: [String] = []
        for library in (try? await libraries()) ?? [] {
            let list = try? await api.decode(EveyGenreList.self, "/api/v1/libraries/\(library.id)/genres")
            names += list?.genres ?? []
        }
        return CatalogFilterOptions(genres: CatalogFilterLists.choices(from: Array(Set(names)).sorted()))
    }

    func collectionFilterOptions(parentID: String) async -> CatalogFilterOptions { CatalogFilterOptions() }

    func items(genreID: String, genreName: String, query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] {
        let name = genreName.isEmpty ? genreID : genreName
        let raw = try await listMedia(genre: name)
        let result = apply(query, to: await mapped(raw).filter { $0.kind == .movie || $0.kind == .series })
        await onPage?(CatalogPageUpdate(items: result, totalCount: result.count))
        return result
    }

    func items(genreID: String, query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] {
        try await items(genreID: genreID, genreName: genreID, query: query, onPage: onPage)
    }

    func items(parentID: String, query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] {
        let isCollection = await resolveCollection(id: parentID) != nil
        let members = isCollection
            ? try await collectionMembers(id: parentID)
            : await mapped(try await listMedia(libraryID: parentID))
        let result = apply(query, to: members)
        await onPage?(CatalogPageUpdate(items: result, totalCount: result.count))
        return result
    }

    func items(personID: String, query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] {
        let raw = try await listMedia(personID: personID)
        let result = apply(query, to: await mapped(raw).filter { $0.kind == .movie || $0.kind == .series })
        await onPage?(CatalogPageUpdate(items: result, totalCount: result.count))
        return result
    }

    func items(studioID: String, query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] { [] }

    func collectionItems(query: CatalogBrowseQuery, onPage: CatalogPageHandler?) async throws -> [MediaItem] {
        let collections = try await allCollections()
        await onPage?(CatalogPageUpdate(items: collections, totalCount: collections.count))
        return collections
    }

    func boxSets() async -> [MediaItem] { [] }

    // Detail

    func item(id: String) async throws -> MediaItem {
        if let collection = knownCollection(id) { return collection }
        let raw: EveyMedia
        do {
            raw = try await api.decode(EveyMedia.self, "/api/v1/media/\(id)")
        } catch {
            if let collection = await resolveCollection(id: id) { return collection }
            throw error
        }
        guard let item = EveyMapper.item(raw) else { throw ZelefinError.server("Zelefin can't show this kind of item yet.") }
        var result = item
        if await favoriteIDs().contains(id) { result.isFavorite = true }
        if raw.type == "MEDIA_ITEM_TYPE_EPISODE" {
            return (await withEpisodeSeries([result])).first ?? result
        }
        return result
    }

    /// Evey's watch history lists what was played and when; each title's genres, year and credits come from
    /// its media record. Nil when a page failed, so a hiccup is never mistaken for "no history".
    func watchHistory(includePeople: Bool) async -> [WatchRecord]? {
        struct Row: Decodable {
            var mediaItemId: String?
            var played: Bool?
            var playCount: Int?
            var lastPlayedAt: String?
            var mediaType: String?
        }
        struct Page: Decodable {
            struct Pagination: Decodable { var nextCursor: String? }
            var items: [Row]?
            var pagination: Pagination?
        }
        var rows: [Row] = []
        var cursor: String?
        while rows.count < 20_000 {
            var query: [(String, String?)] = [("pagination.pageSize", "500")]
            if let cursor { query.append(("pagination.cursor", cursor)) }
            guard let page = try? await api.decode(Page.self, "/api/v1/playback/history", query: query) else { return nil }
            rows += (page.items ?? []).filter { $0.played == true && $0.mediaItemId != nil }
            guard let next = page.pagination?.nextCursor, !next.isEmpty, !(page.items ?? []).isEmpty else { break }
            cursor = next
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var records: [WatchRecord] = []
        var index = 0
        let batch = 8
        while index < rows.count {
            let slice = Array(rows[index ..< min(index + batch, rows.count)])
            index += batch
            let fetched = await withTaskGroup(of: (Row, EveyMedia?).self) { group in
                for row in slice {
                    group.addTask { [api] in
                        (row, try? await api.decode(EveyMedia.self, "/api/v1/media/\(row.mediaItemId ?? "")"))
                    }
                }
                var out: [(Row, EveyMedia?)] = []
                for await pair in group { out.append(pair) }
                return out
            }
            for (row, raw) in fetched {
                guard let raw, let item = EveyMapper.item(raw),
                      item.kind == .movie || item.kind == .episode else { continue }
                let credits = EveyMapper.credits(raw.people ?? []) { _ in nil }
                let directors = credits.filter { $0.roleLabel == "Director" }
                    .map { WatchPerson(id: $0.id, name: $0.name, isDirector: true, imageTag: nil) }
                let actors = credits.filter { $0.rank < 1000 }.prefix(6)
                    .map { WatchPerson(id: $0.id, name: $0.name, isDirector: false, imageTag: nil) }
                let played = row.lastPlayedAt.flatMap { formatter.date(from: $0) ?? plain.date(from: $0) }
                records.append(WatchRecord(
                    id: item.id,
                    title: item.name,
                    kind: item.kind,
                    seriesID: item.seriesID,
                    seriesName: item.seriesName,
                    runtime: item.runtime ?? 0,
                    playedAt: played,
                    playCount: max(1, row.playCount ?? 1),
                    genres: item.genres,
                    year: item.year,
                    people: directors + actors
                ))
            }
        }
        return records
    }

    func titleMoreInfo(for item: MediaItem) async -> TitleMoreInfo { TitleMoreInfo() }
    func trailers(for item: MediaItem) async -> [TitleTrailer] {
        guard item.kind == .movie || item.kind == .series,
              let media = try? await api.decode(EveyMedia.self, "/api/v1/media/\(item.id)") else { return [] }
        var seen: Set<String> = []
        return (media.trailers ?? [])
            .sorted { ($0.official ?? false) && !($1.official ?? false) }
            .compactMap { entry -> TitleTrailer? in
                let key = entry.key ?? ""
                let link: String
                if let url = entry.url, !url.isEmpty {
                    link = url
                } else if entry.site?.lowercased() == "youtube", !key.isEmpty {
                    link = "https://www.youtube.com/watch?v=\(key)"
                } else if entry.site?.lowercased() == "vimeo", !key.isEmpty {
                    link = "https://vimeo.com/\(key)"
                } else {
                    return nil
                }
                let kind = (entry.type?.isEmpty == false ? entry.type : nil) ?? "Trailer"
                let title = (entry.official ?? false) ? "Official \(kind)" : kind
                return TitleTrailer.jellyfinRemote(url: link, title: title)
            }
            .filter { seen.insert($0.id).inserted }
    }

    func similarItems(for item: MediaItem) async -> [MediaItem] {
        let feed = try? await api.decode(EveyFeed.self, "/api/v1/feeds/similar/\(item.id)")
        return await items(from: feed, limit: 16)
    }

    func collections(containing itemID: String) async -> [ItemCollectionMembership] { [] }

    func credits(for item: MediaItem) async -> [CreditPerson] {
        guard let raw = try? await api.decode(EveyMedia.self, "/api/v1/media/\(item.id)") else { return [] }
        return EveyMapper.credits(raw.people ?? []) { URL(string: $0 ?? "") }
            .sorted { $0.rank < $1.rank }
    }

    func specialFeatures(for itemID: String) async -> [TitleExtra] { [] }
    func themeVideos(for itemID: String) async -> [TitleExtra] { [] }
    func themeMedia(for itemID: String) async -> ThemeMedia { ThemeMedia() }
    func cinemaIntros(for itemID: String) async -> [MediaItem] { [] }

    func seasons(seriesID: String) async throws -> [MediaItem] {
        let raw = try await listMedia(parentID: seriesID, summary: false)
        for season in raw { remember(seasonID: season.id, seriesID: seriesID) }
        return await mapped(raw, seriesID: seriesID).filter { $0.kind == .season }
            .sorted { ($0.seasonIndex ?? 0) < ($1.seasonIndex ?? 0) }
    }

    func episodes(seriesID: String, seasonID: String?) async throws -> [MediaItem] {
        if let seasonID {
            remember(seasonID: seasonID, seriesID: seriesID)
            let raw = try await listMedia(parentID: seasonID, summary: false)
            return await mapped(raw, seriesID: seriesID).filter { $0.kind == .episode }
                .sorted { ($0.episodeIndex ?? 0) < ($1.episodeIndex ?? 0) }
        }
        var all: [MediaItem] = []
        for season in try await seasons(seriesID: seriesID) {
            all += try await episodes(seriesID: seriesID, seasonID: season.id)
        }
        return all
    }

    func nextEpisode(after item: MediaItem) async -> MediaItem? {
        guard let seriesID = item.seriesID,
              let all = try? await episodes(seriesID: seriesID, seasonID: nil),
              let index = all.firstIndex(where: { $0.id == item.id }),
              index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    func search(term: String) async throws -> [MediaItem] {
        let page = try await api.decode(EveyMediaPage.self, "/api/v1/media/search", query: [
            ("query", term), ("limit", "40"), ("summary", "true")
        ])
        return await withEpisodeSeries(await mapped(page.items ?? []))
    }

    func searchLibrary(_ term: String) async throws -> [LibrarySearchHit] {
        try await search(term: term).map { item in
            LibrarySearchHit(
                id: item.id,
                name: item.name,
                kind: .title(item.kind),
                subtitle: item.kind == .episode ? item.seriesName : nil,
                year: item.year,
                imageTag: EveyMapper.artTag,
                imageURL: nil
            )
        }
    }

    func person(id: String) async -> CreditPerson? {
        guard let detail = try? await api.decode(EveyPersonDetail.self, "/api/v1/people/\(id)") else { return nil }
        return CreditPerson(
            id: id,
            name: detail.name ?? "",
            roleLabel: "",
            imageTag: nil,
            rank: 0,
            overview: detail.biography,
            imageURL: URL(string: detail.thumbUrl ?? "")
        )
    }

    func mediaVersions(for itemID: String) async -> [MediaVersion] { [] }

    // Playback

    func playbackPlan(
        for item: MediaItem,
        audioIndex: Int?,
        subtitleIndex: Int?,
        allowDirectPlay: Bool,
        maxBitrate: Int?,
        startTime: TimeInterval?,
        mediaSourceID: String?
    ) async throws -> PlaybackPlan {
        try await EveyPlayback.plan(
            api: api,
            item: item,
            audioIndex: audioIndex,
            subtitleIndex: subtitleIndex,
            allowDirectPlay: allowDirectPlay,
            maxBitrate: maxBitrate ?? PlaybackPreferences.maxStreamingBitrate,
            startTime: startTime
        )
    }

    func streamTracks(for itemID: String, mediaSourceID: String?) async -> (audio: [MediaTrack], subtitles: [MediaTrack]) {
        let streams = (try? await api.decode(EveyMedia.self, "/api/v1/media/\(itemID)"))?.streams ?? []
        return (EveyMapper.tracks(streams, kind: .audio), EveyMapper.tracks(streams, kind: .subtitle))
    }

    /// Evey serves a title's original file at one route, with byte ranges so a paused download resumes.
    func originalFileDownloadURL(for itemID: String) throws -> URL {
        guard let url = api.url("/api/v1/media/\(itemID)/download", query: []) else { throw ZelefinError.missingStreamURL }
        return url
    }

    func originalFileDownloadURL(for itemID: String, mediaSourceID: String?) throws -> URL {
        try originalFileDownloadURL(for: itemID)
    }

    func prepareDownloadAsset(for item: MediaItem, plan: PlaybackPlan, mediaSourceID: String?) async throws -> DownloadAsset {
        let url = try originalFileDownloadURL(for: item.id)
        var headers = PlaybackHTTPHeaders.fields(for: url)
        headers["Authorization"] = "Bearer \(api.accessToken)"
        return DownloadAsset(url: url, headers: headers, serverDownloadID: nil)
    }

    func finalizeServerDownload(id: String) async {}
    func deleteServerDownload(id: String) async {}
    func downloadsAvailable() async -> Bool { true }

    func measureStreamingBitrate(size: Int, timeout: TimeInterval, transport: NetworkTransport) async -> BitrateProbeResult? { nil }

    // User data

    func markPlayed(itemID: String) async throws {
        _ = try await api.data("POST", "/api/v1/playback/\(itemID)/watched", body: Data("{}".utf8))
    }

    func markUnplayed(itemID: String) async throws {
        _ = try await api.data("POST", "/api/v1/playback/\(itemID)/unwatched", body: Data("{}".utf8))
    }

    func markFavorite(itemID: String, isFavorite: Bool) async throws -> Bool {
        _ = try await api.data(isFavorite ? "POST" : "DELETE", "/api/v1/favorites/\(itemID)", body: isFavorite ? Data("{}".utf8) : nil)
        lock.withLock { favoritesCache = nil }
        return isFavorite
    }

    func setLikes(itemID: String, likes: Bool?) async throws -> Bool? { likes }
    func additionalParts(for itemID: String) async -> [MediaItem] { [] }

    func randomTitle() async -> MediaItem? {
        // Like the other servers: any movie or series, from any of the libraries.
        let rooms = ((try? await libraries()) ?? []).filter { $0.libraryKind == .movies || $0.libraryKind == .shows }
        guard let room = rooms.randomElement() else { return nil }
        let type = room.libraryKind == .movies ? "MEDIA_ITEM_TYPE_MOVIE" : "MEDIA_ITEM_TYPE_SERIES"
        let raw = (try? await listMedia(libraryID: room.id, type: type)) ?? []
        return await mapped(raw.shuffled().prefix(1).map { $0 }).first
    }

    func watchlistItems() async -> [MediaItem] {
        await items(ids: await watchlistOrder()).filter { $0.kind == .movie || $0.kind == .series }
    }

    func setWatchlisted(itemID: String, watchlisted: Bool) async throws {
        guard let playlist = await watchlistPlaylistID(create: watchlisted) else {
            if watchlisted { throw unsupported("Watchlist") }
            return
        }
        if watchlisted {
            let body = try JSONSerialization.data(withJSONObject: ["mediaItemId": itemID])
            _ = try await api.data("POST", "/api/v1/playlists/\(playlist)/items", body: body)
        } else {
            _ = try await api.data("DELETE", "/api/v1/playlists/\(playlist)/items/\(itemID)")
        }
        lock.withLock { watchlistCache = nil }
    }
    func identifyHits(for item: MediaItem) async -> [RemoteIdentifyHit] { [] }
    func applyIdentify(itemID: String, hit: RemoteIdentifyHit) async throws { throw unsupported("Identify") }
    func updateItemMetadata(itemID: String, draft: ItemMetadataDraft) async throws { throw unsupported("Editing metadata") }

    // Playlists, collections, and the rest

    func addToCollection(collectionID: String, itemIDs: [String]) async throws { throw unsupported("Collections") }
    func removeFromCollection(collectionID: String, itemIDs: [String]) async throws { throw unsupported("Collections") }
    func createCollection(name: String, itemIDs: [String]) async throws { throw unsupported("Collections") }
    func displayPreferenceCustomPrefs() async throws -> [String: String] { [:] }
    func updateDisplayPreferenceCustomPrefs(_ prefs: [String: String]) async throws {}
    func refreshItemMetadata(itemID: String, replaceImages: Bool) async throws { throw unsupported("Refreshing metadata") }
    func deleteLibraryItem(itemID: String) async throws { throw unsupported("Deleting items") }
    func remoteArtwork(for itemID: String, kind: RemoteArtworkKind) async throws -> [RemoteImageChoice] { [] }
    func downloadRemoteArtwork(itemID: String, kind: RemoteArtworkKind, imageURL: URL) async throws { throw unsupported("Artwork changes") }

    func scanLibraries() async throws {
        for library in try await libraries() {
            _ = try await api.data("POST", "/api/v1/libraries/\(library.id)/scan", body: Data("{}".utf8))
        }
    }

    func playOnSession(sessionID: String, itemIDs: [String], startPosition: TimeInterval?) async throws { throw unsupported("Remote play") }
    // Watch together. Evey has rooms in place of groups: one title each, joined by code, never listed.

    func syncPlayReady(isPlaying: Bool, playlistItemID: String?, position: TimeInterval) async throws {
        await watchRoom.playerIsReady()
    }

    func syncPlaySetQueue(itemIDs: [String], startPosition: TimeInterval) async throws {
        guard let mediaID = itemIDs.first else { return }
        let room = try await watchRoom.create(mediaID: mediaID)
        await MainActor.run {
            NotificationCenter.default.post(
                name: .zelefinSyncPlayJoined,
                object: room.id,
                userInfo: ["name": EveyWatchRoom.name(code: room.code)]
            )
        }
    }

    /// The room itself is made once there is a title to put in it.
    func syncPlayCreateGroup(name: String) async throws -> SyncPlayGroupInfo {
        SyncPlayGroupInfo(id: "evey-pending", name: name, participants: [], stateLabel: "")
    }

    func syncPlayJoinGroup(id: String) async throws { _ = try await watchRoom.join(code: id) }
    func syncPlayLeaveGroup() async throws { await watchRoom.leave() }
    func syncPlayPause() async throws { await watchRoom.send("pause", position: await RemoteControlHub.shared.playerTime) }
    func syncPlayUnpause() async throws { await watchRoom.send("play", position: await RemoteControlHub.shared.playerTime) }
    func syncPlaySeek(to seconds: TimeInterval) async throws { await watchRoom.send("seek", position: seconds) }
    func syncPlayStop() async throws {}
    func syncPlayGroups() async throws -> [SyncPlayGroupInfo] { [] }
}

extension NSLock {
    fileprivate func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
