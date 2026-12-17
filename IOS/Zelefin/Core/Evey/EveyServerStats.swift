import Foundation

// Evey's own figures for the whole server, which only an administrator may see.

/// Evey sends large numbers as text.
private struct EveyNumber: Decodable {
    let value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
        } else {
            value = Double((try? container.decode(String.self)) ?? "") ?? 0
        }
    }
}

struct EveyServerStats {
    struct Title: Identifiable {
        let id: String
        let name: String
        let plays: Int
        let viewers: Int
    }

    struct Viewer: Identifiable {
        let id: String
        let name: String
        let plays: Int
        let watchTime: TimeInterval
    }

    struct Play: Identifiable {
        let id: String
        let title: String
        let user: String
        let device: String
        let started: Date?
    }

    /// The newest reading of the server's load.
    struct Load {
        let streams: Int
        let transcodes: Int
        let cpu: Double
        let memory: Double
        let networkIn: Double
        let networkOut: Double
        let diskRead: Double
        let diskWrite: Double
        let storageUsed: Double
        let storageTotal: Double
    }

    var plays = 0
    var watchTime: TimeInterval = 0
    var users = 0
    var titles = 0
    var librarySize: Double = 0
    var popular: [Title] = []
    var viewers: [Viewer] = []
    var recent: [Play] = []
    var load: Load?
}

/// The signed-in profile's own figures, the ones Evey's /profile/stats page shows.
struct EveyMyStats {
    struct Genre: Identifiable {
        let id: String
        let watchTime: TimeInterval
        let percent: Int
    }

    struct Month: Identifiable {
        let id: Date
        let hours: Double
    }

    struct Title: Identifiable {
        let id: String
        let name: String
        let plays: Int
        let watchTime: TimeInterval
    }

    var watchTime: TimeInterval = 0
    var plays = 0
    var titles = 0
    var genres: [Genre] = []
    /// The last twelve months, oldest first, quiet ones included.
    var months: [Month] = []
    var mostPlayed: [Title] = []

    var favouriteGenre: String { genres.first?.id ?? "-" }
    var isEmpty: Bool { plays == 0 }

    /// Written as the web writes it, so the two read the same.
    static func watched(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if seconds > 0, minutes == 0 { return "< 1m" }
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

extension EveyLibraryClient {
    func myStats() async throws -> EveyMyStats {
        struct Response: Decodable {
            struct Genre: Decodable {
                var genre: String?
                var totalTimeMs: EveyNumber?
                var percent: EveyNumber?
            }
            struct Month: Decodable {
                var year: Int?
                var month: Int?
                var totalTimeMs: EveyNumber?
            }
            struct Title: Decodable {
                var mediaItemId: String?
                var title: String?
                var playCount: EveyNumber?
                var totalTimeMs: EveyNumber?
            }
            var totalWatchTimeMs: EveyNumber?
            var totalPlays: EveyNumber?
            var uniqueItemsWatched: EveyNumber?
            var genres: [Genre]?
            var byMonth: [Month]?
            var mostPlayed: [Title]?
        }

        guard let profile = api.profileID else { throw ZelefinError.missingUser }
        let raw = try await api.decode(Response.self, "/api/v1/activity/stats/user/\(profile)")
        func seconds(_ milliseconds: EveyNumber?) -> TimeInterval { (milliseconds?.value ?? 0) / 1000 }

        var stats = EveyMyStats()
        stats.watchTime = seconds(raw.totalWatchTimeMs)
        stats.plays = Int(raw.totalPlays?.value ?? 0)
        stats.titles = Int(raw.uniqueItemsWatched?.value ?? 0)
        stats.genres = (raw.genres ?? [])
            // Evey lists tied genres in a different order each time, so ties go alphabetically.
            .sorted {
                let (a, b) = (seconds($0.totalTimeMs), seconds($1.totalTimeMs))
                return a != b ? a > b : ($0.genre ?? "") < ($1.genre ?? "")
            }
            .prefix(8)
            .compactMap { genre in
                genre.genre.map { .init(id: $0, watchTime: seconds(genre.totalTimeMs), percent: Int((genre.percent?.value ?? 0).rounded())) }
            }
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.dateComponents([.year, .month], from: Date())
        let thisMonth = calendar.date(from: now) ?? Date()
        stats.months = (0 ..< 12).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .month, value: -back, to: thisMonth) else { return nil }
            let parts = calendar.dateComponents([.year, .month], from: date)
            let found = raw.byMonth?.first { $0.year == parts.year && $0.month == parts.month }
            return .init(id: date, hours: seconds(found?.totalTimeMs) / 3600)
        }
        stats.mostPlayed = (raw.mostPlayed ?? []).enumerated().map { index, title in
            .init(id: title.mediaItemId ?? "\(index)", name: title.title ?? "Unknown", plays: Int(title.playCount?.value ?? 0), watchTime: seconds(title.totalTimeMs))
        }
        return stats
    }

    func isServerAdmin() async -> Bool {
        struct Me: Decodable { var isAdmin: Bool? }
        return (try? await api.decode(Me.self, "/api/v1/users/me"))?.isAdmin == true
    }

    func serverStats() async throws -> EveyServerStats {
        struct Totals: Decodable {
            struct Title: Decodable {
                var mediaItemId: String?
                var title: String?
                var playCount: EveyNumber?
                var uniqueViewers: EveyNumber?
            }
            struct User: Decodable {
                var userId: String?
                var username: String?
                var playCount: EveyNumber?
                var totalWatchTimeMs: EveyNumber?
            }
            var totalPlays: EveyNumber?
            var totalUsers: EveyNumber?
            var totalMediaItems: EveyNumber?
            var totalStorageBytes: EveyNumber?
            var totalPlayTimeMs: EveyNumber?
            var popularMedia: [Title]?
            var activeUsers: [User]?
        }
        struct History: Decodable {
            struct Entry: Decodable {
                var id: String?
                var mediaTitle: String?
                var username: String?
                var profileName: String?
                var deviceName: String?
                var clientName: String?
                var startedAt: String?
            }
            var entries: [Entry]?
        }
        struct Metrics: Decodable {
            struct Reading: Decodable {
                var activeStreams: EveyNumber?
                var activeTranscodes: EveyNumber?
                var cpuPercent: EveyNumber?
                var memoryPercent: EveyNumber?
                var networkRxBps: EveyNumber?
                var networkTxBps: EveyNumber?
                var diskReadBps: EveyNumber?
                var diskWriteBps: EveyNumber?
                var storageUsedBytes: EveyNumber?
                var storageTotalBytes: EveyNumber?
            }
            var metrics: [Reading]?
        }

        let totals = try await api.decode(Totals.self, "/api/v1/activity/stats/server")
        // The totals are the page; a missing history or load reading only leaves its card out.
        let history = try? await api.decode(History.self, "/api/v1/activity/history")
        let metrics = try? await api.decode(Metrics.self, "/api/v1/activity/metrics")

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()

        var stats = EveyServerStats()
        stats.plays = Int(totals.totalPlays?.value ?? 0)
        stats.watchTime = (totals.totalPlayTimeMs?.value ?? 0) / 1000
        stats.users = Int(totals.totalUsers?.value ?? 0)
        stats.titles = Int(totals.totalMediaItems?.value ?? 0)
        stats.librarySize = totals.totalStorageBytes?.value ?? 0
        stats.popular = (totals.popularMedia ?? []).prefix(10).enumerated().map { index, raw in
            .init(id: raw.mediaItemId ?? "\(index)", name: raw.title ?? "Untitled", plays: Int(raw.playCount?.value ?? 0), viewers: Int(raw.uniqueViewers?.value ?? 0))
        }
        stats.viewers = (totals.activeUsers ?? []).prefix(10).enumerated().map { index, raw in
            .init(id: raw.userId ?? "\(index)", name: raw.username ?? "User", plays: Int(raw.playCount?.value ?? 0), watchTime: (raw.totalWatchTimeMs?.value ?? 0) / 1000)
        }
        stats.recent = (history?.entries ?? []).prefix(20).enumerated().map { index, raw in
            let user = raw.username ?? "User"
            let profile = raw.profileName.flatMap { $0 == user || $0.isEmpty ? nil : $0 }
            return .init(
                id: raw.id ?? "\(index)",
                title: raw.mediaTitle ?? "Untitled",
                user: profile.map { "\(user) (\($0))" } ?? user,
                device: [raw.clientName, raw.deviceName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                started: raw.startedAt.flatMap { formatter.date(from: $0) ?? plain.date(from: $0) }
            )
        }
        stats.load = metrics?.metrics?.last.map {
            .init(
                streams: Int($0.activeStreams?.value ?? 0),
                transcodes: Int($0.activeTranscodes?.value ?? 0),
                cpu: $0.cpuPercent?.value ?? 0,
                memory: $0.memoryPercent?.value ?? 0,
                networkIn: $0.networkRxBps?.value ?? 0,
                networkOut: $0.networkTxBps?.value ?? 0,
                diskRead: $0.diskReadBps?.value ?? 0,
                diskWrite: $0.diskWriteBps?.value ?? 0,
                storageUsed: $0.storageUsedBytes?.value ?? 0,
                storageTotal: $0.storageTotalBytes?.value ?? 0
            )
        }
        return stats
    }
}
