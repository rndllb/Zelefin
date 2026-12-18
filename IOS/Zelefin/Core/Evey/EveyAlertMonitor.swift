#if !os(tvOS)
import Foundation

/// Evey has no mobile push (its push is browser-only), so Zelefin asks the server for what is new while the app is
/// open and shows each entry as a local notification, the way Jellyfin's alerts arrive. For administrators it also
/// watches for server notices and for someone starting a title.
@MainActor
final class EveyAlertMonitor {
    static let shared = EveyAlertMonitor()

    enum Keys {
        static let adminAlerts = "zelefin.evey.alerts.admin"
        static let streamAlerts = "zelefin.evey.alerts.streams"
    }

    static var adminAlertsOn: Bool { UserDefaults.standard.object(forKey: Keys.adminAlerts) as? Bool ?? true }
    static var streamAlertsOn: Bool { UserDefaults.standard.object(forKey: Keys.streamAlerts) as? Bool ?? true }

    private let interval: Duration = .seconds(15)

    /// Polls until cancelled. Run it from a task tied to the app being active and an Evey account being signed in.
    func run(session: SessionStore) async {
        while !Task.isCancelled {
            if LibraryAlertSettings.isEnabled, let client = session.library as? EveyLibraryClient,
               let account = session.session?.accountID {
                await poll(client: client, account: account, userName: session.session?.userName ?? "")
            }
            try? await Task.sleep(for: interval)
        }
    }

    private func poll(client: EveyLibraryClient, account: String, userName: String) async {
        var alerts: [LibraryAlert] = []
        // What push already tells this phone about is not shown a second time when the app is opened. The entries are
        // still marked seen, so turning push off later does not replay them.
        let pushed = Set(EveyPushRegistration.saved(for: account)?.categoryIDs ?? [])

        if let entries = try? await client.notifications() {
            let new = fresh(entries, scope: "user", account: account)
            if !pushed.isSuperset(of: ["library", "requests"]) { alerts += new.map { $0.alert(isAdminFeed: false) } }
        }

        if await client.isServerAdmin() {
            if Self.adminAlertsOn, let entries = try? await client.adminNotifications() {
                let new = fresh(entries, scope: "admin", account: account)
                if !pushed.isSuperset(of: ["adminRequests", "server"]) { alerts += new.map { $0.alert(isAdminFeed: true) } }
            }
            if Self.streamAlertsOn {
                let streams = await streamAlerts(client: client, account: account, userName: userName)
                if !pushed.contains("playback") { alerts += streams }
            }
        }

        guard !alerts.isEmpty else { return }
        // A burst (a big import) collapses to the newest few so the lock screen isn't flooded.
        LibraryAlertCenter.shared.post(Array(alerts.prefix(5)), generatedLocally: true)
        if alerts.count > 5 {
            LibraryAlertCenter.shared.post([
                LibraryAlert(
                    kind: .newTitle,
                    title: "And more",
                    body: "\(alerts.count - 5) more updates on your server.",
                    itemID: nil,
                    id: "evey-more-\(Int(Date().timeIntervalSince1970))"
                ),
            ], generatedLocally: true)
        }
    }

    private func streamAlerts(client: EveyLibraryClient, account: String, userName: String) async -> [LibraryAlert] {
        guard let sessions = try? await client.playbackSessions(activeWithinSeconds: 60) else { return [] }
        let playing = sessions.filter { $0.nowPlayingName != nil && !$0.isPaused }
        let keys = Dictionary(uniqueKeysWithValues: playing.map { ("\($0.id)|\($0.nowPlaying?.id ?? $0.nowPlayingName ?? "")", $0) })
        let known = seenSet("streams", account: account)
        let isFirst = known == nil
        let new = keys.keys.filter { !(known ?? []).contains($0) }
        saveSeen(Set(keys.keys), scope: "streams", account: account)
        guard !isFirst else { return [] }
        return new.compactMap { key in
            guard let playingSession = keys[key] else { return nil }
            // Your own playback is not news.
            if LibraryAlertSettings.isPlaybackActive,
               playingSession.userName.localizedCaseInsensitiveCompare(userName) == .orderedSame
                || playingSession.userName.lowercased().hasPrefix(userName.lowercased() + " (") { return nil }
            return .streamStarted(
                user: playingSession.userName,
                title: playingSession.nowPlayingName ?? "a title",
                itemID: playingSession.nowPlaying?.seriesDetailItemID ?? playingSession.nowPlaying?.id,
                key: key
            )
        }
    }

    // MARK: Seen entries

    /// Entries not shown before. The first pass on an account only records what is already unread, so signing in
    /// does not fire a notification for every old entry.
    private func fresh(_ entries: [EveyNotification], scope: String, account: String) -> [EveyNotification] {
        let ids = Set(entries.map(\.id))
        let known = seenSet(scope, account: account)
        var seen = (known ?? []).union(ids)
        if seen.count > 600 { seen = ids }
        saveSeen(seen, scope: scope, account: account)
        guard let known else { return [] }
        return entries.filter { !known.contains($0.id) }.reversed()
    }

    private func key(_ scope: String, _ account: String) -> String { "zelefin.evey.alerts.seen.\(scope).\(account)" }

    private func seenSet(_ scope: String, account: String) -> Set<String>? {
        (UserDefaults.standard.array(forKey: key(scope, account)) as? [String]).map(Set.init)
    }

    private func saveSeen(_ ids: Set<String>, scope: String, account: String) {
        UserDefaults.standard.set(Array(ids), forKey: key(scope, account))
    }
}
#endif
