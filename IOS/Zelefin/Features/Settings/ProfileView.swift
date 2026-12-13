import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if !os(tvOS)
import PhotosUI
#endif
import JellyfinAPI

struct ProfileView: View {
    @Environment(SessionStore.self) private var session
    @State private var status: String?
    @State private var statusIsError = false
    @State private var isUpdatingPhoto = false
    @State private var localAvatar: UIImage?
    #if !os(tvOS)
    @State private var pickerItem: PhotosPickerItem?
    #endif
    @State private var tokenVisible = false
    @State private var tokenCopied = false
    @State private var showsSiloAvatarPicker = false
    @State private var pinProfile: SiloProfile?
    @State private var profilePIN = ""
    @State private var switchingProfileID: String?
    @State private var profileError: String?
    @State private var overview: ProfileAccountOverview?
    @State private var overviewError: String?
    @State private var isLoadingOverview = false

    var body: some View {
        Form {
            #if os(tvOS)
            // The title panel carries the avatar and name on Apple TV.
            if tvShowsIdentityActions {
                Section {
                    tvIdentityActions
                }
                .zelefinRowBackground()
            }
            #else
            Section {
                identityHero
            }
            .zelefinRowBackground()
            #endif

            if session.hasSiloLink || session.isEveyServer, !session.siloProfiles.isEmpty {
                Section {
                    profileStrip
                    if let profileError {
                        Text(profileError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text(AppLanguage.string("ui.whos_watching", default: "Who’s watching"))
                } footer: {
                    Text(AppLanguage.string("Continue Watching, recommendations, and watched flags follow the selected profile.", default: "Continue Watching, recommendations, and watched flags follow the selected profile."))
                }
                .zelefinRowBackground()
            }

            if isLoadingOverview, overview == nil {
                Section {
                    HStack {
                        ProgressView()
                        Text(AppLanguage.string("ui.loading_account", default: "Loading account…"))
                            .foregroundStyle(.secondary)
                    }
                }
                .zelefinRowBackground()
            }

            if let overviewError, overview == nil {
                Section {
                    SettingsStatusText(text: overviewError, isError: true)
                }
                .zelefinRowBackground()
            }

            accountSection(overview)

            if let overview, !session.isEveyServer {
                librariesSection(overview)
                limitsSection(overview)
                capabilitiesSection(overview)
                preferencesSection(overview)
            }

            if session.session != nil, !accessToken.isEmpty, !session.isEveyServer {
                Section {
                    LabeledContent(AppLanguage.string("ui.device_token", default: "Device Token"), value: tokenVisible ? accessToken : maskedToken)
                    Button(tokenVisible ? AppLanguage.string("ui.hide_token", default: "Hide Token") : AppLanguage.string("ui.show_token", default: "Show Token")) {
                        tokenVisible.toggle()
                    }
                    Button(tokenCopied ? "Copied" : AppLanguage.string("ui.copy_token", default: "Copy Token")) {
                        copyAccessToken()
                    }
                    .disabled(accessToken.isEmpty)
                } header: {
                    Text(AppLanguage.string("ui.device_token", default: "Device Token"))
                } footer: {
                    Text("This token signs this device into \(serverLabel). Copy it only into apps you trust.")
                }
                .zelefinRowBackground()
            }

        }
        .zelefinSettingsChrome(
            title: tvPanelTitle,
            systemImage: "person.crop.circle.fill",
            subtitle: tvPanelSubtitle,
            avatarURL: tvPanelAvatarURL
        )
        #if !os(tvOS)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await uploadPhoto(item) }
        }
        #endif
        .alert(
            "PIN for \(pinProfile?.name ?? "this profile")",
            isPresented: Binding(
                get: { pinProfile != nil },
                set: { if !$0 { pinProfile = nil; profilePIN = "" } }
            )
        ) {
            ZelefinSettingsTextField(AppLanguage.string("connect.pin", default: "PIN"), text: $profilePIN, secure: true, keyboard: .numberPad)
                .keyboardType(.numberPad)
            Button(AppLanguage.string("common.cancel", default: "Cancel"), role: .cancel) {
                pinProfile = nil
                profilePIN = ""
            }
            Button(AppLanguage.string("common.switch", default: "Switch")) {
                guard let profile = pinProfile else { return }
                let pin = profilePIN
                Task { await switchProfile(profile, pin: pin) }
            }
        } message: {
            Text(AppLanguage.string("settings.profile_locked", default: "This profile is locked."))
        }
        .task {
            if session.hasSiloLink { await session.refreshSiloProfiles() }
            await loadOverview()
        }
        .refreshable { await loadOverview() }
        .sheet(isPresented: $showsSiloAvatarPicker) {
            SiloAvatarPickerView()
        }
    }

    // MARK: Server account overview

    private func accountSection(_ overview: ProfileAccountOverview?) -> some View {
        Section {
            AccountPINControls(status: $status, statusIsError: $statusIsError)
            if let overview {
                LabeledContent(AppLanguage.string("ui.name", default: "Name"), value: overview.displayName)
                LabeledContent(AppLanguage.string("ui.role", default: "Role"), value: overview.role)
                LabeledContent("Password", value: overview.hasPassword ? "Set" : "Not set")
                LabeledContent(AppLanguage.string("ui.last_sign_in", default: "Last sign-in"), value: ProfileAccountFormatting.absolute(overview.lastLogin))
                LabeledContent(AppLanguage.string("ui.last_active", default: "Last active"), value: ProfileAccountFormatting.relative(overview.lastActivity))
            }
            if let status {
                SettingsStatusText(text: status, isError: statusIsError)
            }
        } header: {
            Text(AppLanguage.string("settings.account", default: "Account"))
        } footer: {
            Text(
                "A 4–6 digit PIN locks this account on this device so others can’t sign into it. "
                    + "\(AccountSwitchPIN.biometricsName) can unlock it instead of typing the PIN."
            )
        }
        .zelefinRowBackground()
    }

    private func librariesSection(_ overview: ProfileAccountOverview) -> some View {
        Section {
            LabeledContent(AppLanguage.string("ui.access", default: "Access"), value: overview.librariesSummary)
        } header: {
            Text(AppLanguage.string("settings.libraries", default: "Libraries"))
        }
        .zelefinRowBackground()
    }

    private func limitsSection(_ overview: ProfileAccountOverview) -> some View {
        Section {
            LabeledContent(AppLanguage.string("ui.maximum_rating", default: "Maximum rating"), value: overview.maxRatingLabel)
            LabeledContent(AppLanguage.string("ui.unrated_titles", default: "Unrated titles"), value: overview.unratedLabel)
            LabeledContent(AppLanguage.string("ui.allowed_time", default: "Allowed time"), value: overview.accessScheduleLabel)
        } header: {
            Text(AppLanguage.string("ui.limits", default: "Limits"))
        } footer: {
            Text(overview.limitsFooter)
        }
        .zelefinRowBackground()
    }

    private func capabilitiesSection(_ overview: ProfileAccountOverview) -> some View {
        Section {
            ForEach(overview.capabilities) { capability in
                ProfileCapabilityRow(title: capability.title, isAllowed: capability.isAllowed)
            }
        } header: {
            Text(AppLanguage.string("ui.capabilities", default: "Capabilities"))
        } footer: {
            Text("What this login is allowed to do on \(serverLabel).")
        }
        .zelefinRowBackground()
    }

    private func preferencesSection(_ overview: ProfileAccountOverview) -> some View {
        Section {
            LabeledContent(AppLanguage.string("ui.audio_language", default: "Audio language"), value: overview.audioLanguageLabel)
            ProfileCapabilityRow(title: "Play the default audio track", isAllowed: overview.playDefaultAudio)
            LabeledContent(AppLanguage.string("ui.subtitle_language", default: "Subtitle language"), value: overview.subtitleLanguageLabel)
            LabeledContent("Subtitles", value: overview.subtitleModeLabel)
            ProfileCapabilityRow(title: AppLanguage.string("ui.play_next_episode_automatically", default: "Play next episode automatically"), isAllowed: overview.autoPlayNextEpisode)
            ProfileCapabilityRow(title: AppLanguage.string("ui.remember_audio_choices", default: "Remember audio choices"), isAllowed: overview.rememberAudio)
            ProfileCapabilityRow(title: AppLanguage.string("ui.remember_subtitle_choices", default: "Remember subtitle choices"), isAllowed: overview.rememberSubtitles)
            ProfileCapabilityRow(title: AppLanguage.string("ui.hide_watched_titles_in_latest", default: "Hide watched titles in Latest"), isAllowed: overview.hideWatchedInLatest)
            NavigationLink("Edit in Playback") {
                PlaybackSettingsView()
            }
        } header: {
            Text(AppLanguage.string("ui.preferences", default: "Preferences"))
        } footer: {
            Text(AppLanguage.string("Language and autoplay defaults live on the server. Caps and library access are changed from the dashboard.", default: "Language and autoplay defaults live on the server. Caps and library access are changed from the dashboard."))
        }
        .zelefinRowBackground()
    }

    private func loadOverview() async {
        isLoadingOverview = true
        overviewError = nil
        defer { isLoadingOverview = false }
        guard !session.isEveyServer else { return }
        do {
            let user = try await session.currentUserDto()
            var ratingNames: [Int: String] = [:]
            if session.isAdministrator, let admin = try? session.userAdminClient() {
                let ratings = (try? await admin.parentalRatings()) ?? []
                for rating in ratings {
                    if let value = rating.value {
                        ratingNames[value] = rating.name
                    }
                }
            }
            overview = ProfileAccountOverview.make(
                user: user,
                libraries: session.libraries,
                ratingNames: ratingNames
            )
        } catch {
            overview = nil
            overviewError = error.localizedDescription
        }
    }

    // MARK: Household / identity

    private var profileStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 18) {
                ForEach(session.siloProfiles) { profile in
                    let isCurrent = profile.id == session.currentSiloProfileID
                    Button {
                        selectProfile(profile)
                    } label: {
                        HouseholdProfileTile(
                            profile: profile,
                            isCurrent: isCurrent,
                            isSelected: switchingProfileID == profile.id,
                            size: 76
                        )
                        .opacity(switchingProfileID != nil && switchingProfileID != profile.id ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(switchingProfileID != nil || isCurrent)
                    .accessibilityLabel(isCurrent ? "\(profile.name), watching" : "Switch to \(profile.name)")
                }
            }
            .padding(.vertical, 8)
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private func selectProfile(_ profile: SiloProfile) {
        profileError = nil
        if profile.hasPin {
            profilePIN = ""
            pinProfile = profile
        } else {
            Task { await switchProfile(profile, pin: nil) }
        }
    }

    private func switchProfile(_ profile: SiloProfile, pin: String?) async {
        switchingProfileID = profile.id
        defer {
            switchingProfileID = nil
            pinProfile = nil
            profilePIN = ""
        }
        do {
            try await session.switchSiloProfile(profile, pin: pin)
            await loadOverview()
        } catch {
            profileError = error.localizedDescription
        }
    }

    private var displayName: String {
        let name = session.session?.userName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Account" : name
    }

    private var serverLabel: String {
        let name = session.session?.displayServer ?? session.serverName ?? ""
        return name.isEmpty ? "this server" : name
    }

    private var serverAddress: String {
        session.session?.serverURL.absoluteString ?? ""
    }

    private var accessToken: String {
        session.session?.accessToken ?? ""
    }

    private var maskedToken: String {
        guard !accessToken.isEmpty else { return "—" }
        return String(repeating: "•", count: min(28, max(12, accessToken.count)))
    }

    private var canRemovePhoto: Bool {
        guard !session.isSiloServer, !session.isEveyServer else { return false }
        return session.session?.userImageTag != nil || localAvatar != nil
    }

    /// Silo's Jellyfin-compatible API can't change pictures; Silo's own sign-in can.
    private var canChangePhoto: Bool {
        !session.isEveyServer && (!session.isSiloServer || session.hasSiloLink)
    }

    private func copyAccessToken() {
        guard !accessToken.isEmpty else { return }
        #if !os(tvOS)
        UIPasteboard.general.string = accessToken
        #endif
        tokenCopied = true
        statusIsError = false
        status = "Access token copied."
    }

    private var identityHero: some View {
        HStack(alignment: .center, spacing: 16) {
            identityAvatarControl
            VStack(alignment: .leading, spacing: 4) {
                Text(displayName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                if !serverAddress.isEmpty {
                    Text(serverAddress)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                } else {
                    Text("\(serverKindLabel) · \(serverLabel)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if canRemovePhoto {
                    Button(AppLanguage.string("ui.remove_photo", default: "Remove Photo"), role: .destructive) {
                        Task { await removePhoto() }
                    }
                    .font(.footnote)
                    .disabled(isUpdatingPhoto)
                }
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(statusIsError ? Color.red : .secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(displayName), \(serverKindLabel), \(serverLabel)")
    }

    @ViewBuilder
    private var identityAvatarControl: some View {
        if !canChangePhoto {
            profileAvatar
        } else if session.hasSiloLink {
            Button {
                showsSiloAvatarPicker = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    profileAvatar
                    CameraBadge()
                        .offset(x: 2, y: 2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLanguage.string("ui.change_profile_picture", default: "Change Profile Picture"))
        } else {
            #if os(tvOS)
            profileAvatar
            #else
            ZStack(alignment: .bottomTrailing) {
                profileAvatar
                PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .compatible) {
                    CameraBadge()
                }
                .disabled(isUpdatingPhoto)
                .offset(x: 2, y: 2)
                .accessibilityLabel(AppLanguage.string("ui.change_profile_picture", default: "Change Profile Picture"))
            }
            #endif
        }
    }

    private var tvPanelTitle: String {
        #if os(tvOS)
        displayName
        #else
        AppLanguage.string("settings.profile", default: "Profile")
        #endif
    }

    private var tvPanelSubtitle: String? {
        #if os(tvOS)
        "\(serverKindLabel) · \(serverLabel)"
        #else
        nil
        #endif
    }

    private var tvPanelAvatarURL: URL? {
        #if os(tvOS)
        session.avatarURL
        #else
        nil
        #endif
    }

    #if os(tvOS)
    private var tvShowsIdentityActions: Bool {
        canRemovePhoto || status != nil || (canChangePhoto && session.hasSiloLink)
    }

    @ViewBuilder
    private var tvIdentityActions: some View {
        if canChangePhoto, session.hasSiloLink {
            Button(AppLanguage.string("ui.change_profile_picture", default: "Change Profile Picture")) {
                showsSiloAvatarPicker = true
            }
        }
        if canRemovePhoto {
            Button(AppLanguage.string("ui.remove_photo", default: "Remove Photo"), role: .destructive) {
                Task { await removePhoto() }
            }
            .disabled(isUpdatingPhoto)
        }
        if let status {
            Text(status)
                .foregroundStyle(statusIsError ? Color.red : .secondary)
        }
    }
    #endif

    private var serverKindLabel: String {
        session.isSiloServer ? "Silo" : session.isEmbyServer ? "Emby" : "Jellyfin"
    }

    private var profileAvatar: some View {
        ZStack {
            UserAvatarView(url: session.avatarURL, localImage: localAvatar, diameter: 64)
                .id(session.avatarRevision)
            if isUpdatingPhoto {
                Circle()
                    .fill(.black.opacity(0.48))
                    .frame(width: 64, height: 64)
                ProgressView()
            }
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
    }

    #if !os(tvOS)
    private func uploadPhoto(_ item: PhotosPickerItem) async {
        let image: UIImage
        do {
            image = try await PickedProfileImage.load(item)
        } catch is CancellationError {
            pickerItem = nil
            return
        } catch {
            pickerItem = nil
            statusIsError = true
            status = error.localizedDescription
            return
        }
        guard let jpeg = ProfileImageEncoder.jpegData(from: image) else {
            pickerItem = nil
            statusIsError = true
            status = "Zelefin could not read that photo."
            return
        }
        isUpdatingPhoto = true
        status = nil
        localAvatar = image
        defer {
            isUpdatingPhoto = false
            pickerItem = nil
        }
        do {
            try await session.updateProfileImage(jpeg)
            statusIsError = false
            status = "Profile picture updated."
        } catch is CancellationError {
            localAvatar = nil
        } catch {
            localAvatar = nil
            statusIsError = true
            status = error.localizedDescription
        }
    }
    #endif

    private func removePhoto() async {
        isUpdatingPhoto = true
        status = nil
        defer { isUpdatingPhoto = false }
        do {
            try await session.removeProfileImage()
            localAvatar = nil
            statusIsError = false
            status = "Profile picture removed."
        } catch {
            statusIsError = true
            status = error.localizedDescription
        }
    }

}

private struct ProfileCapabilityRow: View {
    let title: String
    let isAllowed: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Image(systemName: isAllowed ? "checkmark.circle.fill" : "minus.circle.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(isAllowed ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .accessibilityLabel(isAllowed ? "Allowed" : "Not allowed")
        }
        .accessibilityElement(children: .combine)
    }
}

struct AddAccountView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Server", value: serverLabel)
            } footer: {
                Text(session.isSiloServer
                     ? "Sign in as username#profile to add another household profile on this Silo server."
                     : "New users are added on the server you’re already using.")
            }
            .zelefinRowBackground()

            Section {
                ZelefinSettingsTextField(session.isSiloServer ? "username#profile" : AppLanguage.string("connect.username", default: "Username"), text: $username, contentType: .username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ZelefinSettingsTextField(AppLanguage.string("connect.password", default: "Password"), text: $password, secure: true, contentType: .password)
                    .textContentType(.password)
            } header: {
                Text(AppLanguage.string("connect.sign_in", default: "Sign In"))
            }
            .zelefinRowBackground()

            Section {
                Button(session.isSiloServer ? AppLanguage.string("settings.add_account", default: "Add Account") : AppLanguage.string("settings.add_user", default: "Add User")) {
                    Task { await add() }
                }
                .disabled(!canSubmit || isConnecting)
            }
            .zelefinRowBackground()

            if let errorMessage {
                Section {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
                .zelefinRowBackground()
            }
        }
        .zelefinSettingsChrome(title: session.isSiloServer ? AppLanguage.string("settings.add_account", default: "Add Account") : AppLanguage.string("settings.add_user", default: "Add User"), systemImage: "person.badge.plus")
    }

    private var serverLabel: String {
        session.session?.displayServer ?? session.serverName ?? "Jellyfin"
    }

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func add() async {
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        do {
            try await session.addUserOnCurrentServer(username: username, password: password)
            // Apple TV presents this in an overlay the environment dismiss can't reach, so close
            // it by name too. Otherwise the sheet stays up under the first-run setup cover and
            // leaves that cover disabled.
            ProfilePresentation.dismiss()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct UserAvatarView: View {
    let url: URL?
    var localImage: UIImage? = nil
    var diameter: CGFloat = 45
    @State private var remoteImage: UIImage?

    private var displayed: UIImage? { localImage ?? remoteImage }

    var body: some View {
        Group {
            if let displayed {
                Image(uiImage: displayed)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: diameter * 0.44, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: diameter, height: diameter)
        .background(Color.white.opacity(0.08))
        .clipShape(Circle())
        .task(id: url?.absoluteString) {
            // Drop the previous face immediately so a failed reload can't leave the old user up.
            remoteImage = nil
            await load()
        }
    }

    private func load() async {
        guard localImage == nil else { return }
        guard let url else { return }
        guard let loaded = await ArtworkCache.shared.load(from: url, persist: false) else { return }
        guard !Task.isCancelled else { return }
        remoteImage = loaded
    }
}

#if !os(tvOS)
enum PickedProfileImage {
    static func load(_ item: PhotosPickerItem) async throws -> UIImage {
        if let picked = try await item.loadTransferable(type: ProfilePickerImage.self) {
            return picked.image
        }
        if let data = try await item.loadTransferable(type: Data.self),
           let image = UIImage(data: data) {
            return image
        }
        throw ZelefinError.server("Zelefin could not read that photo.")
    }
}

private struct ProfilePickerImage: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .heic, importing: decode)
        DataRepresentation(importedContentType: .jpeg, importing: decode)
        DataRepresentation(importedContentType: .png, importing: decode)
        DataRepresentation(importedContentType: .webP, importing: decode)
        DataRepresentation(importedContentType: .image, importing: decode)
    }

    private static func decode(_ data: Data) throws -> ProfilePickerImage {
        guard let image = UIImage(data: data) else {
            throw ZelefinError.server("Zelefin could not read that photo.")
        }
        return ProfilePickerImage(image: image)
    }
}
#endif

/// The small camera glyph overlaid on the avatar. A standalone `View` value
/// (rather than a main-actor-isolated computed property) so it can be built
/// inside the `PhotosPicker` label closure without a Sendable-isolation warning.
private struct CameraBadge: View {
    var body: some View {
        Image(systemName: "camera.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 32, height: 32)
            .background(Circle().fill(.white))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }
}

enum ProfileImageEncoder {
    static func jpegData(from image: UIImage, maxPixel: CGFloat = 720, quality: CGFloat = 0.86) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxPixel ? maxPixel / longest : 1
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: size)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}
