import SwiftUI

struct FirstRunSetupView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var stepIndex = 0
    @State private var audioCode = PlaybackLanguage.deviceCode
    @State private var subtitleCode = PlaybackLanguage.automaticCode
    @State private var seerrURL = PluginSettings.seerrURLString
    @State private var requestService = PluginSettings.requestService
    @State private var seerrUsername = ""
    @State private var seerrPassword = ""
    @State private var seerrStatus: String?
    @State private var isSigningInToSeerr = false
    @State private var pluginStatus: String?
    @State private var pluginNeedsRestart = false
    @State private var isInstallingPlugin = false
    @State private var isRestarting = false
    #if os(tvOS)
    private enum TVSetupFocus: Hashable {
        case back
        case skip
        case next
        case audio(String)
        case subtitle(String)
        case service(String)
        case server
        case username
        case password
        case signIn
        case install
        case restart
    }

    @FocusState private var tvFocus: TVSetupFocus?
    @Environment(\.isEnabled) private var tvIsEnabled
    #endif

    private var steps: [Step] {
        var list: [Step] = [.welcome, .languages, .seerr]
        if !session.lacksJellyfinOnlyFeatures {
            list.append(.plugin)
        }
        return list
    }

    private var step: Step { steps[min(stepIndex, steps.count - 1)] }
    private var isLastStep: Bool { stepIndex >= steps.count - 1 }

    var body: some View {
        #if os(tvOS)
        tvSetup
        #else
        phoneSetup
        #endif
    }

    private var phoneSetup: some View {
        ZStack {
            LoginPalette.canvas.ignoresSafeArea()
            LoginCanvasGlow(isRegularWidth: horizontalSizeClass == .regular)

            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 22) {
                        stepContent
                    }
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 26)
                    .padding(.bottom, 28)
                }
                footer
            }
        }
        .preferredColorScheme(.dark)
        .zelefinAccentTint()
        .interactiveDismissDisabled()
        .task {
            if seerrUsername.isEmpty {
                seerrUsername = session.session?.userName ?? ""
            }
            await session.detectIntroSkipper()
            await session.detectPlugins()
        }
    }

    private var header: some View {
        HStack {
            if stepIndex > 0 {
                Button(AppLanguage.string("connect.back_caps", default: "BACK")) { stepIndex -= 1 }
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.tint)
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLanguage.string("common.back", default: "Back"))
            }
            Spacer(minLength: 0)
            Button(isLastStep ? AppLanguage.string("ui.done", default: "DONE") : AppLanguage.string("ui.skip", default: "SKIP")) {
                if isLastStep {
                    finish()
                } else {
                    advance()
                }
            }
            .font(.caption.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(.tint)
            .buttonStyle(.plain)
            .accessibilityLabel(isLastStep ? AppLanguage.string("common.done", default: "Done") : "Skip")
        }
        .padding(.horizontal, 26)
        .padding(.top, 10)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .welcome: welcomeStep
        case .languages: languagesStep
        case .seerr: seerrStep
        case .plugin: pluginStep
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 18) {
            ConnectBrandMark(size: horizontalSizeClass == .regular ? 168 : 148)
            Text(AppLanguage.string("connect.welcome", default: "Welcome to Zelefin"))
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(LoginPalette.primaryText)
                .multilineTextAlignment(.center)
            Text(welcomeCopy)
                .font(.subheadline)
                .foregroundStyle(LoginPalette.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
    }

    private var languagesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(
                title: AppLanguage.string("detail.languages", default: "Languages"),
                subtitle: "Zelefin picks matching audio and subtitles when a title has them."
            )
            VStack(alignment: .leading, spacing: 0) {
                SettingsFieldLabel(title: AppLanguage.string("player.audio", default: "Audio"))
                    .padding(.bottom, 8)
                Picker(AppLanguage.string("player.audio", default: "Audio"), selection: $audioCode) {
                    ForEach(audioChoices, id: \.self) { code in
                        Text(PlaybackLanguage.displayName(for: code)).tag(code)
                    }
                }
                .pickerStyle(.menu)
                .tint(AccentPreferences.current)
                SettingsCardDivider()
                SettingsFieldLabel(title: AppLanguage.string("player.subtitles", default: "Subtitles"))
                    .padding(.bottom, 8)
                Picker(AppLanguage.string("player.subtitles", default: "Subtitles"), selection: $subtitleCode) {
                    ForEach(subtitleChoices, id: \.self) { code in
                        Text(PlaybackLanguage.displayName(for: code)).tag(code)
                    }
                }
                .pickerStyle(.menu)
                .tint(AccentPreferences.current)
            }
            .settingsLoginCard()
        }
        .padding(.top, 12)
    }

    private var seerrStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(
                title: AppLanguage.string("ui.requests", default: "Requests"),
                subtitle: "Optional. Request movies and shows that are not on this server yet. Skip if you do not use Seerr or Ombi."
            )
            VStack(alignment: .leading, spacing: 0) {
                if PluginSettings.isSeerrConfigured {
                    SettingsInfoRow(label: "Signed in as", value: PluginSettings.requestDisplayName ?? requestService.name)
                } else {
                    Picker(AppLanguage.string("connect.service", default: "Service"), selection: $requestService) {
                        ForEach(RequestService.allCases) { service in
                            Text(service.name).tag(service)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 14)
                    SettingsLabeledField(label: "Server", systemImage: "link") {
                        TextField(requestService == .ombi ? "https://ombi.example.com" : "https://seerr.example.com", text: $seerrURL)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    SettingsCardDivider()
                    SettingsLabeledField(label: "Username", systemImage: "person.fill") {
                        TextField(AppLanguage.string("connect.username_or_email", default: "Username or email"), text: $seerrUsername)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    SettingsCardDivider()
                    SettingsLabeledField(label: "Password", systemImage: "lock.fill") {
                        SecureField(AppLanguage.string("connect.password", default: "Password"), text: $seerrPassword)
                            .textContentType(.password)
                    }
                    SettingsPrimaryButton(
                        title: AppLanguage.string("connect.sign_in", default: "Sign In"),
                        isBusy: isSigningInToSeerr,
                        enabled: canSignInToSeerr,
                        prominent: true
                    ) {
                        Task { await signInToSeerr() }
                    }
                    .padding(.top, 16)
                }
                if let seerrStatus {
                    SettingsStatusText(text: seerrStatus, isError: !seerrStatus.contains(AppLanguage.string("ui.signed_in", default: "Signed in")))
                        .padding(.top, 12)
                }
            }
            .settingsLoginCard()
        }
        .padding(.top, 12)
    }

    private var pluginStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(
                title: "Zelefin plugin",
                subtitle: session.companionAvailable
                    ? "This server already has the Zelefin plugin. Lock-screen alerts can arrive while the app is closed."
                    : "Notifications need this plugin. It can alert this iPhone when titles are added or a stream starts, including while Zelefin is closed. Jellyfin needs a restart after install."
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(LoginPalette.primaryText)
                    Spacer(minLength: 8)
                    SettingsStatusValue(
                        text: pluginStatusLabel,
                        isPositive: session.companionAvailable || pluginNeedsRestart
                    )
                }
                if session.isAdministrator, !session.companionAvailable {
                    SettingsPrimaryButton(
                        title: isInstallingPlugin ? "Installing…" : "Install Plugin",
                        isBusy: isInstallingPlugin,
                        enabled: !isInstallingPlugin && !pluginNeedsRestart,
                        prominent: true
                    ) {
                        Task { await installPlugin() }
                    }
                    .padding(.top, 16)
                    if pluginNeedsRestart {
                        SettingsSecondaryButton(
                            title: isRestarting ? "Restarting…" : "Restart Jellyfin",
                            enabled: !isRestarting,
                            prominent: true
                        ) {
                            Task { await restartServer() }
                        }
                        .padding(.top, 10)
                    }
                } else if !session.isAdministrator, !session.companionAvailable {
                    SettingsStatusText(
                        text: "Ask a server administrator to install the Zelefin plugin from the catalog, or sign in with an admin account."
                    )
                    .padding(.top, 12)
                }
                if let pluginStatus {
                    SettingsStatusText(text: pluginStatus, isError: pluginStatus.contains("could not"))
                        .padding(.top, 12)
                }
            }
            .settingsLoginCard()
        }
        .padding(.top, 12)
    }

    private var welcomeCopy: String {
        session.lacksJellyfinOnlyFeatures
            ? "A few optional choices for this \(session.isEmbyServer ? "Emby" : "Silo") server: languages and Seerr or Ombi requests."
            : "A few optional choices for this server: languages, Seerr or Ombi requests, and the Zelefin plugin for lock-screen alerts."
    }

    private var pluginStatusLabel: String {
        if session.companionAvailable { return "Installed" }
        if pluginNeedsRestart { return "Restart needed" }
        return "Not on this server"
    }

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(steps.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == stepIndex ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.18)))
                        .frame(width: index == stepIndex ? 18 : 7, height: 7)
                }
            }
            .accessibilityLabel(String(format: AppLanguage.string("connect.step_of", default: "Step %d of %d"), stepIndex + 1, steps.count))

            SettingsPrimaryButton(title: isLastStep ? "Finish Setup" : AppLanguage.string("common.continue", default: "Continue"), prominent: true) {
                if isLastStep {
                    finish()
                } else {
                    advance()
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 28)
    }

    private func stepHeading(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(LoginPalette.primaryText)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(LoginPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var audioChoices: [String] {
        [PlaybackLanguage.automaticCode] + SubtitleSearchLanguage.choices.map(\.code)
    }

    private var subtitleChoices: [String] {
        [PlaybackLanguage.automaticCode, PlaybackLanguage.offCode] + SubtitleSearchLanguage.choices.map(\.code)
    }

    private var canSignInToSeerr: Bool {
        !seerrURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !seerrUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !seerrPassword.isEmpty
    }

    private func advance() {
        if step == .languages {
            Task { await session.applyPlaybackLanguages(audioCode: audioCode, subtitleCode: subtitleCode) }
        }
        stepIndex = min(stepIndex + 1, steps.count - 1)
    }

    private func finish() {
        Task {
            await session.applyPlaybackLanguages(audioCode: audioCode, subtitleCode: subtitleCode)
            session.completeFirstRunSetup()
        }
    }

    private func signInToSeerr() async {
        PluginSettings.seerrURLString = seerrURL
        PluginSettings.requestService = requestService
        guard PluginSettings.seerrURL != nil else {
            seerrStatus = "Enter a valid \(requestService.name) URL."
            return
        }
        isSigningInToSeerr = true
        seerrStatus = nil
        defer { isSigningInToSeerr = false }
        do {
            let name = try await PluginSettings.signIn(
                username: seerrUsername,
                password: seerrPassword,
                ownerAccountID: session.session?.accountID
            )
            seerrURL = PluginSettings.seerrURLString
            seerrPassword = ""
            seerrStatus = "Signed in as \(name)."
        } catch {
            seerrStatus = error.localizedDescription
        }
    }

    private func installPlugin() async {
        isInstallingPlugin = true
        pluginStatus = nil
        defer { isInstallingPlugin = false }
        do {
            try await session.installZelefinPlugin()
            pluginNeedsRestart = !session.companionAvailable
            pluginStatus = pluginNeedsRestart
                ? "Installed. Restart Jellyfin so the plugin can load."
                : "Installed."
        } catch {
            pluginStatus = error.localizedDescription
        }
    }

    private func restartServer() async {
        isRestarting = true
        defer { isRestarting = false }
        do {
            try await session.restartJellyfinAfterPluginInstall()
            pluginStatus = "Jellyfin is restarting. Reopen Zelefin in a minute if the library does not load."
        } catch {
            pluginStatus = error.localizedDescription
        }
    }

    private enum Step: Hashable {
        case welcome
        case languages
        case seerr
        case plugin
    }
}

#if os(tvOS)
extension FirstRunSetupView {
    private var tvSetup: some View {
        ZStack {
            LoginPalette.canvas.ignoresSafeArea()
            LoginCanvasGlow(isRegularWidth: true)
            HStack(alignment: .center, spacing: 48) {
                tvIntro
                    .frame(maxWidth: 480, maxHeight: .infinity, alignment: .leading)
                Rectangle()
                    .fill(LoginPalette.divider)
                    .frame(width: 1, height: 520)
                tvPanel
                    .frame(maxWidth: 760, maxHeight: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 64)
            .padding(.vertical, 36)
        }
        .preferredColorScheme(.dark)
        .zelefinAccentTint()
        .interactiveDismissDisabled()
        .defaultFocus($tvFocus, preferredFocus)
        .onAppear {
            // defaultFocus alone leaves this cover unfocused when it was presented over a
            // disabled tree; claim focus outright so the remote always lands somewhere.
            if tvIsEnabled, tvFocus == nil {
                tvFocus = preferredFocus
            }
        }
        .onChange(of: tvIsEnabled) { _, isEnabled in
            // The cover can appear while an Add User sheet is closing; once the tree is
            // enabled, take the focus that could not be taken at presentation time.
            if isEnabled, tvFocus == nil {
                tvFocus = preferredFocus
            }
        }
        .onChange(of: stepIndex) { _, _ in
            tvFocus = preferredFocus
        }
        .task {
            if seerrUsername.isEmpty {
                seerrUsername = session.session?.userName ?? ""
            }
            await session.detectIntroSkipper()
            await session.detectPlugins()
        }
    }

    private var preferredFocus: TVSetupFocus {
        switch step {
        case .welcome:
            .next
        case .languages:
            .audio(audioCode)
        case .seerr:
            PluginSettings.isSeerrConfigured ? .next : .service(requestService.rawValue)
        case .plugin:
            if session.isAdministrator, !session.companionAvailable, !pluginNeedsRestart {
                .install
            } else if pluginNeedsRestart {
                .restart
            } else {
                .next
            }
        }
    }

    private var tvIntro: some View {
        VStack(alignment: .leading, spacing: 18) {
            ConnectBrandMark(size: 84)
            Text(tvStepTitle)
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(LoginPalette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(tvStepSubtitle)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(LoginPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(steps.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == stepIndex ? AnyShapeStyle(LoginPalette.periwinkle) : AnyShapeStyle(Color.white.opacity(0.22)))
                        .frame(width: index == stepIndex ? 28 : 10, height: 10)
                }
            }
            .accessibilityLabel(String(format: AppLanguage.string("connect.step_of", default: "Step %d of %d"), stepIndex + 1, steps.count))
            Text(String(format: AppLanguage.string("connect.step_of", default: "Step %d of %d"), stepIndex + 1, steps.count))
                .font(.system(size: 16, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LoginPalette.captionText)
        }
    }

    private var tvStepTitle: String {
        switch step {
        case .welcome:
            AppLanguage.string("connect.welcome", default: "Welcome to Zelefin")
        case .languages:
            AppLanguage.string("detail.languages", default: "Languages")
        case .seerr:
            AppLanguage.string("ui.requests", default: "Requests")
        case .plugin:
            AppLanguage.string("settings.zelefin_section", default: "Zelefin")
        }
    }

    private var tvStepSubtitle: String {
        switch step {
        case .welcome:
            if session.lacksJellyfinOnlyFeatures {
                AppLanguage.string(
                    "connect.tv_welcome_other",
                    default: "Set the languages for this server, and connect Seerr or Ombi if you want to request titles."
                )
            } else {
                AppLanguage.string(
                    "connect.tv_welcome_jellyfin",
                    default: "Set the languages for this server, connect Seerr or Ombi if you want to request titles, and install the Zelefin plugin for notifications."
                )
            }
        case .languages:
            AppLanguage.string(
                "connect.tv_languages_help",
                default: "Zelefin picks matching audio and subtitles when a title has them."
            )
        case .seerr:
            AppLanguage.string(
                "connect.tv_requests_help",
                default: "Optional. Request movies and shows that are not on this server yet."
            )
        case .plugin:
            session.companionAvailable
                ? AppLanguage.string(
                    "connect.tv_plugin_ready",
                    default: "This server already has the Zelefin plugin."
                )
                : AppLanguage.string(
                    "connect.tv_plugin_help",
                    default: "Notifications need this plugin. Jellyfin needs a restart after it is installed."
                )
        }
    }

    private var tvPanel: some View {
        VStack(alignment: .leading, spacing: 28) {
            tvStepControls
                .frame(maxWidth: .infinity, alignment: .topLeading)
            tvActions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var tvStepControls: some View {
        switch step {
        case .welcome:
            tvWelcomeOutline
        case .languages:
            tvLanguageColumns
        case .seerr:
            tvRequestForm
        case .plugin:
            tvPluginCard
        }
    }

    private var tvWelcomeOutline: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(tvOutlineRows, id: \.title) { row in
                HStack(spacing: 16) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(LoginPalette.periwinkle)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(LoginPalette.primaryText)
                        Text(row.detail)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(LoginPalette.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
            }
        }
    }

    private var tvOutlineRows: [(symbol: String, title: String, detail: String)] {
        var rows: [(symbol: String, title: String, detail: String)] = [
            ("waveform", AppLanguage.string("detail.languages", default: "Languages"), AppLanguage.string("player.audio", default: "Audio") + " · " + AppLanguage.string("player.subtitles", default: "Subtitles")),
            ("plus.circle", AppLanguage.string("ui.requests", default: "Requests"), "Seerr · Ombi")
        ]
        if !session.lacksJellyfinOnlyFeatures {
            rows.append(("bell", AppLanguage.string("settings.zelefin_section", default: "Zelefin"), AppLanguage.string("connect.tv_plugin_row", default: "Notifications plugin")))
        }
        return rows
    }

    private var tvLanguageColumns: some View {
        HStack(alignment: .top, spacing: 20) {
            tvLanguageColumn(
                title: AppLanguage.string("player.audio", default: "Audio"),
                codes: audioChoices,
                selection: audioCode,
                focus: { .audio($0) },
                choose: { audioCode = $0 }
            )
            tvLanguageColumn(
                title: AppLanguage.string("player.subtitles", default: "Subtitles"),
                codes: subtitleChoices,
                selection: subtitleCode,
                focus: { .subtitle($0) },
                choose: { subtitleCode = $0 }
            )
        }
    }

    private func tvLanguageColumn(
        title: String,
        codes: [String],
        selection: String,
        focus: @escaping (String) -> TVSetupFocus,
        choose: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 14, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LoginPalette.captionText)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(codes, id: \.self) { code in
                        let isSelected = selection == code
                        Button {
                            choose(code)
                        } label: {
                            HStack(spacing: 12) {
                                Text(PlaybackLanguage.displayName(for: code))
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(LoginPalette.primaryText)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(LoginPalette.primaryText)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.white.opacity(isSelected ? 0.16 : 0.06))
                            )
                            .modifier(TVLoginFocus(cornerRadius: 12))
                        }
                        .buttonStyle(TVPlainButtonStyle())
                        .focusEffectDisabled()
                        .focused($tvFocus, equals: focus(code))
                    }
                }
                .padding(.vertical, 4)
            }
            .focusSection()
        }
        .frame(maxWidth: .infinity, maxHeight: 440, alignment: .topLeading)
    }

    @ViewBuilder
    private var tvRequestForm: some View {
        if PluginSettings.isSeerrConfigured {
            VStack(alignment: .leading, spacing: 8) {
                Text(AppLanguage.string("ui.signed_in", default: "Signed in"))
                    .font(.system(size: 14, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(LoginPalette.captionText)
                Text(PluginSettings.requestDisplayName ?? requestService.name)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(LoginPalette.primaryText)
                if let seerrStatus {
                    Text(seerrStatus)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(seerrStatus.contains(AppLanguage.string("ui.signed_in", default: "Signed in")) ? LoginPalette.success : LoginPalette.failure)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ForEach(RequestService.allCases) { service in
                        let selected = requestService == service
                        Button {
                            requestService = service
                        } label: {
                            Text(service.name)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(LoginPalette.primaryText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 58)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.white.opacity(selected ? 0.16 : 0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(selected ? Color.white.opacity(0.7) : LoginPalette.divider, lineWidth: selected ? 1.5 : 1)
                                )
                                .modifier(TVLoginFocus())
                        }
                        .buttonStyle(TVPlainButtonStyle())
                        .focusEffectDisabled()
                        .focused($tvFocus, equals: .service(service.rawValue))
                    }
                }
                tvSetupField(
                    label: AppLanguage.string("connect.server_url_caps", default: "SERVER URL"),
                    systemImage: "link",
                    text: seerrURL,
                    placeholder: requestService == .ombi ? "https://ombi.example.com" : "https://seerr.example.com",
                    focus: .server
                ) {
                    TVLoginTextInput(
                        text: $seerrURL,
                        placeholder: requestService == .ombi ? "https://ombi.example.com" : "https://seerr.example.com",
                        keyboard: .URL,
                        contentType: .URL,
                        submit: .next,
                        onSubmit: { tvFocus = .username }
                    )
                }
                tvSetupField(
                    label: AppLanguage.string("connect.username_caps", default: "USERNAME"),
                    systemImage: "person.fill",
                    text: seerrUsername,
                    placeholder: AppLanguage.string("connect.username_or_email", default: "Username or email"),
                    focus: .username
                ) {
                    TVLoginTextInput(
                        text: $seerrUsername,
                        placeholder: AppLanguage.string("connect.username_or_email", default: "Username or email"),
                        contentType: .username,
                        submit: .next,
                        onSubmit: { tvFocus = .password }
                    )
                }
                tvSetupField(
                    label: AppLanguage.string("connect.password_caps", default: "PASSWORD"),
                    systemImage: "lock.fill",
                    text: seerrPassword,
                    placeholder: AppLanguage.string("connect.password", default: "Password"),
                    secure: true,
                    focus: .password
                ) {
                    TVLoginTextInput(
                        text: $seerrPassword,
                        placeholder: AppLanguage.string("connect.password", default: "Password"),
                        isSecure: true,
                        contentType: .password,
                        submit: .go,
                        onSubmit: {
                            guard canSignInToSeerr, !isSigningInToSeerr else { return }
                            Task { await signInToSeerr() }
                        }
                    )
                }
                if let seerrStatus {
                    Text(seerrStatus)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(seerrStatus.contains(AppLanguage.string("ui.signed_in", default: "Signed in")) ? LoginPalette.success : LoginPalette.failure)
                        .lineLimit(2)
                }
            }
        }
    }

    private func tvSetupField<Field: View>(
        label: String,
        systemImage: String,
        text: String,
        placeholder: String,
        secure: Bool = false,
        focus: TVSetupFocus,
        @ViewBuilder content: () -> Field
    ) -> some View {
        return VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 13, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LoginPalette.captionText)
            ZStack(alignment: .leading) {
                content()
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .focused($tvFocus, equals: focus)
                HStack(spacing: 12) {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(tvFocus == focus ? LoginPalette.primaryText : LoginPalette.iconTint)
                        .frame(width: 22, height: 22)
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(LoginPalette.primaryText.opacity(0.45))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .allowsHitTesting(false)
            }
            .frame(height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(tvFocus == focus ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(tvFocus == focus ? Color.white : LoginPalette.divider, lineWidth: tvFocus == focus ? 3 : 1)
            )
        }
    }

    private var tvPluginCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(pluginStatusLabel)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(session.companionAvailable || pluginNeedsRestart ? LoginPalette.success : LoginPalette.primaryText)
                Spacer(minLength: 0)
            }
            if session.isAdministrator, !session.companionAvailable {
                tvButton(
                    isInstallingPlugin ? "Installing…" : "Install Plugin",
                    focus: .install,
                    prominent: true,
                    busy: isInstallingPlugin,
                    enabled: !isInstallingPlugin && !pluginNeedsRestart
                ) {
                    Task { await installPlugin() }
                }
                if pluginNeedsRestart {
                    tvButton(
                        isRestarting ? "Restarting…" : "Restart Jellyfin",
                        focus: .restart,
                        enabled: !isRestarting
                    ) {
                        Task { await restartServer() }
                    }
                }
            } else if !session.isAdministrator, !session.companionAvailable {
                Text(AppLanguage.string(
                    "connect.tv_plugin_admin",
                    default: "Ask a server administrator to install the Zelefin plugin, or sign in with an admin account."
                ))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(LoginPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let pluginStatus {
                Text(pluginStatus)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(pluginStatus.contains("could not") ? LoginPalette.failure : LoginPalette.secondaryText)
                    .lineLimit(3)
            }
        }
    }

    private var tvActions: some View {
        HStack(spacing: 16) {
            if stepIndex > 0 {
                tvButton(AppLanguage.string("connect.back_caps", default: "BACK"), focus: .back) {
                    stepIndex -= 1
                }
                .frame(width: 180)
            }
            Spacer(minLength: 12)
            if !isLastStep {
                tvButton(AppLanguage.string("ui.skip", default: "SKIP"), focus: .skip) {
                    advance()
                }
                .frame(width: 180)
            }
            tvButton(
                isLastStep
                    ? AppLanguage.string("connect.finish_setup", default: "Finish Setup")
                    : AppLanguage.string("common.continue", default: "Continue"),
                focus: .next,
                prominent: true
            ) {
                if isLastStep {
                    finish()
                } else {
                    advance()
                }
            }
            .frame(width: isLastStep ? 280 : 240)
        }
    }

    private func tvButton(
        _ title: String,
        focus: TVSetupFocus,
        prominent: Bool = false,
        busy: Bool = false,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(prominent ? LoginPalette.actionLabel : Color.white)
                }
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)
                    .foregroundStyle(prominent ? LoginPalette.actionLabel : Color.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background {
                if prominent {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [LoginPalette.lavender, LoginPalette.sky],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
            }
            .overlay {
                if !prominent {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(enabled ? 0.55 : 0.2), lineWidth: 1.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .modifier(TVLoginFocus())
            .opacity(enabled ? 1 : 0.42)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .disabled(!enabled || busy)
        .focused($tvFocus, equals: focus)
    }
}
#endif
