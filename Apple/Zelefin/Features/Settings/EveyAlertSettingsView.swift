import SwiftUI
import UserNotifications

/// Notification settings for an Evey server: what is announced (Evey's own per-profile levels), plus, for
/// administrators, server notices and who starts watching what.
struct EveyAlertSections: View {
    @Environment(SessionStore.self) private var session
    @AppStorage(LibraryAlertSettings.enabledKey) private var isEnabled = true
    #if !os(tvOS)
    @AppStorage(EveyAlertMonitor.Keys.adminAlerts) private var adminAlerts = true
    @AppStorage(EveyAlertMonitor.Keys.streamAlerts) private var streamAlerts = true
    #endif
    @State private var settings = EveyNotificationSettings()
    @State private var loaded = false
    @State private var isAdmin = false
    @State private var authorization: UNAuthorizationStatus = .notDetermined
    @State private var errorMessage: String?
    @State private var isPushing = false

    private var pushRegistered: Bool {
        session.session.map { SessionStore.eveyPushRegistered(accountID: $0.accountID) } ?? false
    }

    private var client: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        content
            #if !os(tvOS)
            .task { await load() }
            .onChange(of: isEnabled) { _, on in
                Task {
                    guard on else {
                        await session.syncEveyPush()
                        isPushing = false
                        return
                    }
                    _ = await LibraryAlertCenter.shared.requestAuthorization()
                    authorization = await LibraryAlertCenter.shared.authorizationStatus()
                    if authorization == .denied { isEnabled = false }
                    await session.syncEveyPush()
                    isPushing = pushRegistered
                }
            }
            #endif
    }

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        Section {
            Text(AppLanguage.string("evey.alerts.tv", default: "Evey's notification bell is on your server. Alerts on this device are for iPhone, iPad, Mac and Android."))
        }
        .zelefinRowBackground()
        #else
        Section {
            Toggle(AppLanguage.string("settings.notifications", default: "Notifications"), isOn: $isEnabled)
            if let errorMessage {
                SettingsStatusText(text: errorMessage, isError: true)
            }
        } footer: {
            Text(footer)
        }
        .zelefinRowBackground()

        if isEnabled, loaded {
            Section {
                levelPicker(AppLanguage.string("evey.alerts.movies", default: "New Movies"), \.movies)
                levelPicker(AppLanguage.string("evey.alerts.series", default: "New Series and Episodes"), \.series)
                levelPicker(AppLanguage.string("evey.alerts.music", default: "New Music"), \.music)
            } header: {
                Text(AppLanguage.string("ui.alert_me_about", default: "Alert Me About"))
            } footer: {
                Text(AppLanguage.string("evey.alerts.levels_footer", default: "Evey decides what is relevant from the genres you usually watch. These are your profile's levels on the server, so they match its bell and e-mail."))
            }
            .zelefinRowBackground()

            if isAdmin {
                Section {
                    if !isPushing {
                        Toggle(AppLanguage.string("evey.alerts.admin", default: "Server Notices"), isOn: $adminAlerts)
                    }
                    Toggle(AppLanguage.string("evey.alerts.streams", default: "Someone Starts Watching"), isOn: $streamAlerts)
                } header: {
                    Text(AppLanguage.string("ui.administrator", default: "Administrator"))
                } footer: {
                    Text(AppLanguage.string("evey.alerts.streams_footer", default: "A banner when another profile starts a movie or episode while Zelefin is open. New requests and server problems arrive with your other alerts."))
                }
                .zelefinRowBackground()
            }

            AlertSuppressionSections(includesMuteWhileOpen: false)
        }
        #endif
    }

    #if !os(tvOS)
    private var footer: String {
        let base = AppLanguage.string("evey.alerts.push_footer", default: "Your server sends alerts to this device even when Zelefin is closed. They are encrypted so only this device can read them. Needs Evey 0.1.24 or later.")
        if authorization == .denied {
            return AppLanguage.string("evey.alerts.denied", default: "Notifications are off in system Settings. Turn them on for Zelefin to get banners.") + "\n\n" + base
        }
        return base
    }

    private func levelPicker(_ title: String, _ keyPath: WritableKeyPath<EveyNotificationSettings, EveyNotificationLevel>) -> some View {
        Picker(title, selection: Binding(
            get: { settings[keyPath: keyPath] },
            set: { next in
                settings[keyPath: keyPath] = next
                Task { await save() }
            }
        )) {
            ForEach(EveyNotificationLevel.allCases) { level in
                Text(level.title).tag(level)
            }
        }
    }

    private func load() async {
        authorization = await LibraryAlertCenter.shared.authorizationStatus()
        isPushing = pushRegistered
        guard let client else { return }
        isAdmin = await client.isServerAdmin()
        if let current = try? await client.notificationSettings() { settings = current }
        loaded = true
    }

    private func save() async {
        guard let client else { return }
        do {
            try await client.updateNotificationSettings(settings)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    #endif
}
