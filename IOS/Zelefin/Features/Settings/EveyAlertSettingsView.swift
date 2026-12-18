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

    private var client: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        content
            #if !os(tvOS)
            .task { await load() }
            .onChange(of: isEnabled) { _, on in
                guard on else { return }
                Task {
                    _ = await LibraryAlertCenter.shared.requestAuthorization()
                    authorization = await LibraryAlertCenter.shared.authorizationStatus()
                    if authorization == .denied { isEnabled = false }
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
                    Toggle(AppLanguage.string("evey.alerts.admin", default: "Server Notices"), isOn: $adminAlerts)
                    Toggle(AppLanguage.string("evey.alerts.streams", default: "Someone Starts Watching"), isOn: $streamAlerts)
                } header: {
                    Text(AppLanguage.string("ui.administrator", default: "Administrator"))
                } footer: {
                    Text(AppLanguage.string("evey.alerts.admin_footer", default: "New requests, failed backups and plugin errors, and a banner when another profile starts a movie or episode."))
                }
                .zelefinRowBackground()
            }

            EveyPushSections(isAdmin: isAdmin)

            AlertSuppressionSections(includesMuteWhileOpen: false)
        }
        #endif
    }

    #if !os(tvOS)
    private var footer: String {
        let base = AppLanguage.string("evey.alerts.footer", default: "Evey doesn't send push notifications to apps, so Zelefin checks your server every minute or so while it is open and notifies you of new titles.")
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

#if !os(tvOS)
/// Push while the app is closed. Evey cannot push to apps, so an administrator adds ONE webhook for the whole server
/// and every user's phone joins its channel through the Zelefin plugin in Evey: users only flip the switch.
private struct EveyPushSections: View {
    let isAdmin: Bool
    @Environment(SessionStore.self) private var session
    @State private var registration: EveyPushRegistration?
    @State private var selected: Set<String> = EveyPushCategory.defaultIDs
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var connected: Bool?
    @State private var webhook: EveyPushRelay.Info?
    @State private var copied: String?
    @State private var isTesting = false
    @State private var testResult: (text: String, isError: Bool)?

    private var categories: [EveyPushCategory] {
        EveyPushCategory.all.filter { isAdmin || !$0.adminOnly }
    }

    var body: some View {
        Group {
            Section {
                Toggle(
                    AppLanguage.string("evey.push.toggle", default: "Alerts When Zelefin Is Closed"),
                    isOn: Binding(get: { registration != nil }, set: { next in Task { await setOn(next) } })
                )
                .disabled(isWorking)
                if isWorking { ProgressView() }
                if let errorMessage {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
            } footer: {
                Text(AppLanguage.string("evey.push.footer", default: "Evey can't push to apps itself, so Zelefin's push service relays your server's events. Turning this on joins this device to your server through the Zelefin plugin in Evey."))
            }
            .zelefinRowBackground()

            if let registration {
                Section {
                    ForEach(categories) { category in
                        Toggle(isOn: Binding(
                            get: { selected.contains(category.id) },
                            set: { next in Task { await setCategory(category.id, on: next) } }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.title)
                                Text(category.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(isWorking)
                    }
                } header: {
                    Text(AppLanguage.string("ui.alert_me_about", default: "Alert Me About"))
                }
                .zelefinRowBackground()

                Section {
                    Button(isTesting ? "Sending…" : "Send Test Alert") { Task { await sendTest(registration) } }
                        .disabled(isTesting)
                    if let testResult {
                        SettingsStatusText(text: testResult.text, isError: testResult.isError)
                    }
                } footer: {
                    Text(AppLanguage.string("evey.push.test_footer", default: "Checks that this device can receive alerts from Zelefin's push service. It doesn't involve Evey."))
                }
                .zelefinRowBackground()

                Section {
                    LabeledContent(AppLanguage.string("evey.push.status", default: "Server")) {
                        switch connected {
                        case true?: Text("Connected").foregroundStyle(.green)
                        case false?: Text(isAdmin ? "Waiting for the webhook" : "Waiting for your administrator").foregroundStyle(.orange)
                        default: ProgressView()
                        }
                    }
                    if isAdmin {
                        if let webhook {
                            copyRow("URL", webhook.url)
                            copyRow("Secret", webhook.hookSecret)
                        }
                    }
                } header: {
                    Text(isAdmin ? AppLanguage.string("evey.push.webhook", default: "Webhook for Evey (once per server)") : "Server")
                } footer: {
                    if isAdmin { Text(setupSteps) }
                }
                .zelefinRowBackground()
            }
        }
        .task { await load() }
    }

    private var setupSteps: String {
        "In Evey: Admin → Webhooks → Create Webhook. Paste the URL and Secret, and tick the events: media.item.added, media.request.answered, media.request.available, media.request.created, playback.started, backup.failed, plugin.error, library.prune.suspended, transcode.failed, transcoding.derived_cache_full. Press Test and this turns to Connected. Everyone else on the server only turns on the switch above. Keep the secret to yourself."
    }

    private func copyRow(_ title: String, _ value: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            copied = title
        } label: {
            LabeledContent(title) {
                Text(copied == title ? "Copied" : (title == "Secret" ? "••••••••  Copy" : "Copy"))
                    .foregroundStyle(.tint)
            }
        }
    }

    private func load() async {
        registration = session.eveyPushRegistration
        if let registration { selected = Set(registration.categoryIDs) }
        await refreshStatus()
    }

    private func sendTest(_ registration: EveyPushRegistration) async {
        isTesting = true
        testResult = nil
        defer { isTesting = false }
        if let failure = await EveyPushRelay.sendTest(registration) {
            testResult = (failure, true)
        } else {
            testResult = ("Sent. It should arrive in a few seconds.", false)
        }
    }

    private func refreshStatus() async {
        guard let registration else { connected = nil; webhook = nil; return }
        if isAdmin, let info = try? await session.eveyWebhookInfo() {
            webhook = info
            connected = info.verified
        } else {
            connected = await EveyPushRelay.status(registration)?.verified
        }
    }

    private func setOn(_ next: Bool) async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        if next {
            _ = await PushNotificationCenter.requestPermissionIfNeeded()
            do {
                registration = try await session.enableEveyPush(categoryIDs: selected)
                await refreshStatus()
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            await session.disableEveyPush()
            registration = nil
            connected = nil
            webhook = nil
        }
    }

    private func setCategory(_ id: String, on next: Bool) async {
        if next { selected.insert(id) } else { selected.remove(id) }
        isWorking = true
        defer { isWorking = false }
        do {
            registration = try await session.enableEveyPush(categoryIDs: selected)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif
