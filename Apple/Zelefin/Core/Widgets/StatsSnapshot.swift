import Foundation

/// What the stats widget shows, worked out by the app.
struct StatsSnapshot: Codable, Equatable, Sendable {
    struct Figure: Codable, Equatable, Sendable {
        var value: String
        var label: String
    }

    struct Bar: Codable, Equatable, Sendable {
        var label: String
        var value: Double
    }

    /// The span the figures cover, such as "This week".
    var period: String
    var watched: String
    var figures: [Figure]
    var bars: [Bar]

    static let kind = "app.zelefin.client.stats"

    private static var file: URL? { WidgetSnapshot.folder?.appendingPathComponent("stats.json") }

    static func load() -> StatsSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save() {
        guard let folder = WidgetSnapshot.folder, let file = Self.file,
              let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    static func remove() {
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
