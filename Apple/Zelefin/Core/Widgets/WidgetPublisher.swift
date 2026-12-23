#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import UIKit
import WidgetKit

/// Hands Continue Watching and Next Up to the Home Screen widget.
@MainActor
enum WidgetPublisher {
    private static let limit = 3
    private static let maxPixelWidth: CGFloat = 800
    private static var running: Task<Void, Never>?

    static func publish(session: SessionStore) {
        running?.cancel()
        var seen = Set<String>()
        var items: [MediaItem] = []
        var library: (any LibraryServing)?
        var serverURL: URL?
        if session.isSignedIn, !session.isReviewDemo, let current = session.library, let url = session.session?.serverURL {
            library = current
            serverURL = url
            for item in session.homeLayout.sections.filter({ $0.id == "continue" || $0.id == "next-up" }).flatMap(\.items)
            where items.count < limit && seen.insert(item.id).inserted {
                items.append(item)
            }
        }
        running = Task { [items, library, serverURL] in
            var entries: [WidgetSnapshot.Entry] = []
            for item in items {
                guard let library, let serverURL else { break }
                let isEpisode = item.kind == .episode
                var caption = item.playbackPosition > 0 ? "Continue" : "Next"
                if isEpisode, let season = item.seasonIndex, let episode = item.episodeIndex {
                    caption += " · S\(season), E\(episode)"
                }
                let picture = await load(library.backdropURL(for: item, maxWidth: Int(maxPixelWidth)))
                // Home's lists can leave the logo out (Evey's do), so ask about the title itself then.
                var logoSource = library.logoURL(for: item, maxHeight: 200)
                if logoSource == nil, let full = try? await library.item(id: isEpisode ? (item.seriesID ?? item.id) : item.id) {
                    logoSource = library.logoURL(for: full, maxHeight: 200)
                }
                let logo = await load(logoSource)
                entries.append(.init(
                    id: item.id,
                    title: isEpisode ? (item.seriesName ?? item.name) : item.name,
                    caption: caption,
                    image: picture.flatMap { save(shrunk($0), named: "\(item.id).jpg") },
                    thumbnail: picture.flatMap { save(thumbnail($0, logo: logo), named: "\(item.id)-small.jpg") },
                    link: TitleShare.make(item: item, serverURL: serverURL, serverName: nil).zelefinURL
                ))
            }
            guard !Task.isCancelled else { return }
            WidgetSnapshot(entries: entries).save()
            removePictures(except: entries)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
        }
    }

    /// Drops the pictures of titles that have left the widget, and all of them after signing out.
    private static func removePictures(except entries: [WidgetSnapshot.Entry]) {
        guard let folder = WidgetSnapshot.folder else { return }
        let keep = Set(entries.flatMap { [$0.image, $0.thumbnail].compactMap { $0 } } + ["widget.json", "stats.json", "sessions.json"])
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where !keep.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func load(_ url: URL?) async -> UIImage? {
        guard let url else { return nil }
        var request = URLRequest(url: url)
        AccessGateway.apply(&request)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }

    // Servers may send the full-size picture whatever width was asked for, and iOS draws a widget
    // as a blank box when its images are too large, so both sizes are drawn here.
    private static func shrunk(_ image: UIImage) -> Data {
        let width = min(maxPixelWidth, image.size.width * image.scale)
        let size = CGSize(width: width, height: width * image.size.height / image.size.width)
        return render(size) { image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// A 16:9 card with the title's logo on it, like artwork with the name already printed.
    private static func thumbnail(_ image: UIImage, logo: UIImage?) -> Data {
        let size = CGSize(width: 480, height: 270)
        return render(size) {
            let fill = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            image.draw(in: CGRect(
                x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                width: drawn.width, height: drawn.height
            ))
            guard let logo else { return }
            UIColor.black.withAlphaComponent(0.3).setFill()
            UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), .normal)
            let fit = min(size.width * 0.72 / logo.size.width, size.height * 0.45 / logo.size.height)
            let box = CGSize(width: logo.size.width * fit, height: logo.size.height * fit)
            logo.draw(in: CGRect(
                x: (size.width - box.width) / 2, y: size.height - box.height - 24,
                width: box.width, height: box.height
            ))
        }
    }

    private static func render(_ size: CGSize, _ draw: () -> Void) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.82) { _ in draw() }
    }

    private static func save(_ data: Data, named name: String) -> String? {
        guard let folder = WidgetSnapshot.folder else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        return name
    }
}
#endif
