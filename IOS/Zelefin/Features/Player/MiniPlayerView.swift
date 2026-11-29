import SwiftUI
import UIKit

/// Shared zoom between the mini player artwork and the full-screen player, like Apple Music's
/// Now Playing. `RootView` owns the namespace; the accessory marks the source.
enum NowPlayingTransition {
    static let sourceID = "now-playing-artwork"
    static let artworkCornerRadius: CGFloat = 6
}

extension EnvironmentValues {
    @Entry var nowPlayingTransition: Namespace.ID? = nil
    /// Set inside sheets: the root player cannot present over an open sheet.
    @Entry var playsInLocalCover = false
}

extension View {
    /// The mini player (and so the zoom source) only exists on iOS 26; earlier systems keep the
    /// standard full-screen slide.
    @ViewBuilder
    func nowPlayingZoom(in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            navigationTransition(.zoom(sourceID: NowPlayingTransition.sourceID, in: namespace))
        } else {
            self
        }
    }

    /// Hands a screen's `playingItem` to the root player instead of presenting a local one.
    func presentsPlayerFromRoot(_ item: Binding<MediaItem?>, onDismiss: (() -> Void)? = nil) -> some View {
        modifier(RootPlayerRouting(item: item, onDismiss: onDismiss))
    }
}

private struct RootPlayerRouting: ViewModifier {
    @Environment(SessionStore.self) private var session
    @Environment(\.playsInLocalCover) private var playsInLocalCover
    @Binding var item: MediaItem?
    var onDismiss: (() -> Void)?
    @State private var awaitingDismiss = false

    func body(content: Content) -> some View {
        if playsInLocalCover {
            content.fullScreenCover(item: $item, onDismiss: onDismiss) { item in
                PlayerView(item: item)
            }
        } else {
            routed(content)
        }
    }

    private func routed(_ content: Content) -> some View {
        content
            .onChange(of: item) { _, next in
                guard let next else { return }
                item = nil
                awaitingDismiss = true
                session.presentPlayer(next)
            }
            .onChange(of: session.pendingPlayerItem == nil) { _, closed in
                guard closed, awaitingDismiss else { return }
                awaitingDismiss = false
                onDismiss?()
            }
    }
}

/// Now Playing chip that lives in the system tab-bar accessory.
/// Scroll-down / scroll-up motion is owned by `tabBarMinimizeBehavior` on `MainTabView`.
struct MiniPlayerView: View {
    var body: some View {
        if #available(iOS 26.0, tvOS 26.0, *) {
            MiniPlayerAccessory()
        }
    }
}

@available(iOS 26.0, tvOS 26.0, *)
private struct MiniPlayerAccessory: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.nowPlayingTransition) private var transition

    var body: some View {
        if let item = session.nowPlayingItem {
            Group {
                if placement == .inline {
                    compact(item)
                } else {
                    expanded(item)
                }
            }
        }
    }

    private func expanded(_ item: MediaItem) -> some View {
        HStack(spacing: 10) {
            artwork(item, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.continueWatchingTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let subtitle = subtitle(for: item) {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            transportButton(systemImage: "play.fill", label: AppLanguage.string("common.play", default: "Play")) {
                session.presentNowPlaying()
            }
            transportButton(systemImage: "forward.fill", label: AppLanguage.string("common.next", default: "Next")) {
                session.presentNowPlaying()
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            session.presentNowPlaying()
        }
        .contextMenu {
            Button(AppLanguage.string("common.play", default: "Play")) { session.presentNowPlaying() }
            Button(AppLanguage.string("player.stop", default: "Stop"), role: .destructive) { session.clearNowPlaying() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: item))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text(AppLanguage.string("common.close", default: "Close"))) {
            session.clearNowPlaying()
        }
    }

    private func compact(_ item: MediaItem) -> some View {
        HStack(spacing: 8) {
            artwork(item, size: 26)
            Text(item.continueWatchingTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 6)
            transportButton(systemImage: "xmark", label: AppLanguage.string("common.close", default: "Close")) {
                session.clearNowPlaying()
            }
            transportButton(systemImage: "play.fill", label: AppLanguage.string("common.play", default: "Play")) {
                session.presentNowPlaying()
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            session.presentNowPlaying()
        }
        .contextMenu {
            Button(AppLanguage.string("common.play", default: "Play")) { session.presentNowPlaying() }
            Button(AppLanguage.string("player.stop", default: "Stop"), role: .destructive) { session.clearNowPlaying() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: item))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text(AppLanguage.string("common.close", default: "Close"))) {
            session.clearNowPlaying()
        }
    }

    @ViewBuilder
    private func artwork(_ item: MediaItem, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: NowPlayingTransition.artworkCornerRadius, style: .continuous)
        let image = PosterImage(
            url: session.library?.primaryURL(for: item, maxHeight: 80),
            aspectRatio: 1,
            contentMode: .fill
        )
        .frame(width: size, height: size)
        .clipShape(shape)
        .accessibilityHidden(true)
        if let transition {
            image.matchedTransitionSource(id: NowPlayingTransition.sourceID, in: transition) { source in
                source.clipShape(shape)
            }
        } else {
            image
        }
    }

    private func transportButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func subtitle(for item: MediaItem) -> String? {
        if let episode = item.episodeLabel, !episode.isEmpty {
            return episode
        }
        return item.recentlyWatchedCaption
    }

    private func accessibilityLabel(for item: MediaItem) -> String {
        if let subtitle = subtitle(for: item) {
            return "Now Playing, \(item.continueWatchingTitle), \(subtitle)"
        }
        return "Now Playing, \(item.continueWatchingTitle)"
    }
}

/// Applies the system mini-player accessory and dock collapse on scroll.
struct MiniPlayerDockChrome: ViewModifier {
    var isEnabled: Bool

    func body(content: Content) -> some View {
        #if os(tvOS)
        content
        #else
        if #available(iOS 26.1, *) {
            content
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory(isEnabled: isEnabled) {
                    MiniPlayerView()
                }
                .background(MiniPlayerDragShield(isActive: isEnabled))
        } else if #available(iOS 26.0, *) {
            content
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory {
                    if isEnabled {
                        MiniPlayerView()
                    }
                }
                .background(MiniPlayerDragShield(isActive: isEnabled))
        } else {
            content
        }
        #endif
    }
}

/// Which pans a swipe through the black home-indicator band is allowed to move.
/// Scroll views still drive `tabBarMinimizeBehavior`. The accessory's own pan does not.
enum MiniPlayerHomeBand {
    static func shouldSilencePan(
        viewFrame: CGRect,
        windowBounds: CGRect,
        className: String,
        isScrollView: Bool,
        isTabBar: Bool,
        isControl: Bool
    ) -> Bool {
        if isScrollView || isTabBar || isControl { return false }
        let name = className.lowercased()
        if name.contains("scrollview") { return false }
        if name.contains("floatingtabbar") { return false }
        if name.contains("accessory") { return true }
        let band = CGRect(
            x: windowBounds.minX,
            y: windowBounds.maxY - 48,
            width: windowBounds.width,
            height: 48
        )
        guard viewFrame.intersects(band) else { return false }
        guard viewFrame.height > 20, viewFrame.height < windowBounds.height * 0.45 else { return false }
        guard viewFrame.width > windowBounds.width * 0.4 else { return false }
        return true
    }
}

/// The now-playing accessory's pan covers the black band behind the home indicator.
/// A swipe there morphs the icon between the inline and expanded slots. Scrolling still
/// collapses the bar through `tabBarMinimizeBehavior`; this only turns that pan off.
private struct MiniPlayerDragShield: UIViewRepresentable {
    var isActive: Bool

    func makeUIView(context: Context) -> ShieldView {
        let view = ShieldView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: ShieldView, context: Context) {
        uiView.isPhone = UIDevice.current.userInterfaceIdiom == .phone
        uiView.isActive = isActive
        uiView.apply()
    }

    static func dismantleUIView(_ uiView: ShieldView, coordinator: ()) {
        uiView.restore()
    }

    final class ShieldView: UIView {
        var isActive = false
        var isPhone = false
        private var disabled: [UIPanGestureRecognizer] = []
        private var retriesLeft = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            guard isActive, isPhone, window != nil else {
                restore()
                return
            }
            silenceAccessoryPans()
            // The accessory is installed after this view, so look again once it is on screen.
            guard retriesLeft == 0 else { return }
            retriesLeft = 4
            retry()
        }

        func restore() {
            retriesLeft = 0
            for pan in disabled {
                pan.isEnabled = true
            }
            disabled.removeAll()
        }

        private func retry() {
            guard retriesLeft > 0 else { return }
            retriesLeft -= 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.isActive, self.isPhone, self.window != nil else { return }
                self.silenceAccessoryPans()
                self.retry()
            }
        }

        private func silenceAccessoryPans() {
            guard let window else { return }
            var stack = window.subviews
            var index = 0
            while index < stack.count {
                let view = stack[index]
                index += 1
                if view is UIScrollView { continue }
                if shouldSilence(view, in: window) {
                    for case let pan as UIPanGestureRecognizer in view.gestureRecognizers ?? [] where pan.isEnabled {
                        pan.isEnabled = false
                        disabled.append(pan)
                    }
                }
                stack.append(contentsOf: view.subviews)
            }
        }

        /// Short, wide chrome that reaches into the home-indicator band. Full-screen
        /// containers and the scroll view stay interactive.
        private func shouldSilence(_ view: UIView, in window: UIWindow) -> Bool {
            if view is UIScrollView || view is UITabBar || view is UIControl { return false }
            let name = String(describing: type(of: view)).lowercased()
            if name.contains("scrollview") { return false }
            return MiniPlayerHomeBand.shouldSilencePan(
                viewFrame: view.convert(view.bounds, to: window),
                windowBounds: window.bounds,
                className: name,
                isScrollView: false,
                isTabBar: false,
                isControl: false
            )
        }
    }
}
