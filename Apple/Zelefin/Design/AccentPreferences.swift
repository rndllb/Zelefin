import SwiftUI
import UIKit

/// Named accent swatches plus an optional custom hex, stored in UserDefaults.
struct AccentPreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let hex: String

    var color: Color {
        AccentPreferences.color(fromHex: hex) ?? Color(red: 153 / 255, green: 150 / 255, blue: 209 / 255)
    }
}

enum AccentPreferences {
    static let presetIdKey = "zelefin.accent-preset-id"
    static let customHexKey = "zelefin.custom-accent-hex"
    static let customId = "custom"
    /// Apple TV: the accent follows the featured title, and a focused poster is ringed in its own color.
    static let artworkId = "artwork"
    /// The color last read from the featured title.
    static let artworkHexKey = "zelefin.artwork-accent-hex"
    static let defaultId = midnight.id
    static let defaultCustomHex = midnight.hex

    /// The new icon's navy ground, lifted to a tone that reads on dark pages. This is the default interface accent.
    static let midnight = AccentPreset(id: "midnight", name: "Midnight", hex: "#4C7DD9")
    /// The sign-in screen's periwinkle, the previous default. Kept so a saved choice still resolves.
    static let periwinkle = AccentPreset(id: "periwinkle", name: "Periwinkle", hex: "#9996D1")
    static let cyan = AccentPreset(id: "cyan", name: "Cyan", hex: "#2AD4FC")

    static let presets: [AccentPreset] = [
        midnight,
        periwinkle,
        cyan,
        AccentPreset(id: "red", name: "Red", hex: "#FA2D48"),
        AccentPreset(id: "pink", name: "Pink", hex: "#FF3778"),
        AccentPreset(id: "orange", name: "Orange", hex: "#FF9500"),
        AccentPreset(id: "yellow", name: "Yellow", hex: "#FFD60A"),
        AccentPreset(id: "green", name: "Green", hex: "#34C759"),
        AccentPreset(id: "teal", name: "Teal", hex: "#30B0C7"),
        AccentPreset(id: "blue", name: "Blue", hex: "#0A84FF"),
        AccentPreset(id: "indigo", name: "Indigo", hex: "#5E5CE6"),
        AccentPreset(id: "purple", name: "Purple", hex: "#BF5AF2"),
        AccentPreset(id: "lightgray", name: "Light Gray", hex: "#ACACB0")
    ]

    static var current: Color {
        color(id: storedPresetId, customHex: storedCustomHex)
    }

    /// `#RRGGBB` for the active accent — used when shipping color into Live Activities.
    static var currentHex: String {
        preset(id: storedPresetId, customHex: storedCustomHex).hex
    }

    /// With Match Artwork, makes this the interface accent.
    static func follow(_ hex: String?) {
        guard storedPresetId == artworkId, let hex,
              UserDefaults.standard.string(forKey: artworkHexKey) != hex else { return }
        UserDefaults.standard.set(hex, forKey: artworkHexKey)
    }

    static func color(id: String, customHex: String) -> Color {
        preset(id: id, customHex: customHex).color
    }

    static func preset(id: String, customHex: String = defaultCustomHex) -> AccentPreset {
        if id == customId {
            let hex = normalizedHex(customHex) ?? defaultCustomHex
            return AccentPreset(id: customId, name: "Custom", hex: hex)
        }
        if id == artworkId {
            let stored = UserDefaults.standard.string(forKey: artworkHexKey)
            return AccentPreset(id: artworkId, name: "Match Artwork", hex: stored.flatMap(normalizedHex) ?? midnight.hex)
        }
        return presets.first { $0.id == id } ?? midnight
    }

    static func color(fromHex hex: String) -> Color? {
        guard let rgb = rgbComponents(fromHex: hex) else { return nil }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    static func hex(from color: Color) -> String {
        let ui = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return defaultCustomHex }
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    static func normalizedHex(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, value.allSatisfy(\.isHexDigit) else { return nil }
        return "#\(value)"
    }

    private static let perUserKey = "zelefin.accent.per-user"
    private static let activeUserKey = "zelefin.accent.active-user"

    private static let movedToMidnightKey = "zelefin.accent.moved-to-midnight"

    /// Periwinkle was the default until Midnight replaced it, and it could be saved as if it had been picked.
    /// Moves a saved Periwinkle to Midnight once, for every user. Picking Periwinkle afterwards sticks.
    static func moveOldDefaultToMidnight(in defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: movedToMidnightKey) else { return }
        defaults.set(true, forKey: movedToMidnightKey)
        if defaults.string(forKey: presetIdKey) == periwinkle.id {
            defaults.set(midnight.id, forKey: presetIdKey)
        }
        guard var saved = defaults.dictionary(forKey: perUserKey) as? [String: [String: String]] else { return }
        for (user, accent) in saved where accent["preset"] == periwinkle.id {
            saved[user]?["preset"] = midnight.id
        }
        defaults.set(saved, forKey: perUserKey)
    }

    /// Gives each signed-in user their own accent. The live accent stays in the two keys the views read;
    /// this saves the leaving user's choice and loads the arriving user's. A user seen for the first time
    /// gets the default, unless nobody had been active yet, in which case they keep the accent already chosen.
    static func activate(userID: String?) {
        guard let userID, !userID.isEmpty else { return }
        let defaults = UserDefaults.standard
        let active = defaults.string(forKey: activeUserKey)
        guard active != userID else { return }
        var saved = defaults.dictionary(forKey: perUserKey) as? [String: [String: String]] ?? [:]
        if let active {
            saved[active] = ["preset": storedPresetId, "hex": storedCustomHex]
        }
        if let mine = saved[userID], let preset = mine["preset"], let hex = mine["hex"] {
            defaults.set(preset, forKey: presetIdKey)
            defaults.set(hex, forKey: customHexKey)
        } else if active != nil {
            defaults.set(defaultId, forKey: presetIdKey)
            defaults.set(defaultCustomHex, forKey: customHexKey)
        }
        saved[userID] = ["preset": storedPresetId, "hex": storedCustomHex]
        defaults.set(saved, forKey: perUserKey)
        defaults.set(userID, forKey: activeUserKey)
    }

    private static var storedPresetId: String {
        UserDefaults.standard.string(forKey: presetIdKey) ?? defaultId
    }

    private static var storedCustomHex: String {
        UserDefaults.standard.string(forKey: customHexKey) ?? defaultCustomHex
    }

    static func rgbComponents(fromHex hex: String) -> (r: Double, g: Double, b: Double)? {
        guard let normalized = normalizedHex(hex) else { return nil }
        let digits = String(normalized.dropFirst())
        let scanner = Scanner(string: digits)
        var value: UInt64 = 0
        guard scanner.scanHexInt64(&value) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        return (r, g, b)
    }
}

/// One genre's three colours and gradient style. See `ZelefinSurfaces.genrePalette(for:)`.
struct GenrePalette: Equatable {
    let base: Color
    let mid: Color
    let glow: Color
    let isLinear: Bool
    let linearAngle: Double
    let radialCenter: UnitPoint
}

/// Dark surfaces carrying a vivid wash of the accent hue.
/// Same CIELAB tone scale as Android's `accentColorScheme` neutrals, so both apps shift alike.
struct ZelefinSurfaces: Equatable, Sendable {
    /// Page background behind settings lists (Material `surface`, tone 6).
    let canvas: Color
    /// Grouped rows, library cards, and artwork placeholders (Material `surfaceContainerHigh`, tone 17).
    let raised: Color
    /// Text and marks on [raised] surfaces, like genre cards (Material `onSurface`, tone 90).
    let content: Color
    /// Genre card ground: a deep slate in the accent hue.
    let genreBase: Color
    /// Genre card glow, drawn at high opacity so the accent reads clearly.
    let genreGlow: Color
    /// Accent hue (radians in CIELAB a/b) and chroma, kept so each genre can shift its own variant.
    private let accentAngle: Double
    private let accentChroma: Double

    init(accentHex: String) {
        let lab = ZelefinSurfaces.lab(hex: accentHex)
        let angle = atan2(lab.b, lab.a)
        let accentChroma = hypot(lab.a, lab.b)
        func tone(_ l: Double, chroma: Double) -> Color {
            ZelefinSurfaces.color(l: l, a: chroma * cos(angle), b: chroma * sin(angle))
        }
        // Keep greys grey; otherwise push chroma so accent-tinted cards aren't washed out.
        let surfaceChroma = accentChroma < 8 ? accentChroma : 16.0
        let cardChroma = accentChroma < 8 ? accentChroma : min(32.0, max(24.0, accentChroma * 0.45))
        canvas = tone(6, chroma: surfaceChroma)
        raised = tone(17, chroma: cardChroma)
        content = tone(90, chroma: min(12.0, max(surfaceChroma, accentChroma * 0.15)))
        genreBase = tone(8, chroma: min(42.0, max(accentChroma * 0.55, accentChroma < 8 ? accentChroma : 28.0)))
        genreGlow = tone(59, chroma: min(92.0, max(accentChroma, 72.0)))
        self.accentAngle = angle
        self.accentChroma = accentChroma
    }

    /// A stable per-genre variant of the accent: a few degrees of hue shift, three close colours and a gradient style. Always recognisably the user's accent.
    /// Seeded from the name (FNV-1a), so a genre looks the same every launch and on Android.
    func genrePalette(for name: String) -> GenrePalette {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in name.lowercased().utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let offsets: [Double] = [-5, -4, -3, -1, 1, 3, 4, 5]
        let shift = offsets[Int(hash & 7)] * .pi / 180
        let spread = (3 + Double((hash >> 3) & 3)) * .pi / 180
        // Greys stay grey: hue shifts mean nothing without chroma.
        let grey = accentChroma < 8
        func tone(_ l: Double, chroma: Double, hue: Double) -> Color {
            let angle = accentAngle + hue
            return ZelefinSurfaces.color(l: l, a: chroma * cos(angle), b: chroma * sin(angle))
        }
        let baseChroma = grey ? accentChroma : min(42.0, max(accentChroma * 0.55, 28.0))
        let glowChroma = grey ? accentChroma : min(92.0, max(accentChroma, 72.0))
        let midChroma = (baseChroma + glowChroma) / 2
        let kindBits = (hash >> 5) & 3
        let centers: [UnitPoint] = [
            UnitPoint(x: 0.25, y: 0.75), UnitPoint(x: 0.75, y: 0.25),
            UnitPoint(x: 0.2, y: 0.2), UnitPoint(x: 0.8, y: 0.8)
        ]
        return GenrePalette(
            base: tone(8, chroma: baseChroma, hue: shift),
            mid: tone(30 + Double((hash >> 12) & 3) * 2, chroma: midChroma, hue: shift + spread),
            glow: tone(59, chroma: glowChroma, hue: shift - spread),
            isLinear: kindBits == 1 || kindBits == 3,
            // Eight directions for linear gradients, in degrees clockwise from "to the right".
            linearAngle: Double((hash >> 7) & 7) * 45,
            radialCenter: centers[Int((hash >> 10) & 3)]
        )
    }

    static let `default` = ZelefinSurfaces(accentHex: AccentPreferences.midnight.hex)

    private static let white = (x: 95.047, y: 100.0, z: 108.883)

    private static func lab(hex: String) -> (l: Double, a: Double, b: Double) {
        let rgb = AccentPreferences.rgbComponents(fromHex: hex) ?? (0.6, 0.588, 0.82)
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = linear(rgb.r), g = linear(rgb.g), bl = linear(rgb.b)
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * bl) * 100
        let y = (0.2126 * r + 0.7152 * g + 0.0722 * bl) * 100
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * bl) * 100
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }
        let fx = f(x / white.x), fy = f(y / white.y), fz = f(z / white.z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    private static func color(l: Double, a: Double, b: Double) -> Color {
        let fy = (l + 16) / 116
        let fx = a / 500 + fy
        let fz = fy - b / 200
        func inverse(_ f: Double) -> Double { f * f * f > 0.008856 ? f * f * f : (f - 16 / 116) / 7.787 }
        let x = white.x * inverse(fx) / 100
        let y = white.y * inverse(fy) / 100
        let z = white.z * inverse(fz) / 100
        func gamma(_ c: Double) -> Double {
            let v = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
            return min(max(v, 0), 1)
        }
        return Color(
            red: gamma(3.2406 * x - 1.5372 * y - 0.4986 * z),
            green: gamma(-0.9689 * x + 1.8758 * y + 0.0415 * z),
            blue: gamma(0.0557 * x - 0.2040 * y + 1.0570 * z)
        )
    }
}

extension EnvironmentValues {
    @Entry var zelefinSurfaces = ZelefinSurfaces.default
}

extension LinearGradient {
    /// Focus highlight on Apple TV: the accent as a gradient rather than a flat fill,
    /// full strength at the top leading corner and deepening toward the bottom trailing.
    static var zelefinAccentFocus: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .accentColor, location: 0),
                .init(color: Color.accentColor.opacity(0.82), location: 0.55),
                .init(color: Color.accentColor.opacity(0.64), location: 1),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// The primary color of a piece of artwork, adjusted to read as an accent on the dark interface.
enum ArtworkColor {
    // NSCache does its own locking.
    nonisolated(unsafe) private static let cache = NSCache<NSURL, NSString>()
    private static let side = 32

    static func hex(of image: UIImage, url: URL) -> String {
        if let cached = cache.object(forKey: url as NSURL) { return cached as String }
        let result = extract(from: image)
        cache.setObject(result as NSString, forKey: url as NSURL)
        return result
    }

    /// The most colorful common hue. Near-black and grey pixels don't count, so a poster's
    /// shadows can't outvote its color; artwork with no color at all gives a light grey.
    private static func extract(from image: UIImage) -> String {
        let grey = "#ACACB0"
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let source = image.cgImage else { return grey }
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return grey }

        var buckets = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 24)
        for start in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[start]) / 255, g = Double(pixels[start + 1]) / 255, b = Double(pixels[start + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b), delta = high - low
            guard high > 0.2, delta / high > 0.25 else { continue }
            var hue = high == r ? (g - b) / delta : high == g ? (b - r) / delta + 2 : (r - g) / delta + 4
            if hue < 0 { hue += 6 }
            let index = min(23, Int(hue * 4))
            let weight = delta / high * high
            buckets[index].weight += weight
            buckets[index].r += r * weight
            buckets[index].g += g * weight
            buckets[index].b += b * weight
        }
        guard let best = buckets.max(by: { $0.weight < $1.weight }), best.weight > 4 else { return grey }

        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let adjusted = UIColor(
            hue: hue,
            saturation: min(0.85, max(0.45, saturation)),
            brightness: max(0.8, brightness),
            alpha: 1
        )
        return AccentPreferences.hex(from: Color(uiColor: adjusted))
    }
}

/// A poster hands its color up to the button around it, for the focus ring.
struct ArtworkColorKey: PreferenceKey {
    static let defaultValue: String? = nil

    static func reduce(value: inout String?, nextValue: () -> String?) {
        value = value ?? nextValue()
    }
}

#if os(tvOS)
extension EnvironmentValues {
    /// The color of the artwork this part of the screen is about; its focused buttons take it up.
    @Entry var zelefinArtworkHex: String?
    /// Set where focusing other artwork must not recolor the interface.
    @Entry var zelefinArtworkLocked = false
}

/// Makes `hex` the accent once focus has rested here, so moving quickly along a row doesn't flicker.
struct TVFollowArtwork: ViewModifier {
    let hex: String?
    let focused: Bool

    func body(content: Content) -> some View {
        content.task(id: focused ? hex : nil) {
            guard focused, let hex else { return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            AccentPreferences.follow(hex)
        }
    }
}

/// Reads the color of one image and offers it to the buttons inside.
struct TVArtworkSource: ViewModifier {
    let url: URL?
    @State private var hex: String?
    @AppStorage(AccentPreferences.presetIdKey) private var presetId = AccentPreferences.defaultId

    func body(content: Content) -> some View {
        content
            .environment(\.zelefinArtworkHex, hex)
            .task(id: "\(url?.absoluteString ?? "")-\(presetId)") {
                guard presetId == AccentPreferences.artworkId else {
                    hex = nil
                    return
                }
                guard let url,
                      let image = await ArtworkCache.shared.load(from: url), !Task.isCancelled else { return }
                hex = ArtworkColor.hex(of: image, url: url)
            }
    }
}
#endif

#if os(tvOS)
/// Colors one part of the screen on its own, or with the interface accent when `hex` is nil.
struct TVLocalAccent: ViewModifier {
    let hex: String?
    @AppStorage(AccentPreferences.presetIdKey) private var presetId = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var customHex = AccentPreferences.defaultCustomHex
    @AppStorage(AccentPreferences.artworkHexKey) private var artworkHex = ""

    func body(content: Content) -> some View {
        _ = artworkHex
        let shown = hex ?? AccentPreferences.preset(id: presetId, customHex: customHex).hex
        return content
            // `Color.accentColor` ignores `tint` here and reads the window's; only this overrides it.
            .accentColor(AccentPreferences.color(fromHex: shown))
            .tint(AccentPreferences.color(fromHex: shown))
            .environment(\.zelefinSurfaces, ZelefinSurfaces(accentHex: shown))
            .animation(.easeInOut(duration: 0.3), value: shown)
    }
}

/// The featured banner's color while the banner's page is on screen, for the dock.
struct TVFeaturedColorKey: PreferenceKey {
    static let defaultValue: String? = nil

    static func reduce(value: inout String?, nextValue: () -> String?) {
        value = value ?? nextValue()
    }
}

/// The Home banner wears its own artwork's color, and lends it to the dock.
struct TVFeaturedColor: ViewModifier {
    let url: URL?
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .modifier(TVFeaturedColorApplied(shown: shown))
            .modifier(TVArtworkSource(url: url))
            .onAppear { shown = true }
            .onDisappear { shown = false }
    }
}

private struct TVFeaturedColorApplied: ViewModifier {
    let shown: Bool
    @Environment(\.zelefinArtworkHex) private var hex

    func body(content: Content) -> some View {
        content
            .modifier(TVLocalAccent(hex: hex))
            .preference(key: TVFeaturedColorKey.self, value: shown ? hex : nil)
    }
}
#endif

struct ZelefinAccentTint: ViewModifier {
    @AppStorage(AccentPreferences.presetIdKey) private var presetId = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var customHex = AccentPreferences.defaultCustomHex
    /// Watched so the interface recolors when the featured title changes.
    @AppStorage(AccentPreferences.artworkHexKey) private var artworkHex = ""

    func body(content: Content) -> some View {
        _ = artworkHex
        let preset = AccentPreferences.preset(id: presetId, customHex: customHex)
        return content
            .tint(preset.color)
            .environment(\.zelefinSurfaces, ZelefinSurfaces(accentHex: preset.hex))
            .task(id: preset.hex) {
                Self.tintWindows(UIColor(preset.color))
            }
    }

    /// UIKit controls (switches, menus, back buttons) take the window's tint, which on the Mac is the
    /// system accent unless it is set.
    @MainActor
    private static func tintWindows(_ color: UIColor) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.tintColor = color
            }
        }
    }
}

/// Accent-tinted fill for grouped list rows; apply to each `Section` (or row).
struct ZelefinRowBackground: ViewModifier {
    @Environment(\.zelefinSurfaces) private var surfaces

    func body(content: Content) -> some View {
        #if os(tvOS)
        content
            .listRowBackground(rowShape)
            .listRowInsets(EdgeInsets(top: 8, leading: 28, bottom: 8, trailing: 28))
        #else
        content
            .listRowBackground(rowShape)
        #endif
    }

    /// Phone and iPad rows run edge to edge; Apple TV rows are rounded cards.
    @ViewBuilder
    private var rowShape: some View {
        #if os(tvOS)
        TVRowCard(fill: surfaces.raised)
        #else
        Rectangle()
            .fill(surfaces.raised)
            .ignoresSafeArea()
        #endif
    }
}

extension View {
    func zelefinAccentTint() -> some View {
        modifier(ZelefinAccentTint())
    }

    func zelefinRowBackground() -> some View {
        modifier(ZelefinRowBackground())
    }
}

#if os(tvOS)
/// Row card on Apple TV. The system draws its white focus platter beneath the row background, so an
/// opaque card hides it and leaves only a sliver of white at the edges. Clear the card when focused.
private struct TVRowCard: View {
    let fill: Color
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        PosterMetrics.shape
            .fill(isFocused ? Color.clear : fill)
    }
}
#endif
