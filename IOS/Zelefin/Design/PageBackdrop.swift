import SwiftUI
import UIKit

/// Optional setting: pages sit on a soft, frosted picture from the user's own library instead of flat black.
enum PageBackdropPreferences {
    static let enabledKey = "zelefin.page-backdrops"
}

/// Finds one library picture whose colour really is the accent's, for every page to share.
///
/// Candidates are the backdrops of titles on Home and in the catalogs already in memory. Each is reduced once to a
/// hue histogram. A picture only qualifies when a good share of its colour sits within a band around the accent's
/// hue; if none do, pages stay plain. The winner is remembered per accent, so it never changes between launches.
@MainActor
@Observable
final class PageBackdropStore {
    static let shared = PageBackdropStore()

    struct Candidate: Identifiable {
        let id: String
        let url: URL
        /// Saturation- and brightness-weighted share of each of 24 hue slices, plus the total weight.
        let histogram: [Double]
        let weight: Double
    }

    private(set) var revision = 0
    @ObservationIgnored private var candidates: [Candidate] = []
    @ObservationIgnored private var resolvedAccentHex = ""
    @ObservationIgnored private var resolved: Candidate?
    @ObservationIgnored private var sessionKey: String?
    @ObservationIgnored private var isPreparing = false
    @ObservationIgnored private var analysedEverything = false
    @ObservationIgnored private var latestAccentHex = ""

    private static let maxCandidates = 400
    nonisolated private static let bins = 24
    /// How much of a picture's colour must sit near the accent's hue, and how close "near" is (share of the hue wheel).
    private static let requiredDominance = 0.40
    private static let hueWindow = 0.10
    /// No more than this share of a picture's colour may sit far from the accent's hue, so a picture with a clashing
    /// second colour (a red sky over a blue accent) never qualifies however much blue it has.
    private static let clashDistance = 0.22
    private static let maxClash = 0.3
    /// A picture this good ends the search early.
    private static let excellentDominance = 0.6
    private static let savedKeyPrefix = "zelefin.page-backdrop.pick.v2."

    /// Gathers and analyses pictures for the signed-in library until one qualifies. Cheap to call repeatedly.
    func prepare(session: SessionStore) async {
        guard let saved = session.session, let library = session.library else { return }
        let key = "\(saved.serverURL.absoluteString)|\(saved.userID)"
        if key != sessionKey {
            sessionKey = key
            candidates = []
            resolved = nil
            resolvedAccentHex = ""
            analysedEverything = false
        }
        guard !isPreparing, !analysedEverything else { return }
        if resolved != nil, resolvedAccentHex == latestAccentHex { return }
        // A remembered pick for this accent needs no searching.
        if savedPick(accentHex: latestAccentHex) != nil {
            resolvedAccentHex = ""
            revision += 1
            return
        }
        isPreparing = true
        defer { isPreparing = false }
        // Let the page that is opening load its own artwork first.
        try? await Task.sleep(for: .seconds(4))
        if Task.isCancelled { return }

        var seen = Set(candidates.map(\.id))
        var pool: [(String, URL)] = []
        let homeItems = session.homeLayout.featured + session.homeLayout.sections.flatMap(\.items)
        // Memory only: decoding a big catalog from disk here would stall the page that is opening.
        let catalog = session.warmCatalog(kind: .movies) + session.warmCatalog(kind: .shows)
        for item in homeItems + catalog {
            guard !seen.contains(item.id), pool.count < Self.maxCandidates,
                  let url = library.backdropURL(for: item, maxWidth: 480) else { continue }
            seen.insert(item.id)
            pool.append((item.id, url))
        }

        for chunk in stride(from: 0, to: pool.count, by: 6).map({ Array(pool[$0..<min($0 + 6, pool.count)]) }) {
            let batch = await withTaskGroup(of: Candidate?.self) { group in
                for (id, url) in chunk {
                    group.addTask(priority: .background) { await Self.analyse(id: id, url: url) }
                }
                var out: [Candidate] = []
                for await candidate in group { if let candidate { out.append(candidate) } }
                return out
            }
            // A breather between batches keeps the artwork on screen loading first.
            try? await Task.sleep(for: .milliseconds(400))
            candidates += batch
            if Task.isCancelled { return }
            resolvedAccentHex = ""
            revision += 1
            if let best = Self.best(candidates, accentHex: latestAccentHex), best.score >= Self.excellentDominance {
                return
            }
        }
        analysedEverything = true
        resolvedAccentHex = ""
        revision += 1
    }

    /// The one picture every page shares, or nil when nothing is close enough to the accent.
    func candidate(for page: String, accentHex: String) -> Candidate? {
        latestAccentHex = accentHex
        if resolvedAccentHex == accentHex { return resolved }
        resolvedAccentHex = accentHex
        if let saved = savedPick(accentHex: accentHex) {
            resolved = saved
        } else if let best = Self.best(candidates, accentHex: accentHex) {
            resolved = best.candidate
            remember(best.candidate, accentHex: accentHex)
        } else {
            resolved = nil
        }
        return resolved
    }

    // MARK: Remembered pick

    private func savedPick(accentHex: String) -> Candidate? {
        guard let userKey = sessionKey,
              let raw = UserDefaults.standard.string(forKey: Self.savedKeyPrefix + userKey + "." + accentHex) else { return nil }
        let parts = raw.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, let url = URL(string: parts[1]) else { return nil }
        return Candidate(id: parts[0], url: url, histogram: [], weight: 0)
    }

    private func remember(_ candidate: Candidate, accentHex: String) {
        guard let userKey = sessionKey else { return }
        UserDefaults.standard.set("\(candidate.id)|\(candidate.url.absoluteString)", forKey: Self.savedKeyPrefix + userKey + "." + accentHex)
    }

    // MARK: Colour

    private static func best(_ items: [Candidate], accentHex: String) -> (candidate: Candidate, score: Double)? {
        let (hue, saturation) = hueAndSaturation(hex: accentHex)
        var winner: (Candidate, Double)?
        for item in items {
            let value = score(item, hue: hue, saturation: saturation)
            if value >= requiredDominance, value > (winner?.1 ?? 0) { winner = (item, value) }
        }
        return winner.map { ($0.0, $0.1) }
    }

    /// 0...1: how much of the picture's colour is the accent's hue. A grey accent wants a nearly colourless picture.
    private static func score(_ candidate: Candidate, hue: Double, saturation: Double) -> Double {
        if saturation < 0.15 {
            return candidate.weight < 0.04 ? 1 : 0
        }
        // Too little colour to call it any hue.
        guard candidate.weight >= 0.04 else { return 0 }
        var matched = 0.0
        var clashing = 0.0
        for (index, value) in candidate.histogram.enumerated() {
            let centre = (Double(index) + 0.5) / Double(bins)
            let distance = min(abs(centre - hue), 1 - abs(centre - hue))
            matched += value * max(0, 1 - distance / hueWindow)
            if distance > clashDistance { clashing += value }
        }
        guard clashing / candidate.weight <= maxClash else { return 0 }
        return matched / candidate.weight
    }

    private static func hueAndSaturation(hex: String) -> (Double, Double) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(AccentPreferences.preset(id: AccentPreferences.customId, customHex: hex).color)
            .getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s))
    }

    nonisolated private static func analyse(id: String, url: URL) async -> Candidate? {
        // Straight to a tiny thumbnail, bypassing the artwork cache: hundreds of backdrops here would otherwise
        // push the posters the open page needs out of its memory and disk cache.
        guard let (data, response) = try? await JellyfinNetworking.data(from: url, ignoreCache: false, serviceType: .background, timeout: 20),
              (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) == true,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 96,
                  kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary)
        else { return nil }
        let width = 32, height = 18
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }
        var histogram = [Double](repeating: 0, count: bins)
        var total = 0.0
        for index in 0..<(width * height) {
            let r = Double(pixels[index * 4]) / 255, g = Double(pixels[index * 4 + 1]) / 255, b = Double(pixels[index * 4 + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            let delta = high - low
            guard high > 0.12, delta > 0.001 else { continue }
            let saturation = delta / high
            var hue: Double
            if high == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if high == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue = (hue / 6).truncatingRemainder(dividingBy: 1)
            if hue < 0 { hue += 1 }
            let weight = saturation * high
            histogram[min(bins - 1, Int(hue * Double(bins)))] += weight
            total += weight
        }
        let pixelCount = Double(width * height)
        return Candidate(id: id, url: url, histogram: histogram.map { $0 / pixelCount }, weight: total / pixelCount)
    }
}

private struct BackdropInheritedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by a container that draws the backdrop itself (the Apple TV top dock, so the picture runs behind it).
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

/// The page's backdrop: the shared library picture, heavily frosted and dimmed so text stays readable, over the
/// usual page colour.
struct PageBackdropBackground: View {
    let page: String
    @Environment(SessionStore.self) private var session
    @AppStorage(PageBackdropPreferences.enabledKey) private var enabled = true
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetId = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var customAccentHex = AccentPreferences.defaultCustomHex
    @Environment(\.zelefinBackdropInherited) private var inherited
    @State private var image: UIImage?
    private let store = PageBackdropStore.shared

    var body: some View {
        let accentHex = AccentPreferences.preset(id: accentPresetId, customHex: customAccentHex).hex
        let pick = enabled ? store.candidate(for: page, accentHex: accentHex) : nil
        ZStack {
            Color.zelefinPage
            // Nothing is drawn while the dock's shared picture is the one showing; a zero-sized image would also hand
            // the blur an empty texture (a Metal validation abort in debug builds).
            if enabled, !inherited,
               let shown = image ?? pick.flatMap({ ArtworkCache.shared.image(for: $0.url) }),
               shown.size.width > 1, shown.size.height > 1 {
                Image(uiImage: shown)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .blur(radius: 46)
                    .opacity(0.55)
                // The frosting: a milky glass layer over the blurred picture, then a fade to the page colour.
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(0.7)
                LinearGradient(
                    colors: [Color.zelefinPage.opacity(0.3), Color.zelefinPage.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .opacity(inherited ? 0 : 1)
        .preference(key: PageBackdropPageKey.self, value: inherited ? page : nil)
        .ignoresSafeArea()
        .transaction { $0.animation = nil }
        .task(id: "\(enabled)|\(accentHex)") {
            guard enabled else { return }
            await store.prepare(session: session)
        }
        .task(id: "\(pick?.id ?? "")|\(store.revision)") {
            guard let url = pick?.url else {
                image = nil
                return
            }
            if let cached = ArtworkCache.shared.image(for: url) {
                image = cached
            } else {
                image = await ArtworkCache.shared.load(from: url)
            }
        }
    }
}

extension View {
    /// Replaces the flat page colour with the shared picture. The key only names the page, so the Apple TV dock can
    /// tell which page is showing; every page gets the same picture.
    func zelefinPageBackground(_ key: String? = nil, file: String = #fileID, line: Int = #line) -> some View {
        background(PageBackdropBackground(page: key ?? "\(file):\(line)"))
    }
}
