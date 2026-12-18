import Foundation

/// One entry of Evey's in-app notification bell.
struct EveyNotification: Decodable, Sendable, Identifiable, Hashable {
    var id: String
    var type: String?
    var title: String?
    var message: String?
    var mediaItemId: String?
    var createdAt: String?
    var readAt: String?
    var subject: String?
    var seasonCount: EveyInt?
    var episodeCount: EveyInt?

    private var kind: String { (type ?? "").lowercased() }

    /// Evey renders `title` as "new_movie:Speed Racer"; the bare name is `subject` (empty on old rows).
    private var name: String {
        if let subject, !subject.isEmpty { return subject }
        let raw = title ?? ""
        if let colon = raw.firstIndex(of: ":") { return String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespaces) }
        return raw
    }

    /// The local notification for this entry, worded here because the server only sends a type and a name.
    func alert(isAdminFeed: Bool) -> LibraryAlert {
        let seasons = Int(seasonCount?.value ?? 0)
        let episodes = Int(episodeCount?.value ?? 0)
        let heading: String
        let body: String
        if kind.contains("movie") {
            heading = "New movie"
            body = "\(name) was added to the library."
        } else if kind.contains("season") {
            heading = "New season"
            body = seasons > 1 ? "\(name) has \(seasons) new seasons." : "\(name) has a new season."
        } else if kind.contains("episode") {
            heading = "New episodes"
            body = episodes > 1 ? "\(name) has \(episodes) new episodes." : "\(name) has a new episode."
        } else if kind.contains("series") || kind.contains("show") {
            heading = "New series"
            body = "\(name) was added to the library."
        } else if kind.contains("album") || kind.contains("music") {
            heading = "New album"
            body = "\(name) was added to the library."
        } else {
            heading = isAdminFeed ? "Server notice" : "Evey"
            let text = (message ?? "").isEmpty ? name : (message ?? "")
            body = text.isEmpty ? (title ?? "") : text
        }
        return LibraryAlert(
            kind: .newTitle,
            title: heading,
            body: body,
            itemID: mediaItemId.flatMap { $0.isEmpty ? nil : $0 },
            id: "evey-\(isAdminFeed ? "admin" : "user")-\(id)"
        )
    }
}

/// How much of each kind of new title a profile hears about, as Evey stores it.
enum EveyNotificationLevel: String, CaseIterable, Sendable, Identifiable {
    case all = "NOTIFICATION_LEVEL_ALL"
    case relevant = "NOTIFICATION_LEVEL_RELEVANT"
    case important = "NOTIFICATION_LEVEL_HIGHLY_RELEVANT"
    case disabled = "NOTIFICATION_LEVEL_DISABLED"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: AppLanguage.string("evey.alerts.level_all", default: "All")
        case .relevant: AppLanguage.string("evey.alerts.level_relevant", default: "Relevant")
        case .important: AppLanguage.string("evey.alerts.level_important", default: "Important only")
        case .disabled: AppLanguage.string("evey.alerts.level_off", default: "Off")
        }
    }
}

struct EveyNotificationSettings: Sendable, Equatable {
    var movies: EveyNotificationLevel = .all
    var series: EveyNotificationLevel = .all
    var music: EveyNotificationLevel = .all
}

extension EveyLibraryClient {
    /// Unread bell entries for this profile, newest first.
    func notifications(unreadOnly: Bool = true, limit: Int = 50) async throws -> [EveyNotification] {
        struct Response: Decodable { var notifications: [EveyNotification]? }
        let response = try await api.decode(Response.self, "/api/v1/notifications", query: [
            ("profileId", userID), ("unreadOnly", unreadOnly ? "true" : "false"), ("limit", String(limit)),
        ])
        return response.notifications ?? []
    }

    /// What administrators are told about: new requests, failed backups, plugin errors.
    func adminNotifications(limit: Int = 30) async throws -> [EveyNotification] {
        struct Response: Decodable { var notifications: [EveyNotification]? }
        let response = try await api.decode(Response.self, "/api/v1/admin/notifications", query: [
            ("unreadOnly", "true"), ("limit", String(limit)),
        ])
        return response.notifications ?? []
    }

    func notificationSettings() async throws -> EveyNotificationSettings {
        struct Response: Decodable { var movieLevel: String?; var seriesLevel: String?; var musicLevel: String? }
        let response = try await api.decode(Response.self, "/api/v1/notifications/settings", query: [("profileId", userID)])
        func level(_ raw: String?) -> EveyNotificationLevel {
            raw.flatMap(EveyNotificationLevel.init(rawValue:)) ?? .all
        }
        return EveyNotificationSettings(movies: level(response.movieLevel), series: level(response.seriesLevel), music: level(response.musicLevel))
    }

    func updateNotificationSettings(_ settings: EveyNotificationSettings) async throws {
        let body = try api.json([
            "profileId": userID,
            "movieLevel": settings.movies.rawValue,
            "seriesLevel": settings.series.rawValue,
            "musicLevel": settings.music.rawValue,
        ])
        _ = try await api.data("PUT", "/api/v1/notifications/settings", body: body)
    }
}
