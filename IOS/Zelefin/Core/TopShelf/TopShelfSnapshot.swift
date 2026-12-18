import Foundation

/// What the Apple TV Home Screen's Top Shelf shows: a short list of titles written by the app and read by the
/// Top Shelf extension. Shared by both targets, so it uses nothing but Foundation.
struct TopShelfSnapshot: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var title: String
        var subtitle: String?
        var summary: String?
        var imageURL: URL
        /// `zelefin://item?...`, which the app opens on that title.
        var link: URL
    }

    var entries: [Entry]

    static let appGroup = "group.app.zelefin.client"
    private static let fileName = "topshelf.json"

    private static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
    }

    static func load() -> TopShelfSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TopShelfSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
