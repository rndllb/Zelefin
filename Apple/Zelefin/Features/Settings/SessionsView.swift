import JellyfinAPI
import SwiftUI

struct SessionsView: View {
    @Environment(SessionStore.self) private var session
    @AppStorage(RemoteSessionActivityPresenter.preferenceKey) private var liveActivityRemoteSessions = false

    @State private var sessions: [PlaybackSession] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var playing: [PlaybackSession] { sessions.filter(\.isPlaying) }
    private var idle: [PlaybackSession] { sessions.filter { !$0.isPlaying } }

    var body: some View {
        Group {
            if isLoading && sessions.isEmpty {
                SkeletonList()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if sessions.isEmpty {
                List {
                    remoteActivitySection
                    Section {
                        ContentUnavailableView(
                            "No Sessions",
                            systemImage: "play.tv",
                            description: Text(errorMessage ?? AppLanguage.string("ui.no_one_is_connected_to_this_server_right_n", default: "No one is connected to this server right now."))
                        )
                    }
                    .zelefinRowBackground()
                }
                .zelefinInsetGroupedList()
            } else {
                List {
                    remoteActivitySection
                    if let errorMessage {
                        Section {
                            SettingsStatusText(text: errorMessage, isError: true)
                        }
                        .zelefinRowBackground()
                    }
                    if !playing.isEmpty {
                        Section(AppLanguage.string("ui.now_playing", default: "Now Playing")) {
                            ForEach(playing) { item in
                                NavigationLink {
                                    SessionDetailView(sessionID: item.id)
                                } label: {
                                    SessionRow(item: item, localDeviceID: session.session?.deviceID)
                                }
                                .navigationLinkIndicatorVisibility(.hidden)
                            }
                        }
                        .zelefinRowBackground()
                    }
                    if !idle.isEmpty {
                        Section(AppLanguage.string("ui.connected", default: "Connected")) {
                            ForEach(idle) { item in
                                NavigationLink {
                                    SessionDetailView(sessionID: item.id)
                                } label: {
                                    SessionRow(item: item, localDeviceID: session.session?.deviceID)
                                }
                                .navigationLinkIndicatorVisibility(.hidden)
                            }
                        }
                        .zelefinRowBackground()
                    }
                }
                .zelefinInsetGroupedList()
                .refreshable { await load(showProgress: false) }
            }
        }
        .zelefinSettingsChrome(title: AppLanguage.string("settings.sessions", default: "Sessions"), systemImage: "laptopcomputer.and.iphone")
        .task { await monitor() }
        .onChange(of: liveActivityRemoteSessions) { _, enabled in
            RemoteSessionsLiveActivityMonitor.isEnabled = enabled
            if enabled {
                RemoteSessionsLiveActivityMonitor.handle(sessions, localDeviceID: session.session?.deviceID)
            }
        }
        .onDisappear {
            // Keep the activity running after leaving Settings when the toggle stays on.
            if !liveActivityRemoteSessions {
                RemoteSessionsLiveActivityMonitor.stop()
            }
        }
    }

    private var remoteActivitySection: some View {
        Section {
            Toggle(AppLanguage.string("ui.live_activity_for_other_sessions", default: "Live Activity for other sessions"), isOn: $liveActivityRemoteSessions)
        } footer: {
            Text(AppLanguage.string("When on, shows other devices’ Now Playing on the Lock Screen. Off by default.", default: "When on, shows other devices’ Now Playing on the Lock Screen. Off by default."))
        }
        .zelefinRowBackground()
    }

    private func monitor() async {
        await load()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await load(showProgress: false)
        }
    }

    private func load(showProgress: Bool = true) async {
        guard let library = session.remoteSessions else {
            isLoading = false
            errorMessage = "Sign in to see sessions."
            return
        }
        if showProgress, sessions.isEmpty { isLoading = true }
        do {
            sessions = try await library.playbackSessions()
            errorMessage = nil
            if liveActivityRemoteSessions {
                RemoteSessionsLiveActivityMonitor.isEnabled = true
                RemoteSessionsLiveActivityMonitor.handle(sessions, localDeviceID: session.session?.deviceID)
            }
        } catch is CancellationError {
            return
        } catch {
            if sessions.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
}

private struct SessionRow: View {
    @Environment(SessionStore.self) private var session
    let item: PlaybackSession
    var localDeviceID: String?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            poster
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(LoginPalette.primaryText)
                    .lineLimit(2)
                Text(item.userLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(LoginPalette.secondaryText)
                    .lineLimit(1)
                Text(deviceCaption)
                    .font(.caption)
                    .foregroundStyle(LoginPalette.captionText)
                    .lineLimit(2)
                if item.isPlaying {
                    HStack(spacing: 8) {
                        Text(item.methodLabel)
                        if item.isPaused { Text(AppLanguage.string("ui.paused", default: "Paused")) }
                        Text(item.positionLabel)
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(LoginPalette.captionText)
                    if item.runtime != nil {
                        ProgressView(value: item.progressFraction)
                            .tint(AccentPreferences.current)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SettingsChevron()
                .frame(width: 12, height: 18)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var deviceCaption: String {
        var parts = [item.deviceLabel]
        if item.isThisDevice(localDeviceID) { parts.append("This device") }
        if let type = item.deviceType, !type.isEmpty { parts.append(type) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var accessibilityLabel: String {
        [item.userLabel, item.title, item.deviceLabel, item.isPlaying ? item.methodLabel : "Idle"]
            .joined(separator: ", ")
    }

    @ViewBuilder
    private var poster: some View {
        if item.isPlaying {
            PosterImage(
                url: item.nowPlaying.flatMap { session.library?.primaryURL(for: $0) },
                aspectRatio: 2 / 3,
                fill: Color.white.opacity(0.08)
            )
            .frame(width: 52, height: 78)
            .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)
        } else {
            UserAvatarView(
                url: item.userID.flatMap { session.library?.userAvatarURL(userID: $0, tag: item.userImageTag) },
                diameter: 48
            )
        }
    }
}

struct SessionDetailView: View {
    @Environment(SessionStore.self) private var session
    let sessionID: String

    @State private var item: PlaybackSession?
    @State private var errorMessage: String?
    @State private var isBusy = false
    @State private var isComposingMessage = false
    @State private var messageText = ""

    var body: some View {
        Group {
            if let item {
                List {
                    Section {
                        header(item)
                            .settingsHeroRow()
                    }
                    if item.isPlaying {
                        Section(AppLanguage.string("settings.playback", default: "Playback")) {
                            playbackCard(item)
                        }
                        .zelefinRowBackground()
                    }
                    Section(AppLanguage.string("ui.device", default: "Device")) {
                        deviceCard(item)
                    }
                    .zelefinRowBackground()
                    if let transcoding = item.transcoding {
                        Section(AppLanguage.string("ui.transcoding", default: "Transcoding")) {
                            transcodingCard(transcoding)
                        }
                        .zelefinRowBackground()
                    }
                    if let errorMessage {
                        Section {
                            SettingsStatusText(text: errorMessage, isError: true)
                        }
                        .zelefinRowBackground()
                    }
                }
                .zelefinInsetGroupedList()
            } else if errorMessage != nil {
                ContentUnavailableView(
                    "Session Unavailable",
                    systemImage: "play.tv",
                    description: Text(errorMessage ?? "")
                )
            } else {
                ProgressView().tint(.white)
            }
        }
        .zelefinSettingsChrome(title: item?.userLabel ?? "Session", systemImage: "laptopcomputer.and.iphone")
        .sheet(isPresented: $isComposingMessage) {
            messageComposer
        }
        .task { await monitor() }
    }

    private var messageComposer: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                if let name = item?.userLabel {
                    Text("To \(name)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(LoginPalette.secondaryText)
                }
                TextField(AppLanguage.string("ui.write_a_message", default: "Write a message"), text: $messageText, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(14)
                    .background(Color.white.opacity(0.08), in: PosterMetrics.thumbShape)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.zelefinPage.ignoresSafeArea())
            .navigationTitle(AppLanguage.string("ui.message", default: "Message"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { isComposingMessage = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLanguage.string("ui.send", default: "Send")) { Task { await sendMessage() } }
                        .disabled(isBusy || messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.height(240)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private func header(_ item: PlaybackSession) -> some View {
        VStack(spacing: 18) {
            if item.isPlaying {
                PosterImage(
                    url: item.nowPlaying.flatMap { session.library?.primaryURL(for: $0) },
                    aspectRatio: 2 / 3,
                    fill: Color.white.opacity(0.08)
                )
                .frame(width: 96, height: 144)
                .posterCard(cornerRadius: PosterMetrics.cornerRadius)
            } else {
                UserAvatarView(
                    url: item.userID.flatMap { session.library?.userAvatarURL(userID: $0, tag: item.userImageTag) },
                    diameter: 72
                )
            }

            VStack(spacing: 4) {
                Text(item.title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(item.isPlaying ? (item.isPaused ? AppLanguage.string("ui.paused", default: "Paused") : AppLanguage.string("ui.playing", default: "Playing")) : AppLanguage.string("ui.connected", default: "Connected"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(item.deviceLabel)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }

            if item.isPlaying {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        ProgressView(value: item.progressFraction)
                            .tint(AccentPreferences.current)
                        Text(item.positionLabel)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(LoginPalette.captionText)
                    }
                    if item.canControl {
                        SessionControlBar(item: item, isBusy: isBusy, send: send)
                    } else {
                        Text(AppLanguage.string("This client does not accept remote control.", default: "This client does not accept remote control."))
                            .font(.caption)
                            .foregroundStyle(LoginPalette.captionText)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 8)
            }
            messageButton
        }
        .frame(maxWidth: .infinity)
    }

    private var messageButton: some View {
        Button {
            messageText = ""
            isComposingMessage = true
        } label: {
            Label(AppLanguage.string("ui.message", default: "Message"), systemImage: "text.bubble")
        }
    }

    private func playbackCard(_ item: PlaybackSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsInfoRow(label: "Status", value: item.isPaused ? "Paused" : "Playing")
            SettingsCardDivider()
            SettingsInfoRow(label: "Method", value: item.methodLabel)
            SettingsCardDivider()
            SettingsInfoRow(label: "Position", value: item.positionLabel)
            if let volume = item.volumeLevel {
                SettingsCardDivider()
                SettingsInfoRow(label: "Volume", value: item.isMuted ? "Muted (\(volume)%)" : "\(volume)%")
            }
        }
    }

    private func deviceCard(_ item: PlaybackSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsInfoRow(label: "User", value: item.userLabel)
            if !item.client.isEmpty {
                SettingsCardDivider()
                SettingsInfoRow(label: "Client", value: item.client)
            }
            if !item.deviceName.isEmpty {
                SettingsCardDivider()
                SettingsInfoRow(label: "Device", value: item.deviceName)
            }
            if let type = item.deviceType, !type.isEmpty {
                SettingsCardDivider()
                SettingsInfoRow(label: "Type", value: type)
            }
            if let version = item.applicationVersion, !version.isEmpty {
                SettingsCardDivider()
                SettingsInfoRow(label: "Version", value: version)
            }
            if let ip = item.remoteEndPoint, !ip.isEmpty {
                SettingsCardDivider()
                SettingsInfoRow(label: "IP", value: ip)
            }
            if item.isThisDevice(session.session?.deviceID) {
                SettingsCardDivider()
                SettingsInfoRow(label: "Session", value: "This device")
            }
        }
    }

    private func transcodingCard(_ transcoding: TranscodingSummary) -> some View {
        let rows: [(String, String)] = [
            transcoding.codecLine.map { ("Stream", $0) },
            transcoding.resolutionLabel.map { ("Resolution", $0) },
            transcoding.bitrateLabel.map { ("Bitrate", $0) },
            transcoding.reasonsLabel.map { ("Reason", $0) },
            transcoding.completionPercentage.map { ("Complete", String(format: "%.0f%%", $0)) }
        ].compactMap { $0 }

        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { SettingsCardDivider() }
                SettingsInfoRow(label: row.0, value: row.1)
            }
        }
    }

    private func monitor() async {
        await refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    private func refresh() async {
        guard let library = session.remoteSessions else { return }
        do {
            let latest = try await library.playbackSessions()
            if let match = latest.first(where: { $0.id == sessionID }) {
                item = match
                errorMessage = nil
            } else if item == nil {
                errorMessage = "This session is no longer active."
            }
        } catch is CancellationError {
            return
        } catch {
            if item == nil { errorMessage = error.localizedDescription }
        }
    }

    private func send(_ action: SessionControlAction) async {
        guard let library = session.remoteSessions, let current = item else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            switch action {
            case .playstate(let command, let seek):
                try await library.sendPlaystate(sessionID: current.id, command: command, seekPosition: seek)
            case .command(let command):
                try await library.sendSessionCommand(sessionID: current.id, command: command)
            }
            errorMessage = nil
            try? await Task.sleep(for: .milliseconds(400))
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendMessage() async {
        guard let library = session.remoteSessions else { return }
        let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await library.sendSessionMessage(sessionID: sessionID, text: text)
            messageText = ""
            isComposingMessage = false
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            isComposingMessage = false
        }
    }
}

private enum SessionControlAction {
    case playstate(PlaystateCommand, seek: TimeInterval? = nil)
    case command(GeneralCommandType)
}

private struct SessionControlBar: View {
    let item: PlaybackSession
    var isBusy: Bool
    var send: (SessionControlAction) async -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                if item.canSeek {
                    control("gobackward.10", "Back 10 seconds") {
                        await send(.playstate(.seek, seek: max(0, item.position - 10)))
                    }
                }
                if item.canSkip {
                    control("backward.end.fill", "Previous") {
                        await send(.playstate(.previousTrack))
                    }
                }
                control(item.isPaused ? "play.fill" : "pause.fill", item.isPaused ? "Play" : "Pause") {
                    await send(.playstate(item.isPaused ? .unpause : .pause))
                }
                if item.canSkip {
                    control("forward.end.fill", "Next") {
                        await send(.playstate(.nextTrack))
                    }
                }
                if item.canSeek {
                    control("goforward.10", "Forward 10 seconds") {
                        let end = item.runtime ?? (item.position + 10)
                        await send(.playstate(.seek, seek: min(end, item.position + 10)))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 14) {
                if supportsVolume {
                    control("speaker.minus.fill", "Volume down") {
                        await send(.command(.volumeDown))
                    }
                    control(item.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", item.isMuted ? "Unmute" : "Mute") {
                        await send(.command(item.isMuted ? .unmute : .mute))
                    }
                }
                control("stop.fill", "Stop") {
                    await send(.playstate(.stop))
                }
                if supportsVolume {
                    control("speaker.plus.fill", "Volume up") {
                        await send(.command(.volumeUp))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? 0.55 : 1)
    }

    private var supportsVolume: Bool {
        let names = item.supportedCommands
        return names.contains(GeneralCommandType.volumeUp.rawValue)
            || names.contains(GeneralCommandType.mute.rawValue)
            || names.contains(GeneralCommandType.toggleMute.rawValue)
    }

    private func control(_ systemImage: String, _ label: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LoginPalette.primaryText)
                .frame(width: 48, height: 48)
                .zelefinLiquidGlassCircle()
        }
        .accessibilityLabel(label)
    }
}
