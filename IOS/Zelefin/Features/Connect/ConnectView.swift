import SwiftUI

/// Sign-in canvas for a Jellyfin server, or a Silo server through its Jellyfin-compatible API.
struct ConnectView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("zelefin.last-server") private var storedAddress = ""
    @AppStorage("zelefin.last-username") private var storedUsername = ""
    @AppStorage("zelefin.last-server-type") private var serverTypeRaw = SignInServerType.jellyfin.rawValue
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @FocusState private var focusedField: ConnectField?
    @State private var gatewayClientID = AccessGateway.clientID
    @State private var gatewayClientSecret = AccessGateway.clientSecret
    @State private var isSigningIn = false
    @State private var isCheckingConnection = false
    @State private var signInError: String?
    @State private var testMessage: String?
    @State private var testDidSucceed = false
    @State private var showsPasswordHelp = false
    @State private var showsAccessGateway = false
    @State private var quickConnectCode: String?
    @State private var isStartingQuickConnect = false
    @State private var quickConnectTask: Task<Void, Never>?
    @State private var quickConnectGeneration = 0
    // Used by the two-column sign-in on Apple TV, iPad, and Mac.
    @State private var prefersPassword = false
    @State private var quickConnectAttempt = 0
    @State private var isLandscape = false
    @State private var loginDisclaimer: String?
    @State private var splashscreenURL: URL?
    @State private var isPickingProfile = false

    var body: some View {
        ZStack {
            ConnectSignInBackdrop(
                splashURL: session.pendingSiloSignIn == nil ? splashscreenURL : nil,
                isRegularWidth: horizontalSizeClass == .regular
            )
            .equatable()

            if let pending = session.pendingSiloSignIn {
                SiloWhoIsWatchingView(
                    profiles: pending.profiles,
                    footerTitle: "Use a different account",
                    isBusy: isPickingProfile,
                    errorMessage: signInError,
                    notice: pending.addressWarning,
                    onSelect: { profile, pin in
                        await selectProfile(profile, pin: pin)
                    },
                    onFooter: {
                        signInError = nil
                        session.cancelSiloProfilePick()
                    }
                )
            } else if session.pendingEveySignIn != nil {
                SiloWhoIsWatchingView(
                    profiles: session.pendingEveyProfiles,
                    footerTitle: "Use a different account",
                    isBusy: isPickingProfile,
                    errorMessage: signInError,
                    onSelect: { profile, pin in
                        await selectProfile(profile, pin: pin)
                    },
                    onFooter: {
                        signInError = nil
                        session.cancelSiloProfilePick()
                    }
                )
            } else {
                #if os(tvOS)
                tvSignIn
                #else
                if usesTwoColumns {
                    wideSignIn
                } else {
                    signInScroll
                }
                #endif
            }
        }
        .tint(LoginPalette.periwinkle)
        // The whole screen, keyboard included, so typing in portrait doesn't read as landscape.
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size, initial: true) { _, size in
                    isLandscape = size.width > size.height
                }
            }
            .ignoresSafeArea()
        }
        .onAppear {
            if address.isEmpty { address = storedAddress }
            if username.isEmpty { username = storedUsername }
            #if os(tvOS)
            if focusedField == nil {
                focusedField = storedAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .server : .usePassword
            }
            #endif
        }
        .onDisappear {
            persistCredentials()
            cancelQuickConnect()
        }
        .onChange(of: serverTypeRaw) { _, _ in
            #if os(tvOS)
            if serverType == .silo {
                cancelQuickConnect()
                if focusedField == .usePassword || focusedField == .useQuickConnect || focusedField == .retryQuickConnect {
                    focusedField = .username
                }
            }
            #else
            if serverType != .jellyfin, serverType != .evey {
                cancelQuickConnect()
            }
            #endif
            signInError = nil
            testMessage = nil
        }
        .task(id: address) { await loadBranding() }
        .alert(AppLanguage.string("ui.password_help", default: "Password help"), isPresented: $showsPasswordHelp) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(AppLanguage.string("connect.reset_password_help", default: "Reset your password on the server, or ask the person who runs it."))
        }
    }

    private var signInScroll: some View {
        ScrollView(showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                brandBlock
                    .padding(.top, horizontalSizeClass == .regular ? 56 : 28)
                    .padding(.bottom, 32)

                credentialsCard
                    .padding(.bottom, 22)

                if let disclaimer = loginDisclaimer, !disclaimer.isEmpty {
                    Text(disclaimer)
                        .font(.footnote)
                        .foregroundStyle(LoginPalette.secondaryText)
                        .padding(.bottom, 18)
                }

                if serverType == .silo {
                    Text(AppLanguage.string("connect.silo_help", default: "Enter Silo's address and your Silo sign-in, then pick who's watching."))
                        .font(.footnote)
                        .foregroundStyle(LoginPalette.captionText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 18)
                }

                statusText

                VStack(spacing: 12) {
                    signInButton
                    testConnectionButton
                }

                if serverType == .jellyfin || serverType == .evey {
                    if isUsingQuickConnect {
                        quickConnectPanel
                            .padding(.top, 22)
                    } else {
                        quickConnectButton
                            .padding(.top, 16)
                    }
                }

                if ReviewDemo.isEnabled {
                    reviewDemoButton
                        .padding(.top, 12)
                }
            }
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 26)
            .padding(.bottom, 44)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
    }

    /// iPhone shows the logo alone; iPad, Mac and Apple TV keep the name beside or under it.
    private var showsBrandName: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        UIDevice.current.userInterfaceIdiom != .phone
        #else
        true
        #endif
    }

    private var brandBlock: some View {
        VStack(spacing: 22) {
            VStack(spacing: 14) {
                ConnectBrandMark(size: horizontalSizeClass == .regular ? 196 : 168)
                if showsBrandName {
                    Text(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(LoginPalette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))

            ConnectBackendPicker(
                selection: serverTypeBinding,
                tileSize: horizontalSizeClass == .regular ? 96 : 86
            )
        }
        .frame(maxWidth: .infinity)
    }

    private var serverType: SignInServerType {
        SignInServerType(rawValue: serverTypeRaw) ?? .jellyfin
    }

    private var serverTypeBinding: Binding<SignInServerType> {
        Binding(get: { serverType }, set: { serverTypeRaw = $0.rawValue })
    }

    private var credentialsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            serverField

            cardDivider

            usernameField

            cardDivider

            passwordRow

            accessGatewaySection
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .modifier(LoginCardBackground())
        .onChange(of: gatewayClientID) { _, value in
            AccessGateway.clientID = value
        }
        .onChange(of: gatewayClientSecret) { _, value in
            AccessGateway.clientSecret = value
        }
    }

    private var serverField: some View {
        labeledField(label: "SERVER URL", systemImage: "link") {
            TextField(
                "",
                text: $address,
                prompt: Text(verbatim: "https://media.example.com")
                    .foregroundStyle(Color.white.opacity(0.55))
            )
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.next)
            .focused($focusedField, equals: .server)
            .onSubmit { focusedField = .username }
            .accessibilityLabel(AppLanguage.string("connect.server_url", default: "Server URL"))
        }
    }

    private var usernameField: some View {
        labeledField(
            label: serverType == .silo ? "USERNAME OR EMAIL" : "USERNAME",
            systemImage: "person.fill"
        ) {
            TextField(
                "",
                text: $username,
                prompt: Text(serverType == .silo ? "username or you@example.com" : "username")
                    .foregroundStyle(Color.white.opacity(0.55))
            )
            .font(.body.weight(.semibold))
            .foregroundStyle(LoginPalette.fieldValue)
            .textContentType(.username)
            .keyboardType(serverType == .silo ? .emailAddress : .default)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.next)
            .focused($focusedField, equals: .username)
            .onSubmit { focusedField = .password }
            .accessibilityLabel(serverType == .silo ? AppLanguage.string("connect.username_or_email", default: "Username or email") : AppLanguage.string("connect.username", default: "Username"))
        }
    }

    @ViewBuilder
    private var accessGatewaySection: some View {
        #if os(tvOS)
        Button {
            showsAccessGateway.toggle()
        } label: {
            HStack {
                Text("Advanced: access gateway")
                Spacer()
                Image(systemName: showsAccessGateway ? "chevron.up" : "chevron.down")
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .modifier(TVLoginFocus())
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .focused($focusedField, equals: .gatewayToggle)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(LoginPalette.captionText)
        .padding(.top, 8)
        if showsAccessGateway {
            accessGatewayFields
        }
        #else
        DisclosureGroup("Advanced: access gateway") {
            accessGatewayFields
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(LoginPalette.captionText)
        .padding(.top, 8)
        #endif
    }

    @ViewBuilder
    private var accessGatewayFields: some View {
        labeledField(label: "CLIENT ID", systemImage: "key.fill") {
            TextField(AppLanguage.string("connect.client_id", default: "Client ID or token ID"), text: $gatewayClientID)
                .font(.body.weight(.semibold))
                .foregroundStyle(LoginPalette.fieldValue)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .gatewayID)
        }

        cardDivider

        labeledField(label: "CLIENT SECRET", systemImage: "lock.square.fill") {
            SecureField(AppLanguage.string("connect.client_secret", default: "Client secret or access token"), text: $gatewayClientSecret)
                .font(.body.weight(.semibold))
                .foregroundStyle(LoginPalette.fieldValue)
                .textContentType(.password)
                .focused($focusedField, equals: .gatewaySecret)
        }

        Text(AppLanguage.string("connect.gateway_needed", default: "Needed when Jellyfin sits behind Cloudflare Zero Trust or Pangolin."))
            .font(.caption)
            .foregroundStyle(LoginPalette.captionText)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    private var passwordRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppLanguage.string("connect.password_caps", default: "PASSWORD"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LoginPalette.captionText)
                    .tracking(0.6)
                Spacer(minLength: 8)
                Button {
                    showsPasswordHelp = true
                } label: {
                    Text(AppLanguage.string("connect.forgot", default: "FORGOT"))
                        .font(.caption.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(LoginPalette.periwinkle)
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 15, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(LoginPalette.iconTint)
                    .frame(width: 22, alignment: .center)

                SecureField(AppLanguage.string("connect.password", default: "Password"), text: $password)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(LoginPalette.fieldValue)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .focused($focusedField, equals: .password)
                    .onSubmit {
                        guard canSubmit, !isBusy else { return }
                        Task { await connect() }
                    }

                Spacer(minLength: 0)
            }

            Rectangle()
                .fill(LoginPalette.divider)
                .frame(height: 1)
        }
        .padding(.vertical, 12)
    }

    private var cardDivider: some View {
        Divider()
            .background(LoginPalette.divider)
            .padding(.leading, 36)
    }

    private func labeledField<Content: View>(
        label: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(LoginPalette.captionText)
                .tracking(0.6)

            HStack(alignment: .center, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(LoginPalette.iconTint)
                    .frame(width: 22, alignment: .center)

                content()
                    .font(.body.weight(.semibold))
            }
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var statusText: some View {
        if let signInError {
            Text(signInError)
                .font(.footnote.weight(.medium))
                .foregroundStyle(LoginPalette.failure)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
        } else if let testMessage {
            Text(testMessage)
                .font(.footnote.weight(.medium))
                .foregroundStyle(testDidSucceed ? LoginPalette.success : LoginPalette.failure)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
        }
    }

    private var signInButton: some View {
        let signingIn = isSigningIn
        return Button {
            Task { await connect() }
        } label: {
            HStack(spacing: 8) {
                if signingIn {
                    ProgressView()
                        .controlSize(.small)
                        .tint(LoginPalette.actionLabel)
                }
                Text(signingIn ? AppLanguage.string("ui.signing_in", default: "SIGNING IN…") : AppLanguage.string("ui.sign_in", default: "SIGN IN"))
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
            }
            .modifier(LoginActionButtonStyle())
        }
        .buttonStyle(LoginPressStyle())
        .disabled(!canSubmit || isBusy)
        .opacity((!canSubmit || isBusy) ? 0.42 : 1)
        .accessibilityLabel(String(format: AppLanguage.string("connect.sign_in_with", default: "Sign in with %@"), serverType.title))
    }

    private var testConnectionButton: some View {
        Button {
            Task { await checkConnection() }
        } label: {
            HStack(spacing: 8) {
                if isCheckingConnection {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text(isCheckingConnection ? AppLanguage.string("ui.testing", default: "TESTING…") : AppLanguage.string("ui.test_connection", default: "TEST CONNECTION"))
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
            }
            .modifier(LoginSecondaryButtonStyle())
        }
        .buttonStyle(LoginPressStyle())
        .disabled(trimmedAddress.isEmpty || isTestBlocked)
        .opacity((trimmedAddress.isEmpty || isTestBlocked) ? 0.42 : 1)
        .accessibilityLabel(AppLanguage.string("connect.test_connection", default: "Test server connection"))
    }

    private var isTestBlocked: Bool {
        #if !os(tvOS)
        if usesTwoColumns { return isSigningIn || isCheckingConnection }
        #endif
        return isBusy
    }

    private var quickConnectButton: some View {
        Button {
            startQuickConnect()
        } label: {
            HStack(spacing: 8) {
                if isStartingQuickConnect, quickConnectCode == nil {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text(isStartingQuickConnect ? AppLanguage.string("ui.starting", default: "STARTING…") : "\(serverType.title.uppercased()) QUICK CONNECT")
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
            }
            .modifier(LoginSecondaryButtonStyle())
        }
        .buttonStyle(LoginPressStyle())
        .disabled(trimmedAddress.isEmpty || isBusy)
        .opacity((trimmedAddress.isEmpty || isBusy && !isUsingQuickConnect) ? 0.42 : 1)
        .accessibilityLabel(AppLanguage.string("connect.jellyfin_qc", default: "Jellyfin Quick Connect"))
    }

    private var reviewDemoButton: some View {
        Button {
            session.connectReviewDemo()
        } label: {
            Text(AppLanguage.string("connect.try_demo_caps", default: "TRY REVIEW DEMO"))
                .font(.caption.weight(.bold))
                .tracking(0.9)
                .modifier(LoginSecondaryButtonStyle())
        }
        .buttonStyle(LoginPressStyle())
        .disabled(isTestBlocked)
        .opacity(isTestBlocked ? 0.42 : 1)
        .accessibilityLabel(AppLanguage.string("connect.try_demo", default: "Try Review Demo"))
        .accessibilityHint("Opens a sample library for App Review. No server required.")
    }

    private var quickConnectPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(AppLanguage.string("connect.quick_connect_caps", default: "QUICK CONNECT"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(LoginPalette.captionText)
                .tracking(0.6)

            if let quickConnectCode {
                Text(quickConnectCode)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .tracking(serverType == .evey ? 6 : 0)
                    .foregroundStyle(LoginPalette.primaryText)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityLabel(String(format: AppLanguage.string("connect.qc_code_a11y", default: "Quick Connect code %@"), quickConnectCode))
            } else {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }

            Text(serverType == .evey ? "Open Evey on another signed-in device and enter this code under Quick Connect." : AppLanguage.string("connect.quick_connect_help", default: "Open Jellyfin on another signed-in device and enter this code under Quick Connect."))
                .font(.subheadline)
                .foregroundStyle(LoginPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                Text(AppLanguage.string("connect.waiting_approval", default: "Waiting for approval…"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(LoginPalette.captionText)
            }

            Button(AppLanguage.string("common.cancel", default: "Cancel")) {
                cancelQuickConnect()
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(LoginPalette.periwinkle)
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LoginCardBackground())
    }

    private var trimmedAddress: String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        !trimmedAddress.isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isUsingQuickConnect: Bool {
        isStartingQuickConnect || quickConnectCode != nil
    }

    private var isBusy: Bool {
        isSigningIn || isCheckingConnection || isUsingQuickConnect
    }

    private func persistCredentials() {
        storedAddress = address
        storedUsername = username
    }

    private func connect() async {
        guard !isSigningIn else { return }
        persistCredentials()
        isSigningIn = true
        signInError = nil
        testMessage = nil
        defer { isSigningIn = false }

        do {
            try await session.connect(
                serverAddress: address,
                username: username,
                password: password,
                serverType: serverType
            )
        } catch {
            signInError = ServerReachability.signInMessage(for: error)
        }
    }

    private func selectProfile(_ profile: SiloProfile, pin: String?) async {
        guard !isPickingProfile else { return }
        isPickingProfile = true
        signInError = nil
        defer { isPickingProfile = false }
        do {
            try await session.selectSiloProfile(profile, pin: pin)
        } catch {
            signInError = error.localizedDescription
        }
    }

    private func checkConnection() async {
        guard !isCheckingConnection else { return }
        signInError = nil
        testMessage = nil
        isCheckingConnection = true
        defer { isCheckingConnection = false }

        do {
            let url = try await ServerProbe().resolvedURL(from: address)
            do {
                try await session.ensureServerType(serverType, at: url)
            } catch {
                testMessage = error.localizedDescription
                testDidSucceed = false
                return
            }
            if await SiloAccountClient.isSiloAddress(url) {
                testMessage = "Silo is reachable. Sign in with your Silo account."
                testDidSucceed = true
                return
            }
            if await EveyAPI.isEveyServer(at: url) {
                testMessage = "Evey is reachable."
                testDidSucceed = true
                return
            }
            if let info = try? await EmbyAPI.publicInfo(at: url), info.isEmby {
                testMessage = "Emby is reachable."
                testDidSucceed = true
                return
            }
            let probe = ServerProbe()
            let reachability = await probe.checkReachability(at: url)
            if reachability.isReachable {
                testMessage = await probe.isSiloServer(at: url)
                    ? "Silo is reachable through its Jellyfin-compatible API."
                    : "Jellyfin is reachable."
            } else {
                testMessage = reachability.message
            }
            testDidSucceed = reachability.isReachable
        } catch {
            testMessage = error.localizedDescription
            testDidSucceed = false
        }
    }

    private func startQuickConnect() {
        guard !isUsingQuickConnect, !trimmedAddress.isEmpty else { return }
        persistCredentials()
        let serverAddress = address
        let type = serverType
        quickConnectTask?.cancel()
        quickConnectTask = Task {
            await performQuickConnect(serverAddress: serverAddress, serverType: type)
        }
    }

    /// One Quick Connect attempt. A newer attempt, or cancel, bumps `quickConnectGeneration`
    /// so this one cannot clear the code that replaced it.
    private func performQuickConnect(serverAddress: String, serverType: SignInServerType) async {
        quickConnectGeneration += 1
        let generation = quickConnectGeneration
        isStartingQuickConnect = true
        quickConnectCode = nil
        signInError = nil
        var finished = false
        defer {
            if quickConnectGeneration == generation {
                isStartingQuickConnect = false
                if !finished {
                    quickConnectCode = nil
                }
            }
        }
        do {
            try await session.connectUsingQuickConnect(serverAddress: serverAddress, serverType: serverType) { code in
                guard quickConnectGeneration == generation else { return }
                quickConnectCode = code
            }
            finished = true
        } catch is CancellationError {
            return
        } catch {
            guard quickConnectGeneration == generation, !Task.isCancelled else { return }
            signInError = error.localizedDescription
        }
    }

    private func loadBranding() async {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            loginDisclaimer = nil
            splashscreenURL = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        guard let url = try? await ServerProbe().resolvedURL(from: trimmed), !Task.isCancelled else {
            loginDisclaimer = nil
            splashscreenURL = nil
            return
        }
        let branding = await ServerProbe().branding(at: url)
        loginDisclaimer = branding?.loginDisclaimer.trimmingCharacters(in: .whitespacesAndNewlines)
        if branding?.splashscreenEnabled == true {
            splashscreenURL = ServerURL.resolve(base: url, path: "/Branding/Splashscreen")
        } else {
            splashscreenURL = nil
        }
        if loginDisclaimer?.isEmpty == true {
            loginDisclaimer = nil
        }
    }

    private var quickConnectWatch: String {
        "\(serverTypeRaw)|\(trimmedAddress)|\(prefersPassword)|\(quickConnectAttempt)"
    }

    private func maintainQuickConnect() async {
        guard serverType != .silo, !prefersPassword else { return }
        let serverAddress = trimmedAddress
        guard !serverAddress.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(650))
        guard !Task.isCancelled else { return }
        persistCredentials()
        await performQuickConnect(serverAddress: serverAddress, serverType: serverType)
    }

    private func cancelQuickConnect() {
        quickConnectGeneration += 1
        quickConnectTask?.cancel()
        quickConnectTask = nil
        isStartingQuickConnect = false
        quickConnectCode = nil
    }
}

#if !os(tvOS)
/// iPad in landscape, and Mac, lay sign-in out like Apple TV: the server on the left, Quick Connect
/// or a password on the right. Phones, iPad in portrait, and narrow windows keep the single column.
extension ConnectView {
    private var usesTwoColumns: Bool {
        UIDevice.current.userInterfaceIdiom != .phone
            && horizontalSizeClass == .regular
            && (ProcessInfo.processInfo.isMacCatalystApp || isLandscape)
    }

    /// Silo and Emby have no Quick Connect here.
    private var offersQuickConnect: Bool {
        serverType == .jellyfin || serverType == .evey
    }

    private var wideSignIn: some View {
        GeometryReader { geometry in
            ScrollView(showsIndicators: false) {
                HStack(alignment: .center, spacing: 36) {
                    wideLeadingColumn
                        .frame(maxWidth: 460)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Rectangle()
                        .fill(LoginPalette.divider)
                        .frame(width: 1, height: 420)
                    wideTrailingColumn
                        .frame(maxWidth: 500)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 40)
                .frame(minHeight: geometry.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .task(id: quickConnectWatch) {
            if offersQuickConnect { await maintainQuickConnect() }
        }
    }

    private var wideLeadingColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ConnectBrandMark(size: 76)
                Text(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(LoginPalette.primaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))

            ConnectBackendPicker(selection: serverTypeBinding, tileSize: 72, pinsLeading: true)

            VStack(alignment: .leading, spacing: 0) {
                serverField
                accessGatewaySection
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .modifier(LoginCardBackground())
            .onChange(of: gatewayClientID) { _, value in AccessGateway.clientID = value }
            .onChange(of: gatewayClientSecret) { _, value in AccessGateway.clientSecret = value }

            if let disclaimer = loginDisclaimer, !disclaimer.isEmpty {
                Text(disclaimer)
                    .font(.footnote)
                    .foregroundStyle(LoginPalette.secondaryText)
            }

            testConnectionButton

            if let testMessage {
                Text(testMessage)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(testDidSucceed ? LoginPalette.success : LoginPalette.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if ReviewDemo.isEnabled {
                reviewDemoButton
            }
        }
    }

    @ViewBuilder
    private var wideTrailingColumn: some View {
        if offersQuickConnect, !prefersPassword {
            wideQuickConnectCard
        } else {
            widePasswordCard
        }
    }

    private var wideQuickConnectCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardTitle(AppLanguage.format("connect.tv_qc_title", default: "%@ Quick Connect", serverType.title))

            if trimmedAddress.isEmpty {
                Text(AppLanguage.string("connect.enter_server_for_code", default: "Enter the server address to get a Quick Connect code."))
                    .font(.title3.weight(.medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            } else if let message = signInError, quickConnectCode == nil, !isStartingQuickConnect {
                Text(message)
                    .font(.body.weight(.medium))
                    .foregroundStyle(LoginPalette.failure)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                cardLink(AppLanguage.string("connect.try_again", default: "Try again")) {
                    signInError = nil
                    quickConnectAttempt += 1
                }
            } else {
                wideCodeDigits
                if quickConnectCode != nil {
                    Text(AppLanguage.format(
                        "connect.tv_quick_connect_help",
                        default: "On a signed-in %@ device, open Quick Connect and enter this code.",
                        serverType.title
                    ))
                    .font(.body.weight(.medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                        Text(AppLanguage.string("connect.waiting_approval", default: "Waiting for approval…"))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(LoginPalette.captionText)
                    }
                } else {
                    Text(AppLanguage.string("connect.getting_code", default: "Getting a Quick Connect code…"))
                        .font(.body.weight(.medium))
                        .foregroundStyle(LoginPalette.secondaryText)
                }
            }

            modeButton(AppLanguage.string("connect.use_password", default: "Use username and password")) {
                signInError = nil
                prefersPassword = true
                focusedField = .username
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LoginCardBackground())
    }

    private var wideCodeDigits: some View {
        // The code arrives grouped ("123 456"); the gap is drawn below.
        let digits = Array((quickConnectCode ?? "").filter { $0.isNumber || $0.isLetter })
        let shown = digits.isEmpty ? Array(repeating: Character("•"), count: 6) : digits
        return HStack(spacing: 8) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, digit in
                Text(String(digit))
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(LoginPalette.primaryText.opacity(digits.isEmpty ? 0 : 1))
                    .frame(maxWidth: 56)
                    .frame(height: 72)
                    .background(PosterMetrics.thumbShape.fill(Color.white.opacity(digits.isEmpty ? 0.06 : 0.12)))
                    .padding(.trailing, index == shown.count / 2 - 1 ? 10 : 0)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            quickConnectCode.map {
                String(format: AppLanguage.string("connect.qc_code_a11y", default: "Quick Connect code %@"), $0)
            } ?? AppLanguage.string("connect.getting_code", default: "Getting a Quick Connect code…")
        )
    }

    private var widePasswordCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle(
                serverType == .silo
                    ? AppLanguage.string("connect.silo_account", default: "Silo account")
                    : AppLanguage.string("connect.username_and_password", default: "Username and password")
            )

            if serverType == .silo {
                Text(AppLanguage.string("connect.silo_help", default: "Enter Silo's address and your Silo sign-in, then pick who's watching."))
                    .font(.footnote)
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 0) {
                usernameField
                cardDivider
                passwordRow
            }

            if let signInError {
                Text(signInError)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(LoginPalette.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }

            signInButton

            if offersQuickConnect {
                modeButton(AppLanguage.string("connect.use_quick_connect", default: "Use Quick Connect")) {
                    signInError = nil
                    prefersPassword = false
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LoginCardBackground())
    }

    private func cardTitle(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.bold))
            .tracking(1.4)
            .foregroundStyle(LoginPalette.captionText)
    }

    private func cardLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.footnote.weight(.bold))
            .foregroundStyle(LoginPalette.periwinkle)
            .buttonStyle(.plain)
    }

    private func modeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .tracking(0.9)
                .modifier(LoginSecondaryButtonStyle())
        }
        .buttonStyle(LoginPressStyle())
        .disabled(isSigningIn)
    }
}
#endif

private enum ConnectField: Hashable {
    case server, username, password, gatewayID, gatewaySecret
    #if os(tvOS)
    case signIn, testConnection, usePassword, useQuickConnect, gatewayToggle, retryQuickConnect
    #endif
}

private struct ConnectSignInBackdrop: View, Equatable {
    let splashURL: URL?
    let isRegularWidth: Bool

    var body: some View {
        ZStack {
            LoginPalette.canvas
            if let splashURL {
                PosterImage(
                    url: splashURL,
                    aspectRatio: 1,
                    contentMode: .fill,
                    fill: .clear
                )
                .clipped()
                .opacity(0.28)
            }
            LoginCanvasGlow(isRegularWidth: isRegularWidth)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#if os(tvOS)
extension ConnectView {
    /// Two columns inside the 16:9 safe area: server on the left, Quick Connect or a password on the right.
    private var tvSignIn: some View {
        HStack(alignment: .center, spacing: 56) {
            tvLeadingColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .focusSection()
            Rectangle()
                .fill(LoginPalette.divider)
                .frame(width: 1, height: 460)
            tvTrailingColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .focusSection()
        }
        .padding(.horizontal, 12)
        .defaultFocus($focusedField, tvPreferredFocus)
        .onChange(of: prefersPassword) { _, wantsPassword in
            let next: ConnectField = wantsPassword ? .username : .usePassword
            focusedField = next
            Task { @MainActor in
                focusedField = next
            }
        }
        .task(id: quickConnectWatch) { await maintainQuickConnect() }
    }

    private var tvLeadingColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                ConnectBrandMark(size: 84)
                Text(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(LoginPalette.primaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel(AppLanguage.string("settings.zelefin_section", default: "Zelefin"))

            ConnectBackendPicker(selection: serverTypeBinding, tileSize: 76, pinsLeading: true)

            tvServerField

            if let disclaimer = loginDisclaimer, !disclaimer.isEmpty {
                Text(disclaimer)
                    .font(.system(size: 16))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            tvAction(
                isCheckingConnection
                    ? AppLanguage.string("ui.testing", default: "TESTING…")
                    : AppLanguage.string("ui.test_connection", default: "TEST CONNECTION"),
                field: .testConnection,
                busy: isCheckingConnection,
                enabled: !trimmedAddress.isEmpty && !isCheckingConnection && !isSigningIn
            ) {
                Task { await checkConnection() }
            }
            .accessibilityLabel(AppLanguage.string("connect.test_connection", default: "Test server connection"))

            if let testMessage {
                Text(testMessage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(testDidSucceed ? LoginPalette.success : LoginPalette.failure)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            accessGatewaySection

            if ReviewDemo.isEnabled {
                Button {
                    session.connectReviewDemo()
                } label: {
                    Text(AppLanguage.string("connect.try_demo", default: "Try Review Demo"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(LoginPalette.periwinkle)
                        .modifier(TVLoginFocus())
                }
                .buttonStyle(TVPlainButtonStyle())
                .focusEffectDisabled()
                .disabled(isSigningIn)
            }
        }
        .frame(maxWidth: 540, alignment: .leading)
    }

    private var tvTrailingColumn: some View {
        Group {
            if serverType == .silo || prefersPassword {
                tvPasswordCard
            } else {
                tvQuickConnectCard
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
    }

    private var tvQuickConnectCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(AppLanguage.format("connect.tv_qc_title", default: "%@ Quick Connect", serverType.title))
                .font(.system(size: 16, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(LoginPalette.captionText)

            if trimmedAddress.isEmpty {
                Text(AppLanguage.string("connect.enter_server_for_code", default: "Enter the server address to get a Quick Connect code."))
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            } else if let message = signInError, quickConnectCode == nil, !isStartingQuickConnect {
                Text(message)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(LoginPalette.failure)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
                tvAction(
                    AppLanguage.string("connect.try_again", default: "Try again"),
                    field: .retryQuickConnect
                ) {
                    signInError = nil
                    quickConnectAttempt += 1
                }
            } else {
                tvCodeDigits(quickConnectCode)
                    .frame(maxWidth: .infinity)
                if quickConnectCode != nil {
                    Text(AppLanguage.format(
                        "connect.tv_quick_connect_help",
                        default: "On a signed-in %@ device, open Quick Connect and enter this code.",
                        serverType.title
                    ))
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                        Text(AppLanguage.string("connect.waiting_approval", default: "Waiting for approval…"))
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(LoginPalette.captionText)
                    }
                } else {
                    Text(AppLanguage.string("connect.getting_code", default: "Getting a Quick Connect code…"))
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(LoginPalette.secondaryText)
                }
            }

            tvAction(
                AppLanguage.string("connect.use_password", default: "Use username and password"),
                field: .usePassword
            ) {
                prefersPassword = true
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LoginCardBackground())
    }

    private var tvPasswordCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(
                serverType == .silo
                    ? AppLanguage.string("connect.silo_account", default: "Silo account")
                    : AppLanguage.string("connect.username_and_password", default: "Username and password")
            )
            .font(.system(size: 16, weight: .bold))
            .tracking(1.4)
            .foregroundStyle(LoginPalette.captionText)

            if serverType == .silo {
                Text(AppLanguage.string("connect.silo_help", default: "Enter Silo's address and your Silo sign-in, then pick who's watching."))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            tvCredentialField(
                label: serverType == .silo
                    ? AppLanguage.string("connect.username_or_email_caps", default: "USERNAME OR EMAIL")
                    : AppLanguage.string("connect.username_caps", default: "USERNAME"),
                systemImage: "person.fill",
                text: username,
                placeholder: serverType == .silo ? "username or you@example.com" : "username",
                field: .username
            ) {
                TVLoginTextInput(
                    text: $username,
                    placeholder: serverType == .silo ? "username or you@example.com" : "username",
                    keyboard: serverType == .silo ? .emailAddress : .default,
                    contentType: .username,
                    submit: .next,
                    onSubmit: { focusedField = .password }
                )
            }

            tvCredentialField(
                label: AppLanguage.string("connect.password_caps", default: "PASSWORD"),
                systemImage: "lock.fill",
                text: password,
                placeholder: AppLanguage.string("connect.password", default: "Password"),
                secure: true,
                field: .password,
                trailing: {
                    Button {
                        showsPasswordHelp = true
                    } label: {
                        Text(AppLanguage.string("connect.forgot", default: "FORGOT"))
                            .font(.system(size: 14, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(LoginPalette.periwinkle)
                            .modifier(TVLoginFocus())
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focusEffectDisabled()
                }
            ) {
                TVLoginTextInput(
                    text: $password,
                    placeholder: AppLanguage.string("connect.password", default: "Password"),
                    isSecure: true,
                    contentType: .password,
                    submit: .go,
                    onSubmit: {
                        guard canSubmit, !isSigningIn else { return }
                        Task { await connect() }
                    }
                )
            }

            if let signInError {
                Text(signInError)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(LoginPalette.failure)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            tvAction(
                isSigningIn
                    ? AppLanguage.string("ui.signing_in", default: "SIGNING IN…")
                    : AppLanguage.string("ui.sign_in", default: "SIGN IN"),
                field: .signIn,
                prominent: true,
                busy: isSigningIn,
                enabled: canSubmit && !isSigningIn
            ) {
                Task { await connect() }
            }
            .accessibilityLabel(String(format: AppLanguage.string("connect.sign_in_with", default: "Sign in with %@"), serverType.title))

            if serverType != .silo {
                tvAction(
                    AppLanguage.string("connect.use_quick_connect", default: "Use Quick Connect"),
                    field: .useQuickConnect,
                    enabled: !isSigningIn
                ) {
                    prefersPassword = false
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LoginCardBackground())
    }

    private var tvServerField: some View {
        tvCredentialField(
            label: AppLanguage.string("connect.server_url_caps", default: "SERVER URL"),
            systemImage: "link",
            text: address,
            placeholder: "https://media.example.com",
            field: .server
        ) {
            TVLoginTextInput(
                text: $address,
                placeholder: "https://media.example.com",
                keyboard: .URL,
                contentType: .URL,
                submit: .continue,
                onSubmit: {
                    focusedField = (serverType == .silo || prefersPassword) ? .username : .usePassword
                }
            )
        }
    }

    private func tvCredentialField<Field: View, Trailing: View>(
        label: String,
        systemImage: String,
        text: String,
        placeholder: String,
        secure: Bool = false,
        field: ConnectField,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Field
    ) -> some View {
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(LoginPalette.captionText)
                Spacer(minLength: 8)
                trailing()
            }
            ZStack(alignment: .leading) {
                content()
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .focused($focusedField, equals: field)
                HStack(spacing: 12) {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(focusedField == field ? LoginPalette.primaryText : LoginPalette.iconTint)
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
            .clipShape(PosterMetrics.shape)
            .background(
                PosterMetrics.shape
                    .fill(Color.white.opacity(focusedField == field ? 0.14 : 0.08))
            )
            .overlay(
                PosterMetrics.shape
                    .strokeBorder(focusedField == field ? Color.white : LoginPalette.divider, lineWidth: focusedField == field ? 3 : 1)
            )
        }
    }

    private func tvCredentialField<Field: View>(
        label: String,
        systemImage: String,
        text: String,
        placeholder: String,
        secure: Bool = false,
        field: ConnectField,
        @ViewBuilder content: () -> Field
    ) -> some View {
        tvCredentialField(
            label: label,
            systemImage: systemImage,
            text: text,
            placeholder: placeholder,
            secure: secure,
            field: field,
            trailing: { EmptyView() },
            content: content
        )
    }

    private func tvCodeDigits(_ code: String?) -> some View {
        let digits = Array((code ?? "").filter { $0.isNumber || $0.isLetter })
        let shown = digits.count == 6 ? digits : Array(repeating: Character("•"), count: 6)
        return HStack(spacing: 22) {
            tvDigitGroup(Array(shown.prefix(3)), dimmed: code == nil)
            tvDigitGroup(Array(shown.suffix(3)), dimmed: code == nil)
        }
        .overlay {
            if code == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            code.map {
                String(format: AppLanguage.string("connect.qc_code_a11y", default: "Quick Connect code %@"), $0)
            } ?? AppLanguage.string("connect.getting_code", default: "Getting a Quick Connect code…")
        )
    }

    private func tvDigitGroup(_ digits: [Character], dimmed: Bool) -> some View {
        HStack(spacing: 10) {
            ForEach(Array(digits.enumerated()), id: \.offset) { _, digit in
                Text(String(digit))
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LoginPalette.primaryText.opacity(dimmed ? 0 : 1))
                    .frame(width: 76, height: 100)
                    .background(
                        PosterMetrics.thumbShape
                            .fill(Color.white.opacity(dimmed ? 0.06 : 0.12))
                    )
            }
        }
    }

    private func tvAction(
        _ title: String,
        field: ConnectField,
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
            }
            .modifier(TVFocusedLabel(prominent: prominent))
            .modifier(LoginPill(prominent: prominent))
            .modifier(TVLoginFocus(cornerRadius: 100))
            .opacity(enabled ? 1 : 0.42)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .disabled(!enabled)
        .focused($focusedField, equals: field)
    }

    private var tvPreferredFocus: ConnectField {
        if serverType == .silo || prefersPassword { return .username }
        if storedAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .server }
        return .usePassword
    }
}

/// A text field with no system platter, so its corners are the rounded rectangle around it.
struct TVLoginTextInput: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var isSecure = false
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType?
    var submit: UIReturnKeyType = .next
    var height: CGFloat = 58
    var fontSize: CGFloat = 22
    /// Where the typed text starts, so it lines up with the box's own icon or padding.
    var leadingInset: CGFloat = 50
    var onSubmit: () -> Void

    func makeUIView(context: Context) -> TVLoginTextField {
        let field = TVLoginTextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.onSubmit = onSubmit
        return field
    }

    func updateUIView(_ uiView: TVLoginTextField, context: Context) {
        if uiView.text != text { uiView.text = text }
        uiView.isSecureTextEntry = isSecure
        uiView.keyboardType = keyboard
        uiView.textContentType = contentType
        uiView.returnKeyType = submit
        uiView.textColor = .white
        uiView.tintColor = .white
        uiView.font = .systemFont(ofSize: fontSize, weight: .semibold)
        uiView.leadingInset = leadingInset
        uiView.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: UIColor.clear,
                .font: UIFont.systemFont(ofSize: fontSize, weight: .semibold)
            ]
        )
        context.coordinator.onChange = { text = $0 }
        context.coordinator.onSubmit = onSubmit
        uiView.onSubmit = onSubmit
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TVLoginTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 280, height: height)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: { text = $0 }, onSubmit: onSubmit)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var onChange: (String) -> Void
        var onSubmit: () -> Void

        init(onChange: @escaping (String) -> Void, onSubmit: @escaping () -> Void) {
            self.onChange = onChange
            self.onSubmit = onSubmit
        }

        @objc func changed(_ field: UITextField) {
            onChange(field.text ?? "")
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            onSubmit()
            return false
        }
    }
}

/// UITextField whose own background and text rect stay inside the surrounding rounded box.
final class TVLoginTextField: UITextField {
    var onSubmit: () -> Void = {}

    var leadingInset: CGFloat = 50

    override init(frame: CGRect) {
        super.init(frame: frame)
        borderStyle = .none
        backgroundColor = .clear
        // The field draws the typed text itself. The tvOS keyboard screen previews that same text
        // layer, so it must stay visible.
        textColor = .white
        tintColor = .white
        font = .systemFont(ofSize: 22, weight: .semibold)
        autocapitalizationType = .none
        autocorrectionType = .no
        spellCheckingType = .no
        textAlignment = .left
        contentVerticalAlignment = .center
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private var isFadingChrome = false

    override func layoutSubviews() {
        guard !isFadingChrome else { return }
        isFadingChrome = true
        defer { isFadingChrome = false }
        super.layoutSubviews()
        backgroundColor = .clear
        layer.backgroundColor = nil
        fadeSystemChrome(in: self)
    }

    /// Fade the system platter without hiding views. Hiding them retriggers layout forever.
    private func fadeSystemChrome(in view: UIView) {
        for subview in view.subviews {
            let name = NSStringFromClass(type(of: subview))
            if name.contains("Specular") || name.contains("Highlight")
                || name.contains("VisualEffect") || name.contains("Backdrop") {
                if subview.alpha != 0 { subview.alpha = 0 }
            }
            fadeSystemChrome(in: subview)
        }
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect {
        centeredLine(in: bounds)
    }

    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        centeredLine(in: bounds)
    }

    override func placeholderRect(forBounds bounds: CGRect) -> CGRect {
        centeredLine(in: bounds)
    }

    /// Only the horizontal inset is set here. UIKit centers the line vertically within the full height.
    private func centeredLine(in bounds: CGRect) -> CGRect {
        CGRect(
            x: bounds.minX + leadingInset,
            y: bounds.minY,
            width: max(0, bounds.width - leadingInset - 16),
            height: bounds.height
        )
    }
}

/// The sign-in button sits on its own gradient, so its label stays navy. Other buttons stay white.
private struct TVFocusedLabel: ViewModifier {
    var prominent: Bool

    func body(content: Content) -> some View {
        content.foregroundStyle(prominent ? LoginPalette.actionLabel : Color.white)
    }
}
#endif
