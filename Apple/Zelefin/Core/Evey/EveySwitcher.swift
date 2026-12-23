import Foundation

// The Switcher plugin brings watch history over from a Jellyfin or Plex server. Its page is Evey's own, so these are
// Evey's routes: the servers granted to the plugin, who each of their users becomes, a preview, then the import.

struct EveySource: Decodable, Hashable, Sendable, Identifiable {
    var sourceId: String
    var label: String?
    var scheme: String?
    var host: String?
    var port: Int?
    var basePath: String?
    var serverKind: String?
    var granted: Bool?
    var addressChanged: Bool?
    var secretNeedsReentry: Bool?

    var id: String { sourceId }
    var name: String { label.flatMap { $0.isEmpty ? nil : $0 } ?? host ?? "Server" }
    var address: String { "\(scheme ?? "http")://\(host ?? "")\(port.map { ":\($0)" } ?? "")\(basePath ?? "")" }
}

/// What Evey found at an address, confirmed by the administrator before anything is stored.
struct EveySourceProbe: Decodable, Sendable {
    var resolvedIp: String?
    var plainHttp: Bool?
    var reachable: Bool?
    var certSha256: String?
    var certSubject: String?
    var error: String?
}

struct EveySourceUser: Decodable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String?
    var suggestedUserId: String?
    var suggestedProfileId: String?
}

struct EveyImportMapping: Codable, Hashable, Sendable {
    var sourceUserId: String
    var sourceUserName: String?
    var userId: String?
    var profileId: String?
}

/// An Evey profile a source user can become.
struct EveyImportTarget: Hashable, Sendable, Identifiable {
    var userID: String
    var profileID: String
    var name: String
    var id: String { profileID }
}

struct EveyImportStatus: Decodable, Sendable {
    struct Applied: Decodable, Hashable, Sendable {
        var sourceUserName: String?
        var profileName: String?
        var newlyWatched: Int?
        var positionsNew: Int?
        var positionsReplaced: Int?
        var favoritesAdded: Int?
        var ratingsSet: Int?
        var playlistsCreated: Int?
    }

    var phase: String?
    var running: Bool?
    var usersTotal: Int?
    var usersDone: Int?
    var currentSourceUser: String?
    var errors: [String]?
    var appliedUsers: [Applied]?

    var busy: Bool { running == true || phase == "previewing" || phase == "applying" }
}

struct EveyImportPreview: Decodable, Sendable {
    struct User: Decodable, Hashable, Sendable {
        struct Playlist: Decodable, Hashable, Sendable {
            var exists: Bool?
            var itemsNew: Int?
        }

        var sourceUserId: String
        var sourceUserName: String?
        var profileName: String?
        var matched: Int?
        var unmatched: Int?
        var newlyWatched: Int?
        var positionsNew: Int?
        var positionsReplaced: Int?
        var playCountsRaised: Int?
        var languagesChange: Bool?
        var favoritesNew: Int?
        var ratingsNew: Int?
        var playlists: [Playlist]?
        var avatarAvailable: Bool?
        var parentalChange: Bool?
        var libraryAccessChange: Bool?

        /// The extras that would write something for this person.
        var extras: [EveyImportExtra] {
            EveyImportExtra.allCases.filter { extra in
                switch extra {
                case .favorites: (favoritesNew ?? 0) > 0
                case .ratings: (ratingsNew ?? 0) > 0
                case .playlists: (playlists ?? []).contains { $0.exists != true || ($0.itemsNew ?? 0) > 0 }
                case .languages: languagesChange == true
                case .avatar: avatarAvailable == true
                case .parental: parentalChange == true
                case .libraryAccess: libraryAccessChange == true
                }
            }
        }
    }

    var ready: Bool?
    var previewId: String?
    var users: [User]?
    var errors: [String]?
}

/// Things beyond watch history, each copied only when the administrator ticks it.
enum EveyImportExtra: String, CaseIterable, Sendable {
    case favorites, ratings, playlists, languages, avatar, parental, libraryAccess

    var title: String {
        switch self {
        case .favorites: "Favorites"
        case .ratings: "Likes and Dislikes"
        case .playlists: "Playlists"
        case .languages: "Language Settings"
        case .avatar: "Profile Picture"
        case .parental: "Age Limit and Blocked Tags"
        case .libraryAccess: "Library Access"
        }
    }
}

extension EveyLibraryClient {
    private func pluginPath(_ plugin: String) -> String { "/api/v1/admin/plugins/\(plugin)" }
    private func importPath(_ plugin: String, _ source: String) -> String { "\(pluginPath(plugin))/history-import/\(source)" }

    func importSources(pluginID: String) async throws -> [EveySource] {
        struct List: Decodable { var destinations: [EveySource]? }
        return (try await api.decode(List.self, "\(pluginPath(pluginID))/lan-destinations").destinations ?? [])
            .filter { $0.granted == true }
    }

    func probeSource(pluginID: String, url: String) async throws -> EveySourceProbe {
        try await api.decode(
            EveySourceProbe.self, "\(pluginPath(pluginID))/lan-destinations/probe",
            method: "POST", body: api.json(["url": url])
        )
    }

    /// Lets the plugin reach a server. Evey keeps the key and adds it to the calls itself.
    func addSource(pluginID: String, label: String, kind: String, url: String, key: String, probe: EveySourceProbe) async throws {
        let plex = kind == "plex"
        _ = try await api.data("POST", "\(pluginPath(pluginID))/lan-destinations", body: api.json([
            "label": label,
            "serverKind": kind,
            "url": url,
            "injectMode": plex ? "query" : "header",
            "injectName": plex ? "X-Plex-Token" : "Authorization",
            "injectValueTemplate": plex ? "{key}" : "MediaBrowser Token=\"{key}\"",
            "secret": key,
            "confirmedIp": probe.resolvedIp ?? "",
            "confirmedCertSha256": probe.plainHttp == true ? "" : probe.certSha256 ?? ""
        ]))
    }

    func removeSource(pluginID: String, sourceID: String) async throws {
        _ = try await api.data("PUT", "\(pluginPath(pluginID))/lan-destinations/\(sourceID)", body: api.json(["revoke": true]))
    }

    func sourceUsers(pluginID: String, sourceID: String) async throws -> [EveySourceUser] {
        struct List: Decodable { var users: [EveySourceUser]? }
        return try await api.decode(List.self, "\(importPath(pluginID, sourceID))/source-users").users ?? []
    }

    func importTargets() async throws -> [EveyImportTarget] {
        struct User: Decodable { var id: String; var username: String? }
        struct Users: Decodable { var users: [User]? }
        struct Profile: Decodable { var id: String; var userId: String?; var name: String? }
        struct Profiles: Decodable { var profiles: [Profile]? }
        let users = try await api.decode(Users.self, "/api/v1/users").users ?? []
        let profiles = try await api.decode(Profiles.self, "/api/v1/admin/profiles").profiles ?? []
        return profiles.compactMap { profile in
            guard let user = users.first(where: { $0.id == profile.userId }) else { return nil }
            let account = user.username ?? "User"
            let name = profile.name ?? account
            return EveyImportTarget(userID: user.id, profileID: profile.id, name: name == account ? name : "\(account) · \(name)")
        }
    }

    func importMapping(pluginID: String, sourceID: String) async throws -> [EveyImportMapping] {
        struct Mapping: Decodable { var entries: [EveyImportMapping]? }
        return try await api.decode(Mapping.self, "\(importPath(pluginID, sourceID))/mapping").entries ?? []
    }

    /// Saves who is who, then has Evey work out what an import would change. Nothing is written.
    func previewImport(pluginID: String, sourceID: String, mapping: [EveyImportMapping]) async throws {
        let body = try JSONEncoder().encode(["entries": mapping])
        _ = try await api.data("PUT", "\(importPath(pluginID, sourceID))/mapping", body: body)
        _ = try await api.data("POST", "\(importPath(pluginID, sourceID))/preview", body: Data("{}".utf8))
    }

    func importStatus(pluginID: String, sourceID: String) async throws -> EveyImportStatus {
        try await api.decode(EveyImportStatus.self, "\(importPath(pluginID, sourceID))/status")
    }

    func importPreview(pluginID: String, sourceID: String) async throws -> EveyImportPreview {
        try await api.decode(EveyImportPreview.self, "\(importPath(pluginID, sourceID))/preview")
    }

    func applyImport(pluginID: String, sourceID: String, previewID: String, excluded: Set<String>, extras: [String: Set<EveyImportExtra>]) async throws {
        var languages: [String] = []
        var choices: [[String: Any]] = []
        for (user, picked) in extras where !excluded.contains(user) && !picked.isEmpty {
            if picked.contains(.languages) { languages.append(user) }
            var choice: [String: Any] = ["sourceUserId": user]
            for extra in picked where extra != .languages { choice[extra.rawValue] = true }
            if choice.count > 1 { choices.append(choice) }
        }
        _ = try await api.data("POST", "\(importPath(pluginID, sourceID))/apply", body: api.json([
            "previewId": previewID,
            "excludedSourceUserIds": excluded.sorted(),
            "languageSourceUserIds": languages.sorted(),
            "choices": choices
        ]))
    }

    func discardImportPreview(pluginID: String, sourceID: String) async throws {
        _ = try await api.data("DELETE", "\(importPath(pluginID, sourceID))/preview")
    }
}
