import Foundation

/// How the sessions widget asks the server itself: who is playing is stale within seconds, so a copy
/// written by the app would be no use. The request carries a token, so it lives in the shared Keychain.
struct SessionsSource: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case jellyfin, emby, evey }

    var kind: Kind
    var url: URL
    var headers: [String: String]

    private static let account = "widget-sessions-source"

    static func load() -> SessionsSource? {
        SecretStore().load(account: account).flatMap { try? JSONDecoder().decode(Self.self, from: Data($0.utf8)) }
    }

    static func store(_ source: SessionsSource?) {
        guard let source, let data = try? JSONEncoder().encode(source) else {
            SecretStore().delete(account: account)
            return
        }
        SecretStore().save(String(decoding: data, as: UTF8.self), account: account)
    }
}

/// What is playing on the server, as last heard.
struct SessionsSnapshot: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var user: String
        var device: String
        var title: String
        var episode: String?
        var position: Double
        var runtime: Double
        var isPaused: Bool
        var isTranscoding: Bool

        var progress: Double { runtime > 0 ? min(1, max(0, position / runtime)) : 0 }
    }

    var entries: [Entry] = []
    var updated: Date?
    /// Shown instead of the list, or under it when the list is old.
    var problem: String?

    private static var file: URL? { WidgetSnapshot.folder?.appendingPathComponent("sessions.json") }

    static func load() -> SessionsSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save() {
        guard let folder = WidgetSnapshot.folder, let file = Self.file,
              let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Asks the server. On failure the last list stays, marked as old. The token is never renewed from
    /// here: doing that behind the app's back would sign it out.
    static func refresh() async -> SessionsSnapshot {
        var last = load() ?? SessionsSnapshot()
        guard let source = SessionsSource.load() else {
            if last.problem == nil { last.problem = "Open Zelefin to fill this in." }
            return last
        }
        var request = URLRequest(url: source.url, timeoutInterval: 12)
        source.headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                last.problem = status == 401 ? "Open Zelefin to sign in again."
                    : status == 403 ? "Only an administrator can see sessions."
                    : "The server didn’t answer."
                if status == 403 { last.entries = [] }
                return last
            }
            let fresh = SessionsSnapshot(entries: try parse(data, kind: source.kind), updated: Date())
            fresh.save()
            return fresh
        } catch {
            last.problem = "Couldn’t reach the server."
            return last
        }
    }

    static func parse(_ data: Data, kind: SessionsSource.Kind) throws -> [Entry] {
        switch kind {
        case .jellyfin, .emby:
            return try JSONDecoder().decode([JellyfinSession].self, from: data).compactMap(\.entry)
        case .evey:
            return try JSONDecoder().decode(EveySessionList.self, from: data).sessions?.map(\.entry) ?? []
        }
    }

    private static func episodeLabel(_ season: Int?, _ episode: Int?) -> String? {
        guard let season, let episode else { return nil }
        return "S\(season), E\(episode)"
    }

    private struct JellyfinSession: Decodable {
        struct Item: Decodable {
            var Name: String?
            var SeriesName: String?
            var ParentIndexNumber: Int?
            var IndexNumber: Int?
            var RunTimeTicks: Double?
        }
        struct State: Decodable {
            var PositionTicks: Double?
            var IsPaused: Bool?
            var PlayMethod: String?
        }

        var Id: String?
        var UserName: String?
        var DeviceName: String?
        var NowPlayingItem: Item?
        var PlayState: State?

        /// Nil for a session that is only signed in.
        var entry: Entry? {
            guard let Id, let item = NowPlayingItem else { return nil }
            let series = item.SeriesName
            return Entry(
                id: Id,
                user: UserName ?? "Unknown user",
                device: DeviceName ?? "",
                title: series ?? item.Name ?? "Unknown title",
                episode: series == nil ? nil : SessionsSnapshot.episodeLabel(item.ParentIndexNumber, item.IndexNumber),
                position: (PlayState?.PositionTicks ?? 0) / 10_000_000,
                runtime: (item.RunTimeTicks ?? 0) / 10_000_000,
                isPaused: PlayState?.IsPaused ?? false,
                isTranscoding: PlayState?.PlayMethod == "Transcode"
            )
        }
    }

    private struct EveySessionList: Decodable {
        struct Session: Decodable {
            var sessionId: String
            var username: String?
            var mediaTitle: String?
            var seriesTitle: String?
            var deviceName: String?
            var positionMs: String?
            var durationMs: String?
            var isPaused: Bool?
            var playMethod: String?

            var entry: Entry {
                let series = seriesTitle.flatMap { $0.isEmpty ? nil : $0 }
                return Entry(
                    id: sessionId,
                    user: username ?? "User",
                    device: deviceName ?? "",
                    title: series ?? mediaTitle ?? "Unknown title",
                    episode: series == nil ? nil : mediaTitle,
                    position: (Double(positionMs ?? "") ?? 0) / 1000,
                    runtime: (Double(durationMs ?? "") ?? 0) / 1000,
                    isPaused: isPaused ?? false,
                    isTranscoding: playMethod?.lowercased().contains("transcode") ?? false
                )
            }
        }

        var sessions: [Session]?
    }
}
