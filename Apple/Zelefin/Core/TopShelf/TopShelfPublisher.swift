#if os(tvOS)
import Foundation
import TVServices

/// Hands the Home screen's featured titles to the Top Shelf extension, so the Apple TV Home Screen shows them
/// when Zelefin sits in the top row.
@MainActor
enum TopShelfPublisher {
    private static let limit = 8

    static func publish(session: SessionStore) {
        var snapshot = TopShelfSnapshot(entries: [])
        if session.isSignedIn, !session.isReviewDemo,
           let library = session.library, let serverURL = session.session?.serverURL {
            // Featured first, then whatever is already on Continue Watching / Next Up.
            var seen = Set<String>()
            let pool = session.homeLayout.featured + session.homeLayout.sections.prefix(2).flatMap(\.items)
            for item in pool where snapshot.entries.count < limit {
                guard seen.insert(item.id).inserted,
                      let image = library.backdropURL(for: item, maxWidth: 1920) else { continue }
                let share = TitleShare.make(item: item, serverURL: serverURL, serverName: nil)
                let isEpisode = item.kind == .episode
                snapshot.entries.append(.init(
                    title: isEpisode ? (item.seriesName ?? item.name) : item.name,
                    subtitle: isEpisode ? item.name : item.year.map(String.init),
                    summary: item.spoilerSafeOverview,
                    imageURL: image,
                    link: share.zelefinURL
                ))
            }
        }
        guard snapshot != TopShelfSnapshot.load() else { return }
        snapshot.save()
        TVTopShelfContentProvider.topShelfContentDidChange()
    }
}
#endif
