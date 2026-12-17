import Foundation

/// Evey's collections and playlists. Neither is a media item on the server, so the app's
/// "folder" items are made here.
extension EveyLibraryClient {
    private struct Collection: Decodable {
        var id: String
        var name: String?
        var overview: String?
        var posterUrl: String?
        var backdropUrl: String?
    }

    private struct Collections: Decodable { var collections: [Collection]? }
    private struct Members: Decodable { var mediaItemIds: [String]? }

    private struct Playlist: Decodable {
        var id: String
        var name: String?
        var description: String?
        /// Smart playlists fill themselves and can't be edited by hand.
        var type: String?
    }

    private struct Playlists: Decodable { var playlists: [Playlist]? }
    private struct PlaylistRow: Decodable { var mediaItemId: String? }
    private struct PlaylistRows: Decodable { var items: [PlaylistRow]? }

    // MARK: Collections

    private struct CollectionDetail: Decodable { var collection: Collection? }

    private func collectionItem(_ collection: Collection) -> MediaItem? {
        rememberArtwork(
            id: collection.id,
            poster: collection.posterUrl.flatMap(URL.init(string:)),
            backdrop: collection.backdropUrl.flatMap(URL.init(string:))
        )
        guard var item = EveyMapper.item(
            EveyMedia(id: collection.id, title: collection.name, overview: collection.overview),
            as: .collection
        ) else { return nil }
        // A collection with a picture of its own isn't drawn as a collage of its titles' posters.
        item.posterURL = collection.posterUrl.flatMap(URL.init(string:))
        rememberCollection(item)
        return item
    }

    func allCollections() async throws -> [MediaItem] {
        let list = try await api.decode(Collections.self, "/api/v1/collections").collections ?? []
        return list.compactMap(collectionItem)
    }

    /// A collection by id. This session may not have listed collections yet (Home restored from its cache), and a
    /// collection isn't a media item, so ask the collections route rather than the media one.
    func resolveCollection(id: String) async -> MediaItem? {
        if let known = knownCollection(id) { return known }
        guard let detail = try? await api.decode(CollectionDetail.self, "/api/v1/collections/\(id)"),
              let collection = detail.collection else { return nil }
        return collectionItem(collection)
    }

    func collectionMembers(id: String) async throws -> [MediaItem] {
        let ids = try await api.decode(Members.self, "/api/v1/collections/\(id)/items").mediaItemIds ?? []
        return await items(ids: ids)
    }

    /// Full items for a list of ids, in the same order. A few at a time, so a long list stays polite.
    private func items(ids: [String]) async -> [MediaItem] {
        var found: [String: EveyMedia] = [:]
        for start in stride(from: 0, to: ids.count, by: 8) {
            await withTaskGroup(of: EveyMedia?.self) { group in
                for id in ids[start ..< min(start + 8, ids.count)] {
                    group.addTask { [api] in try? await api.decode(EveyMedia.self, "/api/v1/media/\(id)") }
                }
                for await media in group {
                    if let media { found[media.id] = media }
                }
            }
        }
        return await mapped(ids.compactMap { found[$0] })
    }

    // MARK: Playlists

    func playlists() async throws -> [MediaItem] {
        let list = try await api.decode(Playlists.self, "/api/v1/playlists").playlists ?? []
        return list.compactMap { playlist in
            EveyMapper.item(
                EveyMedia(id: playlist.id, title: playlist.name, overview: playlist.description),
                as: .playlist
            )
        }
    }

    func playlistEntries(playlistID: String) async throws -> [PlaylistEntry] {
        let rows = try await api.decode(PlaylistRows.self, "/api/v1/playlists/\(playlistID)/items").items ?? []
        // A row is named by its media item: that is what Evey removes it by.
        return await items(ids: rows.compactMap(\.mediaItemId)).map { PlaylistEntry(id: $0.id, entryID: $0.id, item: $0) }
    }

    func createPlaylist(name: String, itemIDs: [String]) async throws {
        let playlist = try await api.decode(
            Playlist.self, "/api/v1/playlists", method: "POST", body: api.json(["name": name])
        )
        try await addToPlaylist(playlistID: playlist.id, itemIDs: itemIDs)
    }

    func addToPlaylist(playlistID: String, itemIDs: [String]) async throws {
        for id in itemIDs {
            _ = try await api.data(
                "POST", "/api/v1/playlists/\(playlistID)/items",
                body: api.json(["mediaItemId": id, "mediaType": "video"])
            )
        }
    }

    func removeFromPlaylist(playlistID: String, entryIDs: [String]) async throws {
        for id in entryIDs {
            _ = try await api.data("DELETE", "/api/v1/playlists/\(playlistID)/items/\(id)")
        }
    }
}
