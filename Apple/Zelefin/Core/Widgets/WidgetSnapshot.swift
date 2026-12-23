import Foundation

/// What the Continue Watching widget shows. The app writes it, with the pictures, into the shared
/// container: the widget has no sign-in of its own to fetch anything with.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var title: String
        /// "Continue" or "Next", with the season and episode when there is one.
        var caption: String
        /// File names inside the shared container: the plain picture, and the small one with the title's logo.
        var image: String?
        var thumbnail: String?
        /// `zelefin://item?...`, which the app opens on that title.
        var link: URL
    }

    var entries: [Entry]

    static let appGroup = "group.app.zelefin.client"
    static let kind = "app.zelefin.client.continue-watching"

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget", isDirectory: true)
    }

    static func load() -> WidgetSnapshot? {
        guard let url = folder?.appendingPathComponent("widget.json"), let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let folder = Self.folder, let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent("widget.json"), options: .atomic)
    }
}
