import SwiftUI
import WidgetKit

struct StatsEntry: TimelineEntry {
    let date: Date
    let snapshot: StatsSnapshot?
}

struct StatsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatsEntry { StatsEntry(date: .now, snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping (StatsEntry) -> Void) {
        completion(StatsEntry(date: .now, snapshot: StatsSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatsEntry>) -> Void) {
        completion(Timeline(entries: [StatsEntry(date: .now, snapshot: StatsSnapshot.load())], policy: .never))
    }
}

struct StatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: StatsSnapshot.kind, provider: StatsProvider()) { entry in
            StatsContainer(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Watch Stats")
        .description("How much you’ve been watching.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct StatsContainer: View {
    let snapshot: StatsSnapshot?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        StatsWidgetView(snapshot: snapshot, family: family)
            .containerBackground(WidgetChrome.background, for: .widget)
    }
}

struct StatsWidgetView: View {
    let snapshot: StatsSnapshot?
    let family: WidgetFamily

    var body: some View {
        content
            .padding(EdgeInsets(top: WidgetChrome.headerHeight, leading: 18, bottom: 14, trailing: 18))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { WidgetChrome.brand.padding(EdgeInsets(top: 13, leading: 0, bottom: 0, trailing: 16)) }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot {
            switch family {
            case .systemSmall:
                VStack(alignment: .leading, spacing: 4) {
                    Spacer(minLength: 0)
                    total(snapshot, size: 28)
                    Spacer(minLength: 0)
                    ForEach(snapshot.figures.prefix(2), id: \.label) { figure in
                        Text("\(figure.value) \(figure.label.lowercased())")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium:
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        total(snapshot, size: 26)
                        Spacer(minLength: 0)
                        figures(Array(snapshot.figures.prefix(2)), size: 17)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    chart(snapshot.bars).frame(maxWidth: .infinity)
                }
            default:
                VStack(alignment: .leading, spacing: 18) {
                    total(snapshot, size: 40)
                    figures(snapshot.figures, size: 22)
                    chart(snapshot.bars)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            WidgetChrome.note("Open Zelefin to fill in your stats.")
        }
    }

    private func total(_ snapshot: StatsSnapshot, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(snapshot.watched)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
            Text(snapshot.period.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1)
    }

    private func figures(_ list: [StatsSnapshot.Figure], size: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(list, id: \.label) { figure in
                VStack(alignment: .leading, spacing: 1) {
                    Text(figure.value)
                        .font(.system(size: size, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.6)
                    Text(figure.label.uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func chart(_ bars: [StatsSnapshot.Bar]) -> some View {
        let top = max(bars.map(\.value).max() ?? 0, 0.001)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                VStack(spacing: 4) {
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(.white.opacity(bar.value > 0 ? 0.85 : 0.14))
                            .frame(height: max(3, space.size.height * bar.value / top))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(bar.label)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }
}
