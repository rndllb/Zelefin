import SwiftUI
import UIKit

/// Hides the picture and description of episodes not started yet, so they can't give the story away.
/// The first episode of a show nobody has started stays visible.
enum SpoilerProtection {
    static let key = "zelefin.hide-spoilers"
    static let placeholder = "Hidden until you watch it."

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    @MainActor
    static func hides(_ item: MediaItem, isOn: Bool = isOn) -> Bool {
        isOn && item.kind == .episode && !item.isWatched && item.playbackPosition <= 0 && !item.isUnreleasedEpisode
            && !UnstartedShows.shared.opens(with: item)
    }

    /// The first episode of a show when none of `episodes` (all of that show's) has been started.
    static func openingEpisode(of episodes: [MediaItem]) -> MediaItem? {
        guard !episodes.contains(where: { $0.isWatched || $0.playbackPosition > 0 || $0.isYouTube }) else { return nil }
        return MediaItem.orderedShowEpisodes(episodes.filter { $0.kind == .episode }, seasons: []).first
    }

    /// Still covered in the interface. Top Shelf keeps using `hides`, because it cannot be tapped.
    @MainActor
    static func isConcealed(_ item: MediaItem, isOn: Bool = isOn) -> Bool {
        hides(item, isOn: isOn) && !SpoilerReveal.shared.isRevealed(item.id)
    }

    /// First activation uncovers the episode. Returns false when the caller should continue.
    @MainActor
    static func uncoverIfNeeded(_ item: MediaItem) -> Bool {
        guard isConcealed(item) || SpoilerReveal.shared.isPending(item.id) else { return false }
        if SpoilerReveal.shared.isPending(item.id) { return true }
        SpoilerReveal.shared.reveal(item.id)
        return true
    }
}

/// Which shows haven't been started, and the episode each one opens with. A show's page hands over its
/// episodes; a card anywhere else looks its show up.
@MainActor
@Observable
final class UnstartedShows {
    static let shared = UnstartedShows()

    /// Show ID to its opening episode's ID, or "" once the show has been started.
    private var openers: [String: String] = [:]
    @ObservationIgnored private var load: ((String) async throws -> [MediaItem])?
    @ObservationIgnored private var lookups: [String: Task<Void, Never>] = [:]

    func use(_ library: (any LibraryServing)?) {
        load = library.map { library in { try await library.episodes(seriesID: $0) } }
        lookups.values.forEach { $0.cancel() }
        lookups = [:]
        openers = [:]
    }

    func opens(with episode: MediaItem) -> Bool {
        guard let show = episode.seriesDetailItemID else { return false }
        return openers[show] == episode.id
    }

    /// `episodes` must be the whole show: a part of it could name the wrong first episode.
    func record(show: String, episodes: [MediaItem]) {
        guard !episodes.isEmpty else { return }
        let show = episodes.lazy.compactMap(\.seriesDetailItemID).first ?? show
        lookups.removeValue(forKey: show)?.cancel()
        store(SpoilerProtection.openingEpisode(of: episodes)?.id ?? "", for: show)
    }

    /// A cached list may be older than what is already known.
    func recordCached(show: String, episodes: [MediaItem]) {
        let show = episodes.lazy.compactMap(\.seriesDetailItemID).first ?? show
        guard openers[show] == nil, !episodes.isEmpty else { return }
        store(SpoilerProtection.openingEpisode(of: episodes)?.id ?? "", for: show)
    }

    func noteStarted(_ item: MediaItem) {
        guard !item.isYouTube, let show = show(of: item) else { return }
        lookups.removeValue(forKey: show)?.cancel()
        store("", for: show)
    }

    func noteUnwatched(_ item: MediaItem) {
        guard let show = show(of: item), openers[show] != nil else { return }
        refresh(show)
    }

    func needsLookup(_ episode: MediaItem) -> Bool {
        guard !episode.isYouTube, (episode.episodeIndex ?? 1) <= 1, let show = episode.seriesDetailItemID else { return false }
        return openers[show] == nil
    }

    func lookUp(_ episode: MediaItem) {
        guard needsLookup(episode), let show = episode.seriesDetailItemID, lookups[show] == nil else { return }
        refresh(show)
    }

    private func refresh(_ show: String) {
        guard let load else { return }
        lookups[show]?.cancel()
        lookups[show] = Task { [weak self] in
            let episodes = try? await load(show)
            guard let self, !Task.isCancelled else { return }
            self.lookups[show] = nil
            guard let episodes else { return }
            self.store(SpoilerProtection.openingEpisode(of: episodes)?.id ?? "", for: show)
        }
    }

    private func store(_ opener: String, for show: String) {
        if openers[show] != opener { openers[show] = opener }
    }

    private func show(of item: MediaItem) -> String? {
        item.kind == .series ? item.id : item.seriesDetailItemID
    }
}

/// Session-only reveals. Leaving the app covers the episode again.
@MainActor
@Observable
final class SpoilerReveal {
    static let shared = SpoilerReveal()

    private var revealed: Set<String> = []
    private var pending: Set<String> = []
    private var pendingStartedAt: [String: Date] = [:]

    func isRevealed(_ id: String) -> Bool { revealed.contains(id) }
    func isPending(_ id: String) -> Bool { pending.contains(id) }
    func pendingStarted(_ id: String) -> Date? { pendingStartedAt[id] }

    func revealNow(_ id: String) {
        pending.remove(id)
        pendingStartedAt[id] = nil
        revealed.insert(id)
    }

    func reveal(_ id: String) {
        if UIAccessibility.isReduceMotionEnabled {
            revealNow(id)
        } else {
            requestReveal(id)
        }
    }

    func requestReveal(_ id: String) {
        guard !revealed.contains(id), !pending.contains(id) else { return }
        pending.insert(id)
        pendingStartedAt[id] = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(460))
            guard pending.contains(id) else { return }
            pending.remove(id)
            pendingStartedAt[id] = nil
            revealed.insert(id)
        }
    }
}

extension MediaItem {
    /// Non-interactive surfaces such as the Top Shelf.
    @MainActor
    var spoilerSafeOverview: String? {
        guard SpoilerProtection.hides(self), overview?.isEmpty == false else { return overview }
        return SpoilerProtection.placeholder
    }
}

extension View {
    /// Blurs an episode still and covers it with glitter until the episode is revealed.
    func spoilerBlur(_ item: MediaItem) -> some View {
        modifier(SpoilerBlur(item: item))
    }

    fileprivate func looksUpUnstartedShow(_ item: MediaItem, isOn: Bool) -> some View {
        onChange(of: SpoilerProtection.hides(item, isOn: isOn) && UnstartedShows.shared.needsLookup(item) ? item.id : nil, initial: true) { _, id in
            if id != nil { UnstartedShows.shared.lookUp(item) }
        }
    }
}

private struct SpoilerBlur: ViewModifier {
    let item: MediaItem
    @AppStorage(SpoilerProtection.key) private var isOn = false

    func body(content: Content) -> some View {
        let pending = SpoilerReveal.shared.isPending(item.id)
        let concealed = SpoilerProtection.isConcealed(item, isOn: isOn) || pending
        TimelineView(.animation(minimumInterval: pending ? 1.0 / 60.0 : 1, paused: !pending)) { timeline in
            let progress = pending ? revealProgress(at: timeline.date) : 0
            content
                .blur(radius: concealed ? 24 * (1 - progress) : 0, opaque: concealed && progress < 1)
                .overlay {
                    if concealed {
                        SpoilerCover(itemID: item.id, kind: .picture, interactive: false)
                    }
                }
        }
        .looksUpUnstartedShow(item, isOn: isOn)
    }

    private func revealProgress(at date: Date) -> CGFloat {
        let started = SpoilerReveal.shared.pendingStarted(item.id) ?? date
        return CGFloat(min(1, max(0, date.timeIntervalSince(started) / 0.46)))
    }
}

/// Description stand-in: a word-shaped glitter cloud until the episode is revealed.
struct SpoilerOverview<Visible: View>: View {
    let item: MediaItem
    var interactive = true
    @ViewBuilder var visible: () -> Visible
    @AppStorage(SpoilerProtection.key) private var isOn = false

    var body: some View {
        Group {
            if (item.overview?.isEmpty == false),
               SpoilerProtection.isConcealed(item, isOn: isOn) || SpoilerReveal.shared.isPending(item.id) {
                SpoilerTextCover(itemID: item.id, interactive: interactive, visible: visible)
            } else {
                visible()
            }
        }
        .looksUpUnstartedShow(item, isOn: isOn)
    }
}

/// Opens the destination only after a concealed episode has been revealed.
struct SpoilerNavigationLink<Destination: View, Label: View>: View {
    let item: MediaItem
    @ViewBuilder var destination: () -> Destination
    @ViewBuilder var label: () -> Label
    @AppStorage(SpoilerProtection.key) private var isOn = false

    var body: some View {
        if SpoilerProtection.isConcealed(item, isOn: isOn) || SpoilerReveal.shared.isPending(item.id) {
            Button {
                SpoilerReveal.shared.reveal(item.id)
            } label: {
                label()
            }
        } else {
            NavigationLink(destination: destination, label: label)
        }
    }
}

private struct SpoilerCover: View {
    enum Kind { case picture, text }

    let itemID: String
    var kind: Kind
    var interactive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let cover = SpoilerGlitter(itemID: itemID, kind: kind, reduceMotion: reduceMotion)
            .overlay { SpoilerBadge(compact: kind == .text, itemID: itemID) }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLanguage.string("spoiler.label", default: "Spoiler"))
            .accessibilityHint(AppLanguage.string("spoiler.reveal", default: "Reveal"))
            .accessibilityAddTraits(.isButton)

        if interactive {
            #if os(tvOS)
            Button {
                reveal()
            } label: {
                cover
            }
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
            #else
            cover
                .onTapGesture(perform: reveal)
            #endif
        } else {
            cover
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func reveal() {
        SpoilerReveal.shared.reveal(itemID)
    }
}

/// Threads-style text spoiler: glitter follows the words. No poster box and no Spoiler badge.
private struct SpoilerTextCover<Visible: View>: View {
    let itemID: String
    var interactive: Bool
    @ViewBuilder var visible: () -> Visible
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pending = SpoilerReveal.shared.isPending(itemID)
        let cover = ZStack(alignment: .topLeading) {
            SpoilerTextReveal(itemID: itemID, visible: visible)
            SpoilerGlitter(itemID: itemID, kind: .text, reduceMotion: reduceMotion)
                .mask {
                    // Keep the word mask through the reveal so the glitter never fills the text box.
                    ZStack(alignment: .topLeading) {
                        visible().blur(radius: pending ? 3.2 : 1.1)
                        visible().blur(radius: pending ? 5.4 : 2.2)
                        visible().blur(radius: pending ? 7.2 : 3.4).opacity(0.85)
                    }
                }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLanguage.string("spoiler.label", default: "Spoiler"))
        .accessibilityHint(AppLanguage.string("spoiler.reveal", default: "Reveal"))
        .accessibilityAddTraits(.isButton)

        if interactive {
            #if os(tvOS)
            Button {
                SpoilerReveal.shared.reveal(itemID)
            } label: {
                cover
            }
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
            #else
            cover
                .onTapGesture { SpoilerReveal.shared.reveal(itemID) }
            #endif
        } else {
            cover
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Hidden description that fades in while the word glitter dissolves.
private struct SpoilerTextReveal<Visible: View>: View {
    let itemID: String
    @ViewBuilder var visible: () -> Visible

    var body: some View {
        let pending = SpoilerReveal.shared.isPending(itemID)
        TimelineView(.animation(minimumInterval: pending ? 1.0 / 60.0 : 1, paused: !pending)) { timeline in
            visible()
                .opacity(pending ? revealAmount(at: timeline.date) : 0)
                .accessibilityHidden(true)
        }
    }

    private func revealAmount(at date: Date) -> Double {
        let started = SpoilerReveal.shared.pendingStarted(itemID) ?? date
        return min(1, max(0, date.timeIntervalSince(started) / 0.28))
    }
}

private struct SpoilerBadge: View {
    var compact: Bool
    var itemID: String

    var body: some View {
        let pending = SpoilerReveal.shared.isPending(itemID)
        TimelineView(.animation(minimumInterval: pending ? 1.0 / 60.0 : 1, paused: !pending)) { timeline in
            let fade = pending ? 1 - revealProgress(at: timeline.date) : 1
            Text(AppLanguage.string("spoiler.label", default: "Spoiler"))
                .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 8 : 10)
                .padding(.vertical, compact ? 3 : 5)
                .background(.black.opacity(0.55), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.5)
                }
                .opacity(fade)
        }
    }

    private func revealProgress(at date: Date) -> Double {
        let started = SpoilerReveal.shared.pendingStarted(itemID) ?? date
        return min(1, max(0, date.timeIntervalSince(started) / 0.46))
    }
}

/// White dots that drift and twinkle, then scatter when the spoiler is revealed.
private struct SpoilerGlitter: View {
    let itemID: String
    var kind: SpoilerCover.Kind
    var reduceMotion: Bool

    var body: some View {
        let pending = SpoilerReveal.shared.isPending(itemID)
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 60.0, paused: reduceMotion && !pending)) { timeline in
            let scatter = pending ? scatterAmount(at: timeline.date) : 0
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                draw(context: &context, size: size, time: time, scatter: scatter)
            }
            .background(kind == .picture ? Color.black.opacity(0.18 * (1 - scatter)) : Color.clear)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func scatterAmount(at date: Date) -> CGFloat {
        // Pending lasts 460ms. Ease the particles outward across that window.
        let started = SpoilerReveal.shared.pendingStarted(itemID) ?? date
        let progress = min(1, max(0, date.timeIntervalSince(started) / 0.46))
        return CGFloat(progress)
    }

    private func draw(context: inout GraphicsContext, size: CGSize, time: TimeInterval, scatter: CGFloat) {
        guard size.width > 1, size.height > 1 else { return }
        let count = particleCount(for: size)
        var rng = SpoilerRNG(seed: itemID)
        let fade = 1 - scatter
        for _ in 0..<count {
            let baseX = CGFloat(rng.next()) * size.width
            let baseY = CGFloat(rng.next()) * size.height
            let radius = kind == .text
                ? 0.42 + CGFloat(rng.next()) * 0.62
                : 0.28 + CGFloat(rng.next()) * 0.38
            let phase = Double(rng.next()) * .pi * 2
            let speed = 4.2 + Double(rng.next()) * 5.4
            let drift = kind == .text
                ? 0.45 + CGFloat(rng.next()) * 0.85
                : 2.4 + CGFloat(rng.next()) * 3.6
            let bright = 0.45 + CGFloat(rng.next()) * 0.55
            let twinkle = 0.25 + 0.75 * (0.5 + 0.5 * sin(time * speed + phase))
            let dx = CGFloat(sin(time * speed * 0.72 + phase)) * drift
            let dy = CGFloat(cos(time * speed * 0.64 + phase * 1.3)) * drift
            // Both reveals loosen and fade in place. Poster glitter stays inside the picture.
            let spread = scatter * 5.5
            let outwardX = CGFloat(cos(phase)) * spread
            let outwardY = CGFloat(sin(phase * 1.3)) * spread
            let x = baseX + dx + outwardX
            let y = baseY + dy + outwardY
            let alpha = bright * CGFloat(twinkle) * fade
            let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(alpha)))
        }
    }

    private func particleCount(for size: CGSize) -> Int {
        let area = size.width * size.height
        let density: CGFloat = kind == .picture ? 12 : 1.15
        return min(kind == .picture ? 1100 : 2400, max(kind == .picture ? 180 : 160, Int(area / density)))
    }
}

private struct SpoilerRNG {
    private var state: UInt64

    init(seed: String) {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        state = hash == 0 ? 0x9E37_79B9_7F4A_7C15 : hash
    }

    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
}
