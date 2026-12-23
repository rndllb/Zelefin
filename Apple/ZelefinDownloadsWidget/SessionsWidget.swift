import AppIntents
import SwiftUI
import WidgetKit

/// The refresh button. WidgetKit reloads the widget once an intent from it has run.
struct RefreshSessionsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Sessions"

    func perform() async throws -> some IntentResult { .result() }
}

struct SessionsEntry: TimelineEntry {
    let date: Date
    let snapshot: SessionsSnapshot
}

struct SessionsProvider: TimelineProvider {
    func placeholder(in context: Context) -> SessionsEntry { SessionsEntry(date: .now, snapshot: SessionsSnapshot()) }

    func getSnapshot(in context: Context, completion: @escaping (SessionsEntry) -> Void) {
        completion(SessionsEntry(date: .now, snapshot: SessionsSnapshot.load() ?? SessionsSnapshot()))
    }

    /// iOS decides how often this really runs; a quarter of an hour is about what it allows.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SessionsEntry>) -> Void) {
        let finish = SendableCompletion(completion)
        Task {
            let entry = SessionsEntry(date: .now, snapshot: await SessionsSnapshot.refresh())
            finish.call(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(900))))
        }
    }

    private struct SendableCompletion: @unchecked Sendable {
        let call: (Timeline<SessionsEntry>) -> Void
        init(_ call: @escaping (Timeline<SessionsEntry>) -> Void) { self.call = call }
    }
}

struct SessionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.zelefin.client.sessions", provider: SessionsProvider()) { entry in
            SessionsContainer(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Now Watching")
        .description("Who is playing what on your server.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct SessionsContainer: View {
    let snapshot: SessionsSnapshot
    @Environment(\.widgetFamily) private var family

    var body: some View {
        SessionsWidgetView(snapshot: snapshot, family: family)
            .containerBackground(WidgetChrome.background, for: .widget)
    }
}

struct SessionsWidgetView: View {
    let snapshot: SessionsSnapshot
    let family: WidgetFamily

    private var limit: Int { family == .systemLarge ? 5 : family == .systemMedium ? 2 : 1 }

    var body: some View {
        content
            .padding(EdgeInsets(top: WidgetChrome.headerHeight, leading: 16, bottom: 12, trailing: 16))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { WidgetChrome.brand.padding(EdgeInsets(top: 13, leading: 0, bottom: 0, trailing: 16)) }
            .overlay(alignment: .topLeading) { refresh.padding(EdgeInsets(top: 12, leading: 16, bottom: 0, trailing: 0)) }
    }

    /// When the list was read, which doubles as the button to read it again.
    private var refresh: some View {
        Button(intent: RefreshSessionsIntent()) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.clockwise")
                // The small size has no room for the time beside the name.
                if family != .systemSmall, let updated = snapshot.updated {
                    Text(updated, style: .time)
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if snapshot.entries.isEmpty {
            WidgetChrome.note(snapshot.problem ?? (snapshot.updated == nil ? "Open Zelefin to fill this in." : "Nothing is playing."))
        } else {
            VStack(alignment: .leading, spacing: family == .systemLarge ? 12 : 8) {
                if family == .systemSmall { Spacer(minLength: 0) }
                ForEach(snapshot.entries.prefix(limit)) { row($0) }
                if family != .systemSmall { Spacer(minLength: 0) }
                if let footer {
                    Text(footer)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footer: String? {
        let more = snapshot.entries.count - limit
        return snapshot.problem ?? (more > 0 ? "+\(more) more playing" : nil)
    }

    private func row(_ entry: SessionsSnapshot.Entry) -> some View {
        let small = family == .systemSmall
        return VStack(alignment: .leading, spacing: small ? 3 : 2) {
            HStack(spacing: 5) {
                Image(systemName: entry.isPaused ? "pause.fill" : "play.fill").font(.system(size: 8))
                Text(small || entry.device.isEmpty ? entry.user : "\(entry.user) · \(entry.device)")
                if entry.isTranscoding, !small { Text("· Transcoding") }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
            Text([entry.title, small ? nil : entry.episode].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            if small, let episode = entry.episode {
                Text(episode).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
            }
            Capsule()
                .fill(.white.opacity(0.16))
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { space in
                        Capsule().fill(.white.opacity(0.9)).frame(width: space.size.width * entry.progress)
                    }
                }
                .padding(.top, 2)
        }
        .lineLimit(1)
    }
}
