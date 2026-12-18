import TVServices

/// The Apple TV Home Screen's Top Shelf: a carousel of the titles the app last published. Select opens the title in
/// Zelefin.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        guard let snapshot = TopShelfSnapshot.load(), !snapshot.entries.isEmpty else {
            completionHandler(nil)
            return
        }
        let items: [TVTopShelfCarouselItem] = snapshot.entries.enumerated().map { index, entry in
            let item = TVTopShelfCarouselItem(identifier: "\(index)-\(entry.link.absoluteString)")
            item.title = entry.title
            item.summary = entry.summary
            item.contextTitle = entry.subtitle
            item.setImageURL(entry.imageURL, for: [.screenScale1x, .screenScale2x])
            let action = TVTopShelfAction(url: entry.link)
            item.displayAction = action
            item.playAction = action
            return item
        }
        completionHandler(TVTopShelfCarouselContent(style: .details, items: items))
    }
}
