import SwiftUI
import WidgetKit

struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct ContinueWatchingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ContinueWatchingEntry {
        ContinueWatchingEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueWatchingEntry) -> Void) {
        completion(ContinueWatchingEntry(date: .now, snapshot: WidgetSnapshot.load()))
    }

    /// The app asks for a new timeline whenever Home changes, so there is nothing to schedule.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueWatchingEntry>) -> Void) {
        completion(Timeline(entries: [ContinueWatchingEntry(date: .now, snapshot: WidgetSnapshot.load())], policy: .never))
    }
}

struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: ContinueWatchingProvider()) { entry in
            ContinueWatchingContainer(entries: entry.snapshot?.entries ?? [])
        }
        .configurationDisplayName("Continue Watching")
        .description("Pick up where you left off.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct ContinueWatchingContainer: View {
    let entries: [WidgetSnapshot.Entry]
    @Environment(\.widgetFamily) private var family

    var body: some View {
        ContinueWatchingView(entries: entries, family: family)
            .containerBackground(WidgetChrome.background, for: .widget)
    }
}

struct ContinueWatchingView: View {
    let entries: [WidgetSnapshot.Entry]
    let family: WidgetFamily
    var folder: URL? = WidgetSnapshot.folder

    var body: some View {
        if let first = entries.first {
            switch family {
            case .systemSmall:
                small(first).widgetURL(first.link)
            case .systemMedium:
                medium
            default:
                large(first)
            }
        } else {
            VStack(spacing: 8) {
                WidgetChrome.brand
                Text("Nothing to continue yet. Open Zelefin to fill this in.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding()
        }
    }

    private func small(_ entry: WidgetSnapshot.Entry) -> some View {
        column(entry)
            .padding(EdgeInsets(top: WidgetChrome.headerHeight, leading: 16, bottom: 12, trailing: 16))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { WidgetChrome.brand.padding(EdgeInsets(top: 13, leading: 0, bottom: 0, trailing: 16)) }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            ForEach(entries.prefix(2)) { entry in
                Link(destination: entry.link) { column(entry) }
            }
            // One title keeps the same size as two would.
            if entries.count == 1 { Color.clear }
        }
        .padding(EdgeInsets(top: WidgetChrome.headerHeight, leading: 18, bottom: 12, trailing: 18))
        .overlay(alignment: .topTrailing) { WidgetChrome.brand.padding(EdgeInsets(top: 13, leading: 0, bottom: 0, trailing: 18)) }
    }

    /// The picture takes all the width of its column, cropping a little if it must, so the margins stay even.
    private func column(_ entry: WidgetSnapshot.Entry) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            thumbnail(entry)
            titles(entry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func large(_ first: WidgetSnapshot.Entry) -> some View {
        GeometryReader { space in
            VStack(spacing: 0) {
                Link(destination: first.link) { hero(first) }
                    .frame(height: space.size.height * 0.57)
                VStack(spacing: 0) {
                    ForEach(Array(entries.dropFirst().prefix(2).enumerated()), id: \.element.id) { index, entry in
                        if index > 0 {
                            Color.white.opacity(0.14).frame(height: 0.5).padding(.leading, 116)
                        }
                        Link(destination: entry.link) { row(entry) }
                            .frame(maxHeight: .infinity)
                    }
                    if entries.count < 3 { Spacer(minLength: 0) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
    }

    private func hero(_ entry: WidgetSnapshot.Entry) -> some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { space in
                picture(entry.image)
                    .frame(width: space.size.width, height: space.size.height)
                    .clipped()
            }
            WidgetChrome.fullColor(Image(uiImage: Self.shade))
            titles(entry, size: 18).padding(16)
        }
        // A light shade keeps the white name readable over bright artwork.
        .overlay(alignment: .top) {
            WidgetChrome.fullColor(Image(uiImage: Self.shade)).rotationEffect(.degrees(180)).frame(height: 76).opacity(0.55)
        }
        .overlay(alignment: .topTrailing) { WidgetChrome.brand.padding(16) }
    }

    private func row(_ entry: WidgetSnapshot.Entry) -> some View {
        HStack(spacing: 16) {
            thumbnail(entry).frame(width: 100, height: 56)
            titles(entry, size: 15)
            Spacer(minLength: 0)
        }
    }

    private func thumbnail(_ entry: WidgetSnapshot.Entry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Color.white.opacity(0.08)
            .overlay { picture(entry.thumbnail) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
    }

    private func titles(_ entry: WidgetSnapshot.Entry, size: CGFloat = 13) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
            Text(entry.caption.uppercased())
                .font(.system(size: size * 0.72, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private func picture(_ name: String?) -> some View {
        if let name, let url = folder?.appendingPathComponent(name), let image = UIImage(contentsOfFile: url.path) {
            WidgetChrome.fullColor(Image(uiImage: image)).scaledToFill()
        } else {
            Color.white.opacity(0.08)
        }
    }

    /// The darkening behind the titles. An image rather than a `LinearGradient`, for the reason above.
    private static let shade: UIImage = {
        let size = CGSize(width: 1, height: 100)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.85).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1]) else { return }
            context.cgContext.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: 45), end: CGPoint(x: 0, y: 100), options: []
            )
        }
    }()
}
