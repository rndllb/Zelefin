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
    @State private var subtitleUser = ""
    @State private var subtitlePassword = ""
    @State private var subtitleKey = ""
    @State private var subtitleAccount: String?
    @State private var subtitleStatus: String?
    @State private var isSigningInToSubtitles = false
    @State private var subvaultOn = SubtitleProviderStore.subvaultEnabled
    @State private var savedKeys: Set<SubtitleProvider> = []
    /// The source whose sign-in is open.
    @State private var openSource: SubtitleProvider?
    @State private var isLandscape = false
    @State private var wideContentHeight: CGFloat = 0
    /// Languages as they were when setup was opened again from Settings; nil the first time.
    @State private var startingLanguages: [String]?
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetId = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var customAccentHex = AccentPreferences.defaultCustomHex
    @AppStorage(PageBackdropPreferences.enabledKey) private var accentBackground = true
    @AppStorage(TitlePageBackdropPreferences.enabledKey) private var titlePageBackdrop = true
    @AppStorage(HomeArtworkBackdropPreferences.enabledKey) private var homeArtworkBackdrop = false
    @AppStorage(SpoilerProtection.key) private var hidesSpoilers = false
    @AppStorage(PlaybackPreferences.autoSkipIntroKey) private var autoSkipIntro = false
    @AppStorage(PlaybackPreferences.autoSkipRecapKey) private var autoSkipRecap = false
    @AppStorage(PlaybackPreferences.autoSkipCreditsKey) private var autoSkipCredits = false
    @AppStorage(PlaybackPreferences.autoPlayNextEpisodeKey) private var autoPlayNextEpisode = true
    #if os(tvOS)
    private enum TVSetupFocus: Hashable {
        case back
        case skip
        case next
        case audioRow
        case subtitleRow
        case language(String)
        case service(String)
        case server
        case username
        case password
        case apiKey
        case signIn
        case accent(String)
        case option(String)
        case source(SubtitleProvider)
        case install
        case restart
    }

    @FocusState private var tvFocus: TVSetupFocus?
    @Environment(\.isEnabled) private var tvIsEnabled

    private enum TVLanguageKind {
        case audio
        case subtitles
    }

    /// Which language grid is open over the page.
    @State private var tvPicking: TVLanguageKind?
    #endif

    private var steps: [Step] {
        // The plugin comes before Requests: it holds the server's Seerr address.
        var list: [Step] = [.welcome, .languages, .look, .watching, .subtitles]
        if !session.lacksJellyfinOnlyFeatures {
            list.append(.plugin)
        }
        // Evey takes requests itself; there is no Seerr or Ombi to set up.
        if !session.isEveyServer {
            list.append(.seerr)
        }
        return list
    }

    private var step: Step { steps[min(stepIndex, steps.count - 1)] }
    private var isLastStep: Bool { stepIndex >= steps.count - 1 }

    var body: some View {
        Group {
            #if os(tvOS)
            tvSetup
            #else
            phoneSetup
            #endif
        }
        .task(id: step) { await importRequestServer() }
        .onAppear {
            let account = OpenSubtitlesAPI()
            subtitleAccount = account.isSignedIn ? account.userName : nil
            savedKeys = Set([.subDL, .subSource].filter { SubtitleProviderStore.key(for: $0) != nil })
            if startingLanguages == nil, let id = session.session?.accountID, FirstRunSetupStore.hasCompleted(accountID: id) {
                audioCode = PlaybackPreferences.audioLanguageCode
                subtitleCode = PlaybackPreferences.subtitleLanguageCode
                startingLanguages = [audioCode, subtitleCode]
            }
        }
    }

    /// Fills the Requests server from the Zelefin plugin, unless one is already there.
    private func importRequestServer() async {
        guard step == .seerr, requestService == .seerr, seerrURL.isEmpty else { return }
        guard let url = await session.companionSeerrURL(), seerrURL.isEmpty else { return }
        seerrURL = url
    }

    /// The app's own background, so a color or the Accent Background switch shows here as it will look later.
    private var setupBackground: some View {
        #if os(tvOS)
        PageBackdropBackground(page: "setup", preview: tvShownAccent)
        #else
        PageBackdropBackground(page: "setup")
        #endif
    }

    private var phoneSetup: some View {
        ZStack {
            setupBackground

            if usesTwoColumns {
                wideSetup
            } else {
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
        }
        // The whole screen, keyboard included, so typing in portrait doesn't read as landscape.
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size, initial: true) { _, size in
                    isLandscape = size.width > size.height
                }
            }
            .ignoresSafeArea()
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
        case .welcome:
            if usesTwoColumns { welcomeOutline } else { welcomeStep }
        case .languages: languagesStep
        case .look: lookStep
        case .watching: watchingStep
        case .subtitles: subtitlesStep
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

    private var subtitlesHelp: String {
        let benefit = "When a title has no subtitles you like, choose Add Subtitles on its page. Zelefin searches every source you turn on here and lists the best matches together. Your server needs no subtitle plugin, and the files stay on this device. Use one, some, or all of them."
        #if os(tvOS)
        return benefit
        #else
        return benefit + " " + AppLanguage.string(
            "connect.subtitles_import_help",
            default: "You can also import a subtitle file of your own from a title’s Add Subtitles menu, no account needed."
        )
        #endif
    }

    private func sourceHelp(_ source: SubtitleProvider) -> String {
        switch source {
        case .subvault: "Free, with no account. Covers TV episodes only, so movies need another source."
        case .openSubtitles: "Movies and shows. Sign in with a free OpenSubtitles.com account, using your username, not your email. Downloads count toward that account’s daily limit."
        case .subDL: "Movies and shows. Make a free account at subdl.com, then copy the API key from your account page. Downloads count toward that account’s daily limit."
        case .subSource: "Movies and shows. Make a free account at subsource.net, then copy the key from its API tab."
        }
    }

    private func isSourceOn(_ source: SubtitleProvider) -> Bool {
        switch source {
        case .subvault: subvaultOn
        case .openSubtitles: subtitleAccount != nil
        case .subDL, .subSource: savedKeys.contains(source)
        }
    }

    private func sourceStatus(_ source: SubtitleProvider) -> String {
        switch source {
        case .subvault: subvaultOn ? "On" : "Off"
        case .openSubtitles: subtitleAccount.map { "Signed in as \($0)" } ?? "Not signed in"
        case .subDL, .subSource: savedKeys.contains(source) ? "Key saved" : "No key yet"
        }
    }

    private func setSubvault(_ on: Bool) {
        subvaultOn = on
        SubtitleProviderStore.subvaultEnabled = on
    }

    private func openSignIn(_ source: SubtitleProvider?) {
        subtitleStatus = nil
        subtitleKey = ""
        subtitlePassword = ""
        openSource = source
    }

    private var canSaveSourceKey: Bool { !subtitleKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Checks the key with the service before keeping it.
    private func saveSourceKey(_ source: SubtitleProvider) async {
        guard canSaveSourceKey, !isSigningInToSubtitles else { return }
        isSigningInToSubtitles = true
        subtitleStatus = nil
        defer { isSigningInToSubtitles = false }
        do {
            try await SubtitleProviderStore.checkAndSaveKey(subtitleKey, for: source)
            savedKeys.insert(source)
            closeSource(source)
        } catch {
            if openSource == source { subtitleStatus = error.localizedDescription }
        }
    }

    private func closeSource(_ source: SubtitleProvider) {
        guard openSource == source else { return }
        openSignIn(nil)
        #if os(tvOS)
        focusSoon(.source(source))
        #endif
    }

    private struct SetupOption: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let detail: String
        let isOn: Binding<Bool>
    }

    private var backgroundOptions: [SetupOption] {
        [
            SetupOption(
                id: "accent", symbol: "circle.lefthalf.filled",
                title: AppLanguage.string("settings.accent_background", default: "Accent Background"),
                detail: "A soft glow of your accent color behind Library, Movies, Shows and other main pages. Off is plain black.",
                isOn: $accentBackground
            ),
            SetupOption(
                id: "title", symbol: "photo",
                title: AppLanguage.string("settings.title_page_backdrop", default: "Title Page Artwork Backdrop"),
                detail: "A blurred copy of the movie or show’s own artwork behind its page. Off is a plain background.",
                isOn: $titlePageBackdrop
            ),
            SetupOption(
                id: "home", symbol: "house",
                title: AppLanguage.string("settings.home_artwork_backdrop", default: "Home Artwork Backdrop"),
                detail: "A blurred copy of the featured title behind Home. Off is a plain background.",
                isOn: $homeArtworkBackdrop
            )
        ]
    }

    private var watchingOptions: [SetupOption] {
        [
            SetupOption(
                id: "spoilers", symbol: "eye.slash", title: "Hide Spoilers",
                detail: "Covers the picture and description of episodes you haven’t watched. Reveal any one of them when you want to.",
                isOn: $hidesSpoilers
            ),
            SetupOption(
                id: "intro", symbol: "forward", title: "Skip Intros Automatically",
                detail: "Off shows a Skip button instead.", isOn: $autoSkipIntro
            ),
            SetupOption(
                id: "recap", symbol: "arrow.uturn.forward", title: "Skip Recaps Automatically",
                detail: "Jumps past “previously on”.", isOn: $autoSkipRecap
            ),
            SetupOption(
                id: "credits", symbol: "forward.end", title: "Skip Credits Automatically",
                detail: "Jumps past the end credits.", isOn: $autoSkipCredits
            ),
            SetupOption(
                id: "next", symbol: "play.square.stack", title: "Play the Next Episode",
                detail: "Starts the next episode when one ends.", isOn: $autoPlayNextEpisode
            )
        ]
    }

    private static let lookHelp = "Pick the color for buttons and highlights, and what sits behind your pages. You can change these any time in Settings → Interface."
    private static let watchingHelp = "Skipping works when skip times are known for a title. You can change all of this later in Settings."

    private var needsSubtitleKey: Bool { OpenSubtitlesAPI().apiKey == nil }

    private var canSignInToSubtitles: Bool {
        !subtitleUser.trimmingCharacters(in: .whitespaces).isEmpty
            && !subtitlePassword.isEmpty
            && (!needsSubtitleKey || !subtitleKey.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    private func signInToSubtitles() async {
        isSigningInToSubtitles = true
        subtitleStatus = nil
        defer { isSigningInToSubtitles = false }
        let name = subtitleUser.trimmingCharacters(in: .whitespaces)
        do {
            try await OpenSubtitlesAPI().signIn(
                user: name,
                password: subtitlePassword,
                apiKey: subtitleKey.trimmingCharacters(in: .whitespaces)
            )
            subtitleAccount = name
            closeSource(.openSubtitles)
        } catch {
            subtitleStatus = error.localizedDescription
        }
    }

    private var lookStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(title: "Look and feel", subtitle: Self.lookHelp)
            VStack(alignment: .leading, spacing: 14) {
                AccentColorPickerGrid(accentPresetId: $accentPresetId, customAccentHex: $customAccentHex)
                if accentPresetId == AccentPreferences.customId {
                    CustomAccentColorControls(accentPresetId: $accentPresetId, customAccentHex: $customAccentHex)
                }
            }
            .settingsLoginCard()
            optionCard(backgroundOptions)
        }
        .padding(.top, 12)
    }

    private var watchingStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(title: "While you watch", subtitle: Self.watchingHelp)
            optionCard(watchingOptions)
        }
        .padding(.top, 12)
    }

    private func optionCard(_ options: [SetupOption]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(options) { option in
                if option.id != options.first?.id {
                    Divider().overlay(LoginPalette.divider)
                }
                Toggle(isOn: option.isOn) { optionLabel(option.title, option.detail) }
                    .tint(AccentPreferences.current)
            }
        }
        .settingsLoginCard()
    }

    private func optionLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(LoginPalette.primaryText)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(LoginPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static let subtitleSources: [SubtitleProvider] = [.subvault, .openSubtitles, .subDL, .subSource]

    private var subtitlesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(title: "Subtitle sources", subtitle: subtitlesHelp)
            Toggle(isOn: Binding(get: { subvaultOn }, set: { setSubvault($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    optionLabel("Subvault", sourceHelp(.subvault))
                    sourceStatusText(.subvault)
                }
            }
            .tint(AccentPreferences.current)
            .settingsLoginCard()
            ForEach(Self.subtitleSources.dropFirst()) { source in
                sourceCard(source)
            }
        }
        .padding(.top, 12)
    }

    private func sourceStatusText(_ source: SubtitleProvider) -> some View {
        Text(sourceStatus(source))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(isSourceOn(source) ? AnyShapeStyle(.tint) : AnyShapeStyle(LoginPalette.captionText))
    }

    private func sourceCard(_ source: SubtitleProvider) -> some View {
        let isOpen = openSource == source
        return VStack(alignment: .leading, spacing: 0) {
            optionLabel(source.title, sourceHelp(source))
            sourceStatusText(source)
                .padding(.top, 3)
            if !isSourceOn(source) {
                if isOpen {
                    sourceFields(source)
                        .padding(.top, 14)
                } else {
                    SettingsSecondaryButton(
                        title: source == .openSubtitles ? AppLanguage.string("connect.sign_in", default: "Sign In") : "Add Key",
                        enabled: !isSigningInToSubtitles,
                        prominent: true
                    ) {
                        openSignIn(source)
                    }
                    .padding(.top, 14)
                }
            }
        }
        .settingsLoginCard()
    }

    @ViewBuilder
    private func sourceFields(_ source: SubtitleProvider) -> some View {
        if source == .openSubtitles {
            SettingsLabeledField(label: "Username", systemImage: "person.fill") {
                TextField("OpenSubtitles username", text: $subtitleUser)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            SettingsCardDivider()
            SettingsLabeledField(label: "Password", systemImage: "lock.fill") {
                SecureField(AppLanguage.string("connect.password", default: "Password"), text: $subtitlePassword)
                    .textContentType(.password)
            }
            if needsSubtitleKey { SettingsCardDivider() }
        }
        if source != .openSubtitles || needsSubtitleKey {
            SettingsLabeledField(label: "API Key", systemImage: "key.fill") {
                SecureField("\(source.title) API key", text: $subtitleKey)
            }
        }
        if let subtitleStatus {
            SettingsStatusText(text: subtitleStatus, isError: true)
                .padding(.top, 12)
        }
        SettingsPrimaryButton(
            title: source == .openSubtitles ? AppLanguage.string("connect.sign_in", default: "Sign In") : "Save Key",
            isBusy: isSigningInToSubtitles,
            enabled: source == .openSubtitles ? canSignInToSubtitles : canSaveSourceKey,
            prominent: true
        ) {
            Task {
                if source == .openSubtitles { await signInToSubtitles() } else { await saveSourceKey(source) }
            }
        }
        .padding(.top, 16)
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
                        ForEach(RequestService.selectable) { service in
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
        if session.isEveyServer {
            return "A few optional choices: languages, colors and backgrounds, spoilers, and subtitle sources. Skip anything you like."
        }
        return session.lacksJellyfinOnlyFeatures
            ? "A few optional choices: languages, colors and backgrounds, spoilers, subtitle sources, and Seerr or Ombi requests. Skip anything you like."
            : "A few optional choices: languages, colors and backgrounds, spoilers, subtitle sources, the Zelefin plugin for lock-screen alerts, and Seerr or Ombi requests. Skip anything you like."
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

    /// In two columns the left one already says this.
    @ViewBuilder
    private func stepHeading(title: String, subtitle: String) -> some View {
        if !usesTwoColumns {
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
            Task { await saveLanguages() }
        }
        stepIndex = min(stepIndex + 1, steps.count - 1)
    }

    private func finish() {
        Task {
            await saveLanguages()
            session.completeFirstRunSetup()
        }
    }

    /// Running setup again leaves the server's language choices alone unless one was changed here.
    private func saveLanguages() async {
        guard startingLanguages != [audioCode, subtitleCode] else { return }
        await session.applyPlaybackLanguages(audioCode: audioCode, subtitleCode: subtitleCode)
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
        case look
        case watching
        case subtitles
        case seerr
        case plugin
    }
}

/// The two-column page: Apple TV, iPad in landscape, and Mac.
extension FirstRunSetupView {
    #if os(tvOS)
    private static let sideScale: CGFloat = 1
    #else
    private static let sideScale: CGFloat = 0.82
    #endif

    private var sideIntro: some View {
        VStack(alignment: .leading, spacing: 18) {
            ConnectBrandMark(size: 84 * Self.sideScale)
            Text(sideTitle)
                .font(.system(size: 40 * Self.sideScale, weight: .bold))
                .foregroundStyle(LoginPalette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(sideSubtitle)
                .font(.system(size: 20 * Self.sideScale, weight: .medium))
                .foregroundStyle(LoginPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(steps.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == stepIndex ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.22)))
                        .frame(width: index == stepIndex ? 28 : 10, height: 10)
                }
            }
            .accessibilityLabel(String(format: AppLanguage.string("connect.step_of", default: "Step %d of %d"), stepIndex + 1, steps.count))
            Text(String(format: AppLanguage.string("connect.step_of", default: "Step %d of %d"), stepIndex + 1, steps.count))
                .font(.system(size: 16 * Self.sideScale, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LoginPalette.captionText)
        }
    }

    private var sideTitle: String {
        switch step {
        case .welcome:
            AppLanguage.string("connect.welcome", default: "Welcome to Zelefin")
        case .languages:
            AppLanguage.string("detail.languages", default: "Languages")
        case .subtitles:
            "Subtitle sources"
        case .look:
            "Look and feel"
        case .watching:
            "While you watch"
        case .seerr:
            AppLanguage.string("ui.requests", default: "Requests")
        case .plugin:
            AppLanguage.string("settings.zelefin_section", default: "Zelefin")
        }
    }

    private var sideSubtitle: String {
        switch step {
        case .welcome:
            welcomeCopy
        case .languages:
            AppLanguage.string(
                "connect.tv_languages_help",
                default: "Zelefin picks matching audio and subtitles when a title has them."
            )
        case .subtitles:
            subtitlesHelp
        case .look:
            Self.lookHelp
        case .watching:
            Self.watchingHelp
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

    private var welcomeOutline: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(outlineRows, id: \.title) { row in
                HStack(spacing: 16) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 22 * Self.sideScale, weight: .semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .font(.system(size: 22 * Self.sideScale, weight: .semibold))
                            .foregroundStyle(LoginPalette.primaryText)
                        Text(row.detail)
                            .font(.system(size: 18 * Self.sideScale, weight: .medium))
                            .foregroundStyle(LoginPalette.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 76 * Self.sideScale, alignment: .leading)
                .background(
                    PosterMetrics.shape
                        .fill(Color.white.opacity(0.06))
                )
            }
        }
    }

    private var outlineRows: [(symbol: String, title: String, detail: String)] {
        var rows: [(symbol: String, title: String, detail: String)] = [
            ("waveform", AppLanguage.string("detail.languages", default: "Languages"), AppLanguage.string("player.audio", default: "Audio") + " · " + AppLanguage.string("player.subtitles", default: "Subtitles"))
        ]
        rows.append(("paintpalette", "Look and feel", "Accent color · Backgrounds"))
        rows.append(("eye.slash", "While you watch", "Spoilers · Skipping · Next episode"))
        rows.append(("captions.bubble", "Subtitle sources", "Subvault · OpenSubtitles · SubDL · SubSource"))
        if !session.lacksJellyfinOnlyFeatures {
            rows.append(("bell", AppLanguage.string("settings.zelefin_section", default: "Zelefin"), AppLanguage.string("connect.tv_plugin_row", default: "Notifications plugin")))
        }
        if !session.isEveyServer {
            rows.append(("plus.circle", AppLanguage.string("ui.requests", default: "Requests"), "Seerr · Ombi"))
        }
        return rows
    }
}

extension FirstRunSetupView {
    /// Same rule as the sign-in screen.
    private var usesTwoColumns: Bool {
        UIDevice.current.userInterfaceIdiom != .phone
            && horizontalSizeClass == .regular
            && (ProcessInfo.processInfo.isMacCatalystApp || isLandscape)
    }

    private var wideSetup: some View {
        HStack(alignment: .center, spacing: 36) {
            sideIntro
                .frame(maxWidth: 400, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Rectangle()
                .fill(LoginPalette.divider)
                .frame(width: 1, height: 420)
            VStack(spacing: 22) {
                // As tall as the choices, so the buttons sit right under them, and scrolls once they don't fit.
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        stepContent
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wideContentHeight = $0 }
                }
                .id(step)
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .frame(maxHeight: max(wideContentHeight, 1))
                wideActions
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(maxHeight: .infinity)
    }

    private var wideActions: some View {
        HStack(spacing: 12) {
            if stepIndex > 0 {
                SettingsSecondaryButton(title: AppLanguage.string("connect.back_caps", default: "BACK"), prominent: true, knob: "arrow.left") {
                    stepIndex -= 1
                }
                .frame(width: 140)
            }
            Spacer(minLength: 0)
            if !isLastStep {
                SettingsSecondaryButton(title: AppLanguage.string("ui.skip", default: "SKIP"), prominent: true) {
                    advance()
                }
                .frame(width: 140)
            }
            SettingsPrimaryButton(
                title: isLastStep
                    ? AppLanguage.string("connect.finish_setup", default: "Finish Setup")
                    : AppLanguage.string("common.continue", default: "Continue"),
                prominent: true
            ) {
                if isLastStep { finish() } else { advance() }
            }
            .frame(width: 190)
        }
    }
}

#if os(tvOS)
extension FirstRunSetupView {
    /// The color under focus, or the saved one, so moving over a color shows it before it's picked.
    private var tvShownAccent: AccentPreset {
        if case .accent(let id) = tvFocus {
            return AccentPreferences.preset(id: id, customHex: customAccentHex)
        }
        return AccentPreferences.preset(id: accentPresetId, customHex: customAccentHex)
    }

    private var tvSetup: some View {
        ZStack {
            setupBackground
            HStack(alignment: .center, spacing: 48) {
                sideIntro
                    .frame(maxWidth: 480, maxHeight: .infinity, alignment: .leading)
                Rectangle()
                    .fill(LoginPalette.divider)
                    .frame(width: 1, height: 520)
                tvPanel
                    .frame(maxWidth: 760, maxHeight: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 64)
            .padding(.vertical, 36)
            .disabled(tvPicking != nil || openSource != nil)

            if let tvPicking {
                tvLanguageGrid(tvPicking)
            }
            if let openSource {
                tvSourceForm(openSource)
            }
        }
        .preferredColorScheme(.dark)
        .tint(tvShownAccent.color)
        .zelefinAccentTint()
        .interactiveDismissDisabled()
        // Menu goes back a page; only the first page closes setup.
        .onExitCommand {
            if stepIndex > 0 { stepIndex -= 1 } else { session.completeFirstRunSetup() }
        }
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
            .audioRow
        case .subtitles:
            .source(.subvault)
        case .look:
            .accent(accentPresetId)
        case .watching:
            .option("spoilers")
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
            welcomeOutline
        case .languages:
            tvLanguageColumns
        case .subtitles:
            tvSourceRows
        case .look:
            tvLook
        case .watching:
            tvOptionRows(watchingOptions)
        case .seerr:
            tvRequestForm
        case .plugin:
            tvPluginCard
        }
    }

    private var tvAccents: [AccentPreset] {
        [AccentPreferences.preset(id: AccentPreferences.artworkId)] + AccentPreferences.presets
    }

    /// The color under focus, so each one can be told apart before it is picked.
    private var tvAccentName: String {
        if case .accent(let id) = tvFocus { return AccentPreferences.preset(id: id).name }
        return AccentPreferences.preset(id: accentPresetId, customHex: customAccentHex).name
    }

    private var tvLook: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(tvAccentName)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(LoginPalette.primaryText)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 7), spacing: 14) {
                ForEach(tvAccents) { preset in
                    let selected = accentPresetId == preset.id
                    Button {
                        accentPresetId = preset.id
                    } label: {
                        Circle()
                            .fill(preset.color)
                            .frame(width: 58, height: 58)
                            .overlay {
                                if preset.id == AccentPreferences.artworkId || selected {
                                    Image(systemName: selected ? "checkmark" : "photo")
                                        .font(.system(size: 22, weight: .bold))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.4), radius: 2)
                                }
                            }
                            .padding(8)
                            .modifier(TVLoginFocus(cornerRadius: 37))
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focusEffectDisabled()
                    .focused($tvFocus, equals: .accent(preset.id))
                    .accessibilityLabel(preset.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .focusSection()
            tvOptionRows(backgroundOptions)
        }
    }

    private func tvOptionRows(_ options: [SetupOption]) -> some View {
        VStack(spacing: 14) {
            ForEach(options) { option in
                tvSetupRow(
                    symbol: option.symbol, title: option.title, detail: option.detail,
                    value: option.isOn.wrappedValue ? "On" : "Off", isOn: option.isOn.wrappedValue,
                    focus: .option(option.id)
                ) {
                    option.isOn.wrappedValue.toggle()
                }
            }
        }
        .focusSection()
    }

    private var tvSourceRows: some View {
        VStack(spacing: 14) {
            ForEach(Self.subtitleSources) { source in
                tvSetupRow(
                    symbol: source == .subvault ? "captions.bubble" : "key", title: source.title, detail: sourceHelp(source),
                    value: sourceStatus(source), isOn: isSourceOn(source), focus: .source(source)
                ) {
                    if source == .subvault {
                        setSubvault(!subvaultOn)
                    } else if !isSourceOn(source) {
                        openSignIn(source)
                    }
                }
            }
        }
        .focusSection()
    }

    private func tvSetupRow(
        symbol: String,
        title: String,
        detail: String,
        value: String,
        isOn: Bool,
        focus: TVSetupFocus,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(LoginPalette.primaryText)
                    Text(detail)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(LoginPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 12)
                Text(value)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(LoginPalette.captionText))
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(PosterMetrics.shape.fill(Color.white.opacity(0.08)))
            .modifier(TVLoginFocus())
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .focused($tvFocus, equals: focus)
    }

    /// Rows only take focus once the page under an overlay is enabled again.
    private func focusSoon(_ target: TVSetupFocus) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            tvFocus = target
        }
    }

    private func tvSourceForm(_ source: SubtitleProvider) -> some View {
        ZStack {
            setupBackground
            VStack(alignment: .leading, spacing: 18) {
                Text(source.title)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(LoginPalette.primaryText)
                Text(sourceHelp(source))
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                if source == .openSubtitles {
                    tvSetupField(
                        label: AppLanguage.string("connect.username_caps", default: "USERNAME"),
                        systemImage: "person.fill",
                        text: subtitleUser,
                        placeholder: "OpenSubtitles username",
                        focus: .username
                    ) {
                        TVLoginTextInput(
                            text: $subtitleUser,
                            placeholder: "OpenSubtitles username",
                            contentType: .username,
                            submit: .next,
                            onSubmit: { tvFocus = .password }
                        )
                    }
                    tvSetupField(
                        label: AppLanguage.string("connect.password_caps", default: "PASSWORD"),
                        systemImage: "lock.fill",
                        text: subtitlePassword,
                        placeholder: AppLanguage.string("connect.password", default: "Password"),
                        secure: true,
                        focus: .password
                    ) {
                        TVLoginTextInput(
                            text: $subtitlePassword,
                            placeholder: AppLanguage.string("connect.password", default: "Password"),
                            isSecure: true,
                            contentType: .password,
                            submit: needsSubtitleKey ? .next : .go,
                            onSubmit: {
                                if needsSubtitleKey { tvFocus = .apiKey } else { tvSubmitSource(source) }
                            }
                        )
                    }
                }
                if source != .openSubtitles || needsSubtitleKey {
                    tvSetupField(
                        label: "API KEY",
                        systemImage: "key.fill",
                        text: subtitleKey,
                        placeholder: "\(source.title) API key",
                        secure: true,
                        focus: .apiKey
                    ) {
                        TVLoginTextInput(
                            text: $subtitleKey,
                            placeholder: "\(source.title) API key",
                            isSecure: true,
                            submit: .go,
                            onSubmit: { tvSubmitSource(source) }
                        )
                    }
                }
                if let subtitleStatus {
                    Text(subtitleStatus)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(LoginPalette.failure)
                }
                HStack(spacing: 16) {
                    tvButton(AppLanguage.string("common.cancel", default: "Cancel"), focus: .back) { closeSource(source) }
                        .frame(width: 220)
                    tvButton(
                        source == .openSubtitles ? AppLanguage.string("connect.sign_in", default: "Sign In") : "Save Key",
                        focus: .signIn,
                        prominent: true,
                        busy: isSigningInToSubtitles,
                        enabled: source == .openSubtitles ? canSignInToSubtitles : canSaveSourceKey
                    ) {
                        tvSubmitSource(source)
                    }
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: 820)
        }
        .focusSection()
        .onAppear { tvFocus = source == .openSubtitles ? .username : .apiKey }
        .onExitCommand { closeSource(source) }
    }

    private func tvSubmitSource(_ source: SubtitleProvider) {
        guard !isSigningInToSubtitles else { return }
        Task {
            if source == .openSubtitles {
                if canSignInToSubtitles { await signInToSubtitles() }
            } else {
                await saveSourceKey(source)
            }
        }
    }

    /// One row each, so Skip and Continue are a press or two below; the long list opens on its own.
    private var tvLanguageColumns: some View {
        VStack(spacing: 14) {
            tvLanguageRow(
                title: AppLanguage.string("player.audio", default: "Audio"),
                systemImage: "waveform",
                value: PlaybackLanguage.displayName(for: audioCode),
                focus: .audioRow,
                kind: .audio
            )
            tvLanguageRow(
                title: AppLanguage.string("player.subtitles", default: "Subtitles"),
                systemImage: "captions.bubble",
                value: PlaybackLanguage.displayName(for: subtitleCode),
                focus: .subtitleRow,
                kind: .subtitles
            )
        }
        .focusSection()
    }

    private func tvLanguageRow(
        title: String,
        systemImage: String,
        value: String,
        focus: TVSetupFocus,
        kind: TVLanguageKind
    ) -> some View {
        Button {
            tvPicking = kind
        } label: {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 36)
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(LoginPalette.primaryText)
                Spacer(minLength: 12)
                Text(value)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(LoginPalette.captionText)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(PosterMetrics.shape.fill(Color.white.opacity(0.08)))
            .modifier(TVLoginFocus())
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .focused($tvFocus, equals: focus)
    }

    private func tvLanguageGrid(_ kind: TVLanguageKind) -> some View {
        let codes = kind == .audio ? audioChoices : subtitleChoices
        let selection = kind == .audio ? audioCode : subtitleCode
        return ZStack {
            setupBackground
            VStack(spacing: 28) {
                Text(kind == .audio
                    ? AppLanguage.string("player.audio", default: "Audio")
                    : AppLanguage.string("player.subtitles", default: "Subtitles"))
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(LoginPalette.primaryText)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 5), spacing: 18) {
                        ForEach(codes, id: \.self) { code in
                            Button {
                                if kind == .audio { audioCode = code } else { subtitleCode = code }
                                closeLanguageGrid(kind)
                            } label: {
                                HStack(spacing: 10) {
                                    Text(PlaybackLanguage.displayName(for: code))
                                        .font(.system(size: 22, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    if selection == code {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 18, weight: .bold))
                                    }
                                }
                                .foregroundStyle(LoginPalette.primaryText)
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, minHeight: 66)
                                .background(PosterMetrics.thumbShape.fill(Color.white.opacity(selection == code ? 0.2 : 0.07)))
                                .modifier(TVLoginFocus(cornerRadius: PosterMetrics.thumbCornerRadius))
                            }
                            .buttonStyle(TVPlainButtonStyle())
                            .focusEffectDisabled()
                            .focused($tvFocus, equals: .language(code))
                        }
                    }
                    .padding(24)
                }
            }
            .padding(.horizontal, 80)
            .padding(.top, 48)
        }
        .focusSection()
        .onAppear { tvFocus = .language(selection) }
        .onExitCommand { closeLanguageGrid(kind) }
    }

    private func closeLanguageGrid(_ kind: TVLanguageKind) {
        tvPicking = nil
        focusSoon(kind == .audio ? .audioRow : .subtitleRow)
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
                    ForEach(RequestService.selectable) { service in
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
                                    PosterMetrics.shape
                                        .fill(Color.white.opacity(selected ? 0.16 : 0.06))
                                )
                                .overlay(
                                    PosterMetrics.shape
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
                        .foregroundStyle(tvFocus == focus ? Color.black.opacity(0.6) : LoginPalette.iconTint)
                        .frame(width: 22, height: 22)
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 22, weight: .semibold))
                            // A selected field turns white on Apple TV.
                            .foregroundStyle(tvFocus == focus ? Color.black.opacity(0.5) : LoginPalette.primaryText.opacity(0.45))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .allowsHitTesting(false)
            }
            .frame(height: 58)
            .clipShape(PosterMetrics.shape)
            .background(
                PosterMetrics.shape
                    .fill(Color.white.opacity(tvFocus == focus ? 0.14 : 0.08))
            )
            .overlay(
                PosterMetrics.shape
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
        // Coming down from the choices lands on Continue, not on whichever button is closest.
        .focusSection()
        .defaultFocus($tvFocus, .next, priority: .userInitiated)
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
            .modifier(LoginPill(prominent: prominent, knob: focus == .back ? "arrow.left" : "arrow.up.right"))
            .modifier(TVLoginFocus(cornerRadius: 100))
            .opacity(enabled ? 1 : 0.42)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .disabled(!enabled || busy)
        .focused($tvFocus, equals: focus)
    }
}
#endif
