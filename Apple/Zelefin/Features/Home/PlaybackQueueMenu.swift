import SwiftUI

enum PlaybackQueueMenuContext: Equatable, Sendable {
    case continueWatching
    case nextUp
    case recentlyWatched
    case episode
    case featured
}

enum PlaybackQueueMenuAction: Equatable, Sendable {
    case download
    case play
    case goToShow
    case markWatched
    case removeFromHomeQueue
    case removeFromRecentlyWatched
}

enum PlaybackQueueMenuLayout {
    static func actions(
        context: PlaybackQueueMenuContext,
        kind: MediaKind
    ) -> [PlaybackQueueMenuAction] {
        _ = kind
        switch context {
        case .episode:
            return [.play, .markWatched, .download]
        case .continueWatching, .nextUp:
            return [.play, .goToShow, .markWatched, .download, .removeFromHomeQueue]
        case .featured:
            return [.play, .goToShow, .markWatched, .download]
        case .recentlyWatched:
            return [.play, .goToShow, .markWatched, .download, .removeFromRecentlyWatched]
        }
    }

    static func playTitle(for kind: MediaKind) -> String {
        kind == .episode ? "Play Episode" : "Play"
    }

    static func playTitle(for item: MediaItem) -> String {
        if item.isYouTube {
            if item.kind == .series { return "Play Latest" }
            return item.showsResumeProgress ? "Resume" : "Play"
        }
        return playTitle(for: item.kind)
    }

    static func goToTitle(for kind: MediaKind) -> String {
        switch kind {
        case .episode, .season, .series:
            "Go to Show"
        default:
            "Go to Movie"
        }
    }

    static func goToTitle(for item: MediaItem) -> String {
        item.isYouTube ? "Go to Channel" : goToTitle(for: item.kind)
    }

    static func goToSymbol(for kind: MediaKind) -> String {
        switch kind {
        case .episode, .season, .series:
            "tv"
        default:
            "film"
        }
    }

    static func goToSymbol(for item: MediaItem) -> String {
        item.isYouTube ? "person.crop.circle" : goToSymbol(for: item.kind)
    }

    static func watchedTitle(for item: MediaItem) -> String {
        switch (item.isYouTube && item.kind == .series, item.isWatched) {
        case (true, true): "Mark Channel as Unwatched"
        case (true, false): "Mark Channel as Watched"
        case (false, true): "Mark as Unwatched"
        case (false, false): "Mark as Watched"
        }
    }

    static func watchedTitle(isWatched: Bool) -> String {
        isWatched ? "Mark as Unwatched" : "Mark as Watched"
    }

    static func watchedSymbol(isWatched: Bool) -> String {
        isWatched ? "eye.slash" : "checkmark.circle"
    }
}

struct PlaybackQueueMenuContent: View {
    let item: MediaItem
    let context: PlaybackQueueMenuContext
    var onPlay: () -> Void
    var onDownload: () -> Void
    var onMarkWatched: () -> Void
    var onRemoveFromHomeQueue: (() -> Void)? = nil
    var onRemoveFromRecentlyWatched: (() -> Void)? = nil

    @Environment(DownloadStore.self) private var downloads
    @Environment(SessionStore.self) private var session

    private var showsHomeQueueRemoval: Bool {
        guard actionsContainRemoval, onRemoveFromHomeQueue != nil else { return false }
        guard session.jellyfinEnhancedAvailable else { return false }
        let surface = JellyfinEnhancedHomeHide.surface(queueKind: item.queueKind)
        if surface == .continueWatching {
            return session.jellyfinEnhancedRemoveContinueWatching
        }
        return true
    }

    private var actionsContainRemoval: Bool {
        PlaybackQueueMenuLayout.actions(context: context, kind: item.kind).contains(.removeFromHomeQueue)
    }

    var body: some View {
        let actions = PlaybackQueueMenuLayout.actions(context: context, kind: item.kind)
        let downloadState: DownloadControlState = session.downloadsAvailable
            ? downloads.control(for: item, account: session.session)
            : .unavailable

        if actions.contains(.play) {
            Button(PlaybackQueueMenuLayout.playTitle(for: item), systemImage: "play.fill") {
                onPlay()
            }
        }
        if actions.contains(.goToShow) {
            NavigationLink {
                if item.isYouTube, let seriesID = item.seriesID, item.kind != .series {
                    ItemDetailView(itemID: seriesID)
                } else {
                    ItemDetailView(item: item)
                }
            } label: {
                Label(
                    PlaybackQueueMenuLayout.goToTitle(for: item),
                    systemImage: PlaybackQueueMenuLayout.goToSymbol(for: item)
                )
            }
        }
        if actions.contains(.markWatched) {
            Button(
                PlaybackQueueMenuLayout.watchedTitle(for: item),
                systemImage: PlaybackQueueMenuLayout.watchedSymbol(isWatched: item.isWatched)
            ) {
                onMarkWatched()
            }
        }
        if actions.contains(.download) {
            Button(DownloadControlCopy.title(for: downloadState), systemImage: DownloadControlCopy.symbol(for: downloadState)) {
                onDownload()
            }
            .disabled(downloadState == .unavailable)
        }
        if item.hasVersions, item.kind == .movie || item.kind == .episode {
            Menu("Version", systemImage: "square.stack") {
                TitleVersionMenuItems(item: item)
            }
        }
        Button {
            Task { _ = try? await session.toggleFavorite(item) }
        } label: {
            Label(
                item.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: item.isFavorite ? "heart.fill" : "heart"
            )
        }
        if actions.contains(.removeFromHomeQueue) && showsHomeQueueRemoval
            || actions.contains(.removeFromRecentlyWatched) && onRemoveFromRecentlyWatched != nil
        {
            Divider()
        }
        if showsHomeQueueRemoval {
            Button(
                JellyfinEnhancedHomeHide.menuTitle(
                    for: JellyfinEnhancedHomeHide.surface(queueKind: item.queueKind)
                ),
                systemImage: "eye.slash",
                role: .destructive
            ) {
                onRemoveFromHomeQueue?()
            }
        }
        if actions.contains(.removeFromRecentlyWatched), let onRemoveFromRecentlyWatched {
            Button(AppLanguage.string("ui.remove_from_recently_watched", default: "Remove from Recently Watched"), systemImage: "eye.slash", role: .destructive) {
                onRemoveFromRecentlyWatched()
            }
        }
    }
}

struct TitlePlaybackMenus: View {
    let item: MediaItem
    var audioTracks: [MediaTrack]? = nil
    var subtitleTracks: [MediaTrack]? = nil
    var streamRevision: Int = 0
    var onAddSubtitles: (() -> Void)? = nil

    @Environment(SessionStore.self) private var session
    @State private var loadedAudio: [MediaTrack] = []
    @State private var loadedSubtitles: [MediaTrack] = []
    @State private var didLoadTracks = false
    @State private var localRevision = 0

    #if os(tvOS)
    @Environment(\.zelefinInActionRow) private var inActionRow
    #endif

    /// A submenu. In Apple TV's action row it has to draw its own pill: a menu ignores the row's button style.
    @ViewBuilder
    private func submenu(_ title: String, systemImage: String, @ViewBuilder content: () -> some View) -> some View {
        #if os(tvOS)
        if inActionRow {
            Menu(content: content) {
                Image(systemName: systemImage).modifier(TVActionPill())
            }
            .accessibilityLabel(title)
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
        } else {
            Menu(title, content: content)
        }
        #else
        Menu(title, content: content)
        #endif
    }

    /// The action pill shows icons alone, so this one can't share Select Subtitles' bubble.
    private var addSubtitlesSymbol: String {
        #if os(tvOS)
        inActionRow ? "plus.bubble" : "captions.bubble"
        #else
        "captions.bubble"
        #endif
    }

    @ViewBuilder
    private func skipIntrosLabel(isOn: Bool) -> some View {
        let title = AppLanguage.string("ui.skip_cinema_intros", default: "Skip Cinema Intros")
        #if os(tvOS)
        // The action pill shows icons alone, so the icon has to say whether it's on.
        if inActionRow {
            Label(title, systemImage: isOn ? "checkmark.circle.fill" : "forward.end")
        } else if isOn {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
        #else
        if isOn {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
        #endif
    }

    var body: some View {
        let options = session.launchOptions(for: item.id)
        let quality = options.resolvedQuality
        Group {
            if versions.count > 1 {
                submenu("Version", systemImage: "square.stack") {
                    ForEach(versions) { version in
                        TitleVersionOption(
                            version: version,
                            isSelected: options.mediaSourceID == version.id
                                || (options.mediaSourceID == nil && version.id == versions.first?.id)
                        ) {
                            session.chooseVersion(version.id, for: item.id)
                        }
                    }
                }
            }
            if !session.isSiloServer {
                Button {
                    session.updateLaunchOptions(for: item.id) { $0.skipCinemaIntros.toggle() }
                } label: {
                    skipIntrosLabel(isOn: options.skipCinemaIntros)
                }
            }
            submenu("Quality", systemImage: "slider.horizontal.3") {
                ForEach(PlaybackQuality.allCases) { option in
                    Button {
                        session.updateLaunchOptions(for: item.id) { $0.quality = option }
                    } label: {
                        if option == quality {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            }
            submenu("Select Audio", systemImage: "waveform") {
                if audio.isEmpty {
                    Text(didLoadTracks ? AppLanguage.string("player.no_audio", default: "No audio tracks") : AppLanguage.string("common.loading", default: "Loading…"))
                } else {
                    ForEach(audio) { track in
                        Button {
                            session.updateLaunchOptions(for: item.id) { $0.audioIndex = track.id }
                        } label: {
                            if options.audioIndex == track.id || (options.audioIndex == nil && track.isSelected) {
                                Label(track.title, systemImage: "checkmark")
                            } else {
                                Text(track.title)
                            }
                        }
                    }
                }
            }
            submenu("Select Subtitles", systemImage: "captions.bubble") {
                Button {
                    session.updateLaunchOptions(for: item.id) { current in
                        current.subtitlesDisabled = true
                        current.subtitleIndex = nil
                    }
                } label: {
                    if options.subtitlesDisabled {
                        Label(AppLanguage.string("player.subtitles_off", default: "Off"), systemImage: "checkmark")
                    } else {
                        Text(AppLanguage.string("player.subtitles_off", default: "Off"))
                    }
                }
                let device = DeviceSubtitleStore.sidecars(for: item)
                ForEach(device, id: \.streamIndex) { sidecar in
                    Button {
                        session.updateLaunchOptions(for: item.id) { current in
                            current.subtitlesDisabled = false
                            current.subtitleIndex = sidecar.streamIndex
                        }
                    } label: {
                        if !options.subtitlesDisabled,
                           options.subtitleIndex == sidecar.streamIndex
                            || (options.subtitleIndex == nil && sidecar.streamIndex == device.first?.streamIndex) {
                            Label(sidecar.name, systemImage: "checkmark")
                        } else {
                            Text(sidecar.name)
                        }
                    }
                }
                if subtitles.isEmpty, device.isEmpty {
                    Text(didLoadTracks ? AppLanguage.string("ui.no_subtitles", default: "No subtitles") : AppLanguage.string("common.loading", default: "Loading…"))
                } else {
                    ForEach(subtitles) { track in
                        Button {
                            session.updateLaunchOptions(for: item.id) { current in
                                current.subtitlesDisabled = false
                                current.subtitleIndex = track.id
                            }
                        } label: {
                            if !options.subtitlesDisabled,
                               options.subtitleIndex == track.id || (options.subtitleIndex == nil && track.isSelected && device.isEmpty) {
                                Label(track.title, systemImage: "checkmark")
                            } else {
                                Text(track.title)
                            }
                        }
                    }
                }
            }
            if session.shouldShowAddSubtitles(for: item), let onAddSubtitles {
                Button(AppLanguage.string("search.add_subtitles", default: "Add Subtitles"), systemImage: addSubtitlesSymbol) {
                    onAddSubtitles()
                }
            }
        }
        .task(id: "\(item.id)-\(streamRevision)-\(localRevision)-\(options.mediaSourceID ?? "")") {
            await reloadTracks()
            await session.loadVersions(for: item.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .zelefinDeviceSubtitleAdded)) { _ in
            localRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .zelefinSubtitlesSaved)) { notification in
            guard let savedID = notification.userInfo?[SubtitleCatalogRefresh.itemIDKey] as? String,
                  savedID == item.id
            else { return }
            localRevision += 1
        }
    }

    private var versions: [MediaVersion] {
        session.mediaVersions[item.id] ?? []
    }

    private func reloadTracks() async {
        guard audioTracks == nil || subtitleTracks == nil else {
            didLoadTracks = true
            return
        }
        didLoadTracks = false
        let version = session.launchOptions(for: item.id).mediaSourceID
        let fetched = await session.library?.streamTracks(for: item.id, mediaSourceID: version) ?? (audio: [], subtitles: [])
        if audioTracks == nil {
            loadedAudio = fetched.audio
        }
        if subtitleTracks == nil {
            loadedSubtitles = fetched.subtitles
        }
        didLoadTracks = true
    }

    private var audio: [MediaTrack] {
        audioTracks ?? loadedAudio
    }

    private var subtitles: [MediaTrack] {
        subtitleTracks ?? loadedSubtitles
    }
}

/// Which file a title plays from, when the library holds it more than once (2160p and 1080p, a
/// director's cut). Jellyfin lists versions highest resolution first and plays the first one unless
/// another is picked. The page loads `versions`: a view that starts out empty never appears, so it
/// couldn't load them itself.
struct TitleVersionPicker: View {
    let item: MediaItem
    let versions: [MediaVersion]

    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if versions.count > 1 {
                Menu {
                    Section(header) {
                        ForEach(versions) { version in
                            TitleVersionOption(version: version, isSelected: version.id == selectedID) {
                                session.chooseVersion(version.id, for: item.id)
                            }
                        }
                    }
                } label: {
                    Image("IconsaxLayer")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                        .foregroundStyle(.white)
                        .frame(width: 45, height: 45)
                        .contentShape(Circle())
                        .zelefinLiquidGlassCircle()
                }
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel(AppLanguage.string("player.version", default: "Version"))
                .accessibilityValue(selectedTitle)
            }
        }
    }

    private var selectedID: String? {
        let chosen = session.launchOptions(for: item.id).mediaSourceID
        return versions.contains { $0.id == chosen } ? chosen : versions.first?.id
    }

    private var selectedTitle: String {
        versions.first { $0.id == selectedID }?.title ?? "Version"
    }

    /// On a show's page the button picks for the episode Play starts, so the menu names it.
    private var header: String {
        guard item.kind == .episode else { return "Version" }
        let number = item.episodeIndex.map { "Episode \($0)" }
        return [number, item.name].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A version as a menu row: the release, then its size, picture, sound and languages beneath. A
/// toggle, because a checkmark label drops the second line.
struct TitleVersionOption: View {
    let version: MediaVersion
    let isSelected: Bool
    var onSelect: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isSelected }, set: { _ in onSelect() })) {
            Text(version.title)
            if let detail = version.detail {
                Text(detail)
            }
        }
    }
}

/// The versions of a title as menu rows, from what the control that opens the menu loaded.
struct TitleVersionMenuItems: View {
    let item: MediaItem

    @Environment(SessionStore.self) private var session

    var body: some View {
        if versions.isEmpty {
            Text(AppLanguage.string("common.loading", default: "Loading…"))
        } else {
            ForEach(versions) { version in
                TitleVersionOption(version: version, isSelected: version.id == selectedID) {
                    session.chooseVersion(version.id, for: item.id)
                }
            }
        }
    }

    private var versions: [MediaVersion] {
        session.mediaVersions[item.id] ?? []
    }

    private var selectedID: String? {
        let chosen = session.launchOptions(for: item.id).mediaSourceID
        return versions.contains { $0.id == chosen } ? chosen : versions.first?.id
    }
}

/// Overflow control on Continue Watching / Next Up / Recently Watched cards and list rows.
struct PlaybackQueueOverflowButton: View {
    let item: MediaItem
    let context: PlaybackQueueMenuContext
    var onPlay: () -> Void
    var onDidChange: (() -> Void)? = nil
    var labelOpacity: Double = 0.75
    var usesCardChrome = true
    var usesHeroChrome = false
    var onMenuVisibilityChange: ((Bool) -> Void)? = nil

    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads
    @State private var errorMessage: String?
    @State private var removalPrompt: DownloadRemovalPrompt?

    var body: some View {
        Menu {
            PlaybackQueueMenuContent(
                item: item,
                context: context,
                onPlay: onPlay,
                onDownload: { Task { await requestDownloadAction() } },
                onMarkWatched: { Task { await toggleWatched() } },
                onRemoveFromHomeQueue: (context == .continueWatching || context == .nextUp)
                    ? { Task { await removeFromHomeQueue() } }
                    : nil,
                onRemoveFromRecentlyWatched: context == .recentlyWatched
                    ? { Task { await removeFromRecentlyWatched() } }
                    : nil
            )
            .onAppear { onMenuVisibilityChange?(true) }
            .onDisappear { onMenuVisibilityChange?(false) }
        } label: {
            if usesHeroChrome {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                    .zelefinLiquidGlassCircle()
            } else {
                Image(systemName: "ellipsis")
                    .font(usesCardChrome ? .system(size: 18, weight: .bold) : .body.weight(.bold))
                    .foregroundStyle(.white.opacity(labelOpacity))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLanguage.string("common.more", default: "More"))
        .task(id: item.id) {
            guard item.hasVersions, item.kind == .movie || item.kind == .episode else { return }
            await session.loadVersions(for: item.id)
        }
        .alert(AppLanguage.string("library.title", default: "Library"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .downloadRemovalConfirmation($removalPrompt) {
            downloads.removeDownloaded(item: item, account: session.session)
            onDidChange?()
        }
    }

    private func requestDownloadAction() async {
        switch downloads.control(for: item, account: session.session) {
        case .unavailable:
            return
        case .downloading:
            downloads.cancelTransfer(for: item, account: session.session)
        case .downloaded:
            removalPrompt = .make(item: item)
        case .idle:
            await startDownload()
        }
    }

    private func startDownload() async {
        do {
            try await downloads.toggle(
                item: item,
                library: session.library,
                account: session.session
            )
            onDidChange?()
        } catch {
            guard !DownloadFailure.isCancellation(error) else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func toggleWatched() async {
        do {
            if item.isWatched {
                try await session.markUnwatched(item)
            } else {
                try await session.markWatched(item)
            }
            onDidChange?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeFromHomeQueue() async {
        do {
            try await session.hideFromHomeQueue(item)
            onDidChange?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeFromRecentlyWatched() async {
        do {
            try await session.hideFromRecentlyWatched(item)
            onDidChange?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
