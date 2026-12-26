import Charts
import SwiftUI

/// Whose figures the Stats page shows.
enum StatsScope: String, CaseIterable, Identifiable {
    case mine, server

    var id: String { rawValue }
    var title: String { self == .mine ? "My Stats" : "Server" }
}

/// The server's figures, as cards inside the Stats page's scroll view.
struct EveyServerStatsView: View {
    @Environment(SessionStore.self) private var session
    @State private var stats: EveyServerStats?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let stats {
                content(stats)
            } else if failed {
                StatsCard(title: "Couldn’t Load Server Stats") {
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                SkeletonList()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let library = session.library as? EveyLibraryClient else { return }
        failed = false
        do {
            stats = try await library.serverStats()
        } catch {
            failed = true
        }
    }

    @ViewBuilder
    private func content(_ stats: EveyServerStats) -> some View {
        StatsCard(title: "All Time") {
            row("Plays", stats.plays.formatted())
            row("Watch time", hours(stats.watchTime))
            row("Users", stats.users.formatted())
            row("Titles", stats.titles.formatted())
            row("Library size", bytes(stats.librarySize))
        }
        if let load = stats.load {
            StatsCard(title: "Right Now") {
                row("Streams", load.transcodes > 0 ? "\(load.streams) (\(load.transcodes) transcoding)" : "\(load.streams)")
                row("CPU", "\(Int(load.cpu.rounded()))%")
                row("Memory", "\(Int(load.memory.rounded()))%")
                row("Network", "↓ \(bytes(load.networkIn))/s  ↑ \(bytes(load.networkOut))/s")
                row("Disk", "Read \(bytes(load.diskRead))/s  Write \(bytes(load.diskWrite))/s")
                if load.storageTotal > 0 {
                    row("Storage", "\(bytes(load.storageUsed)) of \(bytes(load.storageTotal))")
                    ProgressView(value: min(load.storageUsed / load.storageTotal, 1))
                        .tint(AccentPreferences.current)
                }
            }
        }
        if !stats.popular.isEmpty {
            StatsCard(title: "Most Popular") {
                ForEach(stats.popular) { title in
                    row(title.name, "\(plays(title.plays)) · \(title.viewers) \(title.viewers == 1 ? "viewer" : "viewers")")
                }
            }
        }
        if !stats.viewers.isEmpty {
            StatsCard(title: "Active Users") {
                ForEach(stats.viewers) { viewer in
                    row(viewer.name, "\(plays(viewer.plays)) · \(hours(viewer.watchTime))")
                }
            }
        }
        if !stats.recent.isEmpty {
            StatsCard(title: "Recent Activity") {
                ForEach(stats.recent) { play in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(play.title)
                            .foregroundStyle(.white)
                        Text([play.user, play.device, play.started?.formatted(.relative(presentation: .named)) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.trailing)
        }
    }

    private func plays(_ count: Int) -> String { "\(count) \(count == 1 ? "play" : "plays")" }

    private func hours(_ seconds: TimeInterval) -> String {
        seconds < 3600 ? "\(Int(seconds / 60)) min" : "\((seconds / 3600).formatted(.number.precision(.fractionLength(1)))) h"
    }

    private func bytes(_ count: Double) -> String {
        Int64(count).formatted(.byteCount(style: .file))
    }
}

/// My Stats on Evey: the same figures as the web's /profile/stats.
struct EveyMyStatsView: View {
    @Environment(SessionStore.self) private var session
    @State private var stats: EveyMyStats?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let stats, stats.isEmpty {
                ContentUnavailableView(
                    AppLanguage.string("stats.empty_title", default: "No Watch History Yet"),
                    systemImage: "chart.bar.xaxis",
                    description: Text(AppLanguage.string("stats.empty_body", default: "Watch something and your stats will show up here."))
                )
                .padding(.top, 40)
            } else if let stats {
                content(stats)
            } else if failed {
                StatsCard(title: AppLanguage.string("stats.load_failed_title", default: "Couldn’t Load Stats")) {
                    Button(AppLanguage.string("common.retry", default: "Try Again")) { Task { await load() } }
                }
            } else {
                SkeletonList()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let library = session.library as? EveyLibraryClient else { return }
        failed = false
        do {
            stats = try await library.myStats()
        } catch is CancellationError {
            return
        } catch {
            failed = stats == nil
        }
    }

    @ViewBuilder
    private func content(_ stats: EveyMyStats) -> some View {
        StatsCard(title: "All Time") {
            row("Watch time", EveyMyStats.watched(stats.watchTime))
            row("Plays", stats.plays.formatted())
            row("Titles watched", stats.titles.formatted())
            row("Favorite genre", stats.favouriteGenre)
        }
        if !stats.genres.isEmpty {
            StatsCard(title: "Genres") {
                ForEach(stats.genres) { genre in
                    VStack(spacing: 6) {
                        row(genre.id, "\(genre.percent)%")
                        ProgressView(value: min(Double(genre.percent) / 100, 1))
                            .tint(AccentPreferences.current)
                    }
                }
            }
        }
        StatsCard(title: "Monthly Activity", trailing: "Hours") {
            Chart(stats.months) { month in
                BarMark(x: .value("Month", month.id, unit: .month), y: .value("Hours", month.hours))
                    .foregroundStyle(AccentPreferences.current)
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.1))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(height: 180)
        }
        if !stats.mostPlayed.isEmpty {
            StatsCard(title: "Most Played") {
                ForEach(stats.mostPlayed) { title in
                    row(title.name, "\(title.plays) \(title.plays == 1 ? "play" : "plays") · \(EveyMyStats.watched(title.watchTime))")
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.trailing)
        }
    }
}
