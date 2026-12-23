import SwiftUI

/// Hides the picture and description of episodes not started yet, so they can't give the story away.
enum SpoilerProtection {
    static let key = "zelefin.hide-spoilers"
    static let placeholder = "Hidden until you watch it."

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    static func hides(_ item: MediaItem, isOn: Bool = isOn) -> Bool {
        isOn && item.kind == .episode && !item.isWatched && item.playbackPosition <= 0
    }
}

extension MediaItem {
    var spoilerSafeOverview: String? {
        guard SpoilerProtection.hides(self), overview?.isEmpty == false else { return overview }
        return SpoilerProtection.placeholder
    }
}

extension View {
    /// Blurs an episode's still while it would give something away.
    func spoilerBlur(_ item: MediaItem) -> some View {
        modifier(SpoilerBlur(item: item))
    }
}

private struct SpoilerBlur: ViewModifier {
    let item: MediaItem
    @AppStorage(SpoilerProtection.key) private var isOn = false

    func body(content: Content) -> some View {
        content.blur(radius: SpoilerProtection.hides(item, isOn: isOn) ? 24 : 0, opaque: true)
    }
}
