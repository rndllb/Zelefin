import SwiftUI

/// Optional setting: pages sit on a soft, blurred gradient of the accent color instead of flat black.
enum PageBackdropPreferences {
    static let enabledKey = "zelefin.page-backdrops"
}

/// Optional setting: a title page sits on a blurred copy of that movie or show's backdrop.
enum TitlePageBackdropPreferences {
    static let enabledKey = "zelefin.title-page-backdrop"
    /// Extra artwork below the hero so the fade can finish over the page, not on a hard edge.
    static let heroBlendOverflow: CGFloat = 108

    static func heroArtHeight(_ height: CGFloat, enabled: Bool) -> CGFloat {
        enabled ? height + heroBlendOverflow : height
    }
}

/// Optional setting: Home sits on a blurred copy of the featured title. Separate from title pages.
enum HomeArtworkBackdropPreferences {
    static let enabledKey = "zelefin.home-artwork-backdrop"

    /// Home starts off and title pages start on, including existing installs, until the user changes either switch.
    static func applyDefaults() {
        let defaults = UserDefaults.standard
        let appliedKey = "zelefin.artwork-backdrop-defaults"
        guard defaults.object(forKey: appliedKey) == nil else { return }
        defaults.set(false, forKey: enabledKey)
        defaults.set(true, forKey: TitlePageBackdropPreferences.enabledKey)
        defaults.set(true, forKey: appliedKey)
    }
}

/// Softens the bottom of a title hero and fades it out so the blurred page backdrop shows through.
private struct TitleHeroArtworkBlend: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .overlay {
                    content
                        .blur(radius: 28)
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.42),
                                    .init(color: .black.opacity(0.9), location: 0.7),
                                    .init(color: .black, location: 1)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .clipped()
                        .allowsHitTesting(false)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.46),
                            .init(color: .black.opacity(0.62), location: 0.7),
                            .init(color: .black.opacity(0.22), location: 0.88),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        } else {
            content
        }
    }
}

/// Bottom of a title hero: a dark fade into the page when the backdrop is off, a light scrim that itself fades when it's on.
struct TitleHeroBottomFade: View {
    var enabled: Bool = true

    var body: some View {
        if enabled {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.38),
                    .init(color: .black.opacity(0.34), location: 0.68),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.28),
                    .init(color: Color.zelefinPage.opacity(0.55), location: 0.58),
                    .init(color: Color.zelefinPage.opacity(0.94), location: 0.86),
                    .init(color: Color.zelefinPage, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

extension View {
    func titleHeroArtworkBlend(enabled: Bool) -> some View {
        modifier(TitleHeroArtworkBlend(enabled: enabled))
    }

    /// Fades overview text out before MORE, instead of painting a page-colored plate over the blurred backdrop.
    func titleOverviewMoreMask(enabled: Bool, reserve: CGFloat) -> some View {
        mask {
            if enabled {
                HStack(spacing: 0) {
                    Rectangle().fill(.black)
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 36)
                    Color.clear.frame(width: max(reserve - 36, 0))
                }
            } else {
                Rectangle().fill(.black)
            }
        }
    }
}

/// Softens the overview into MORE. Off the blurred backdrop this stays the old page-colored fade.
struct TitleOverviewMoreFade: View {
    @AppStorage(TitlePageBackdropPreferences.enabledKey) private var titlePageBackdrop = true

    var body: some View {
        if titlePageBackdrop {
            Color.clear.frame(width: 28, height: 22)
        } else {
            LinearGradient(
                colors: [.clear, Color.zelefinPage.opacity(0.92)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 28, height: 22)
        }
    }
}

/// Full-page blurred artwork for a movie, show, or Discover title. Off leaves the usual page color.
struct TitlePageBackdrop: View {
    let url: URL?
    var placeholderURL: URL? = nil
    var enabled: Bool = true

    var body: some View {
        ZStack {
            Color.zelefinPage
            if enabled, url != nil || placeholderURL != nil {
                HeroArtwork(url: url, placeholderURL: placeholderURL)
                    .scaleEffect(1.14)
                    .blur(radius: 52)
                    .overlay(Color.zelefinPage.opacity(Self.dimming))
            }
        }
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    #if os(tvOS)
    private static let dimming = 0.62
    #else
    private static let dimming = 0.52
    #endif
}

private struct BackdropInheritedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by a container that draws the backdrop itself (the Apple TV top dock, so the gradient runs behind it).
    /// A page then draws nothing and only reports itself.
    var zelefinBackdropInherited: Bool {
        get { self[BackdropInheritedKey.self] }
        set { self[BackdropInheritedKey.self] = newValue }
    }
}

struct PageBackdropPageKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = nextValue() ?? value }
}

/// The page's backdrop (kept in step with Android's `PageBackdropLayer`): randomly placed pools of the accent color, blurred, frosted and dimmed so text stays readable.
struct PageBackdropBackground: View {
    let page: String
    /// A color being looked at but not picked yet (setup on Apple TV).
    var preview: AccentPreset? = nil
    @AppStorage(PageBackdropPreferences.enabledKey) private var enabled = true
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetId = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var customAccentHex = AccentPreferences.defaultCustomHex
    @AppStorage(AccentPreferences.artworkHexKey) private var artworkHex = ""
    @Environment(\.zelefinBackdropInherited) private var inherited

    var body: some View {
        ZStack {
            Color.zelefinPage
            if enabled, !inherited {
                let preset = preview ?? AccentPreferences.preset(id: accentPresetId, customHex: customAccentHex)
                ZStack {
                    // A new color is a new glow, so the two cross-fade; gradient colors don't interpolate on their own.
                    AccentGlow(color: preset.color)
                        .id(preset.hex)
                        .transition(.opacity)
                }
                .animation(.easeInOut(duration: 0.3), value: preset.hex)
            }
        }
        .opacity(inherited ? 0 : 1)
        .preference(key: PageBackdropPageKey.self, value: inherited ? page : nil)
        .ignoresSafeArea()
        .transaction { $0.animation = nil }
    }
}

private struct AccentGlow: View {
    let color: Color

    private struct Pool {
        let center: UnitPoint
        let radius: CGFloat
        let strength: Double
    }

    /// A TV fills a whole wall with this, so the pools are softer and the page dimmer there.
    #if os(tvOS)
    private static let strengthScale = 0.5
    private static let pageDimming = 0.5
    #else
    private static let strengthScale = 1.0
    private static let pageDimming = 0.3
    #endif

    /// Rolled once per launch, so the background is different each time but holds still between pages. One pool per
    /// quadrant keeps them from all landing in the same place.
    private static let pools: [Pool] = {
        let strengths = [0.6, 0.48, 0.36, 0.26].shuffled()
        return (0..<4).map { index in
            Pool(
                center: UnitPoint(
                    x: Double(index % 2) * 0.5 + .random(in: 0...0.5),
                    y: Double(index / 2) * 0.5 + .random(in: 0...0.5)
                ),
                radius: .random(in: 0.4...0.65),
                strength: strengths[index]
            )
        }
    }()

    var body: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height)
            if side > 1 {
                ZStack {
                    ZStack {
                        ForEach(Array(Self.pools.enumerated()), id: \.offset) { _, pool in
                            RadialGradient(
                                colors: [color.opacity(pool.strength * Self.strengthScale), color.opacity(0)],
                                center: pool.center,
                                startRadius: 0,
                                endRadius: side * pool.radius
                            )
                        }
                    }
                    .blur(radius: 46)
                    // The same dark gray veil Android draws (`PageBackdropLayer`), instead of the system material, so the
                    // two apps frost the glow identically.
                    Color(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3C / 255).opacity(0.18)
                    Color.zelefinPage.opacity(Self.pageDimming)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// Replaces the flat page colour with the accent gradient. The key only names the page, so the Apple TV dock can
    /// tell which page is showing; every page gets the same gradient.
    func zelefinPageBackground(_ key: String? = nil, file: String = #fileID, line: Int = #line) -> some View {
        background(PageBackdropBackground(page: key ?? "\(file):\(line)"))
    }
}
