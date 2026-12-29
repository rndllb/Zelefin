import AVFoundation
import Combine
import SwiftUI
#if !os(tvOS)
import SafariServices
#endif

struct ItemDetailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    /// The page's own width: a pushed page doesn't always get the measured layout from its column.
    @State private var pageWidth: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase
    let itemID: String
    let focusEpisodeID: String?
    /// Reached from the Downloaded page: the same detail layout, but only the episodes on this
    /// device, playable offline. Online-only sections (trailers, cast, related) are left out.
    let downloadsOnly: Bool

    @State private var item: MediaItem?
    @State private var seasons: [MediaItem] = []
    @State private var episodes: [MediaItem] = []
    @State private var channel: MediaItem?
    @State private var youtubeChromeVisible = true
    @State private var heroLock = HeroHeightLock()
    @AppStorage(HeroSizePreferences.storageKey) private var heroSizeRaw = HeroSizePreferences.compact.rawValue
    @AppStorage(TitlePageBackdropPreferences.enabledKey) private var titlePageBackdrop = true
    @State private var trailers: [TitleTrailer] = []
    @State private var extras: [TitleExtra] = []
    @State private var additionalParts: [MediaItem] = []
    @State private var showsIdentify = false
    @State private var showsEditMetadata = false
    @State private var related: [MediaItem] = []
    @State private var credits: [CreditPerson] = []
    @State private var collections: [ItemCollectionMembership] = []
    @State private var collectionMembers: [MediaItem] = []
    @State private var selectedSeasonID: String?
    @State private var scrolledEpisodeID: EpisodeCarouselCard.ID?
    @State private var isJumpingSeason = false
    @State private var isLoading = true
    @State private var hasLoadedDetail = false
    @State private var showsMoreInfo = false
    @State private var showsAboutPage = false
    @State private var moreInfo = TitleMoreInfo()
    @State private var playingItem: MediaItem?
    @State private var playingWebTrailer: TitleTrailer?
    @State private var theme = ThemeMediaController()
    @State private var loadedTheme: ThemeMedia?
    @State private var isOnScreen = false
    @State private var showsCollectionEditor = false
    @State private var showsPlayOnDevice = false
    @State private var showsSyncPlay = false
    @State private var showsRemoteImages = false
    @State private var showsDeleteConfirm = false
    @State private var viewingPhoto: MediaItem?
    @State private var errorMessage: String?
    @State private var downloadRemovalPrompt: DownloadRemovalPrompt?
    @State private var downloadRemovalItem: MediaItem?
    @State private var subtitleSearchItem: MediaItem?
    @State private var mediaStreamRevision = 0
    @State private var audioTracks: [MediaTrack]?
    @State private var subtitleTracks: [MediaTrack]?
    #if os(tvOS)
    @FocusState private var tvPlayFocused: Bool
    @State private var tvPlayExpanded = false
    @State private var tvActionsExpanded = false
    @FocusState private var tvMoreFocused: Bool
    #endif

    init(itemID: String, preview: MediaItem? = nil, focusEpisodeID: String? = nil, downloadsOnly: Bool = false) {
        self.itemID = itemID
        self.focusEpisodeID = focusEpisodeID
        self.downloadsOnly = downloadsOnly
        _item = State(initialValue: preview)
        _isLoading = State(initialValue: preview == nil)
    }

    init(item: MediaItem, downloadsOnly: Bool = false) {
        if item.isYouTube {
            self.init(itemID: item.id, preview: item, downloadsOnly: downloadsOnly)
        } else if let seriesID = item.seriesDetailItemID {
            self.init(
                itemID: seriesID,
                preview: item.seriesShowcasePreview(),
                focusEpisodeID: item.kind == .episode ? item.id : nil,
                downloadsOnly: downloadsOnly
            )
        } else {
            self.init(itemID: item.id, preview: item, downloadsOnly: downloadsOnly)
        }
    }

    /// The theme waits while something else plays or the app is in the background.
    private var themeIsPaused: Bool {
        session.pendingPlayerItem != nil || playingWebTrailer != nil || scenePhase != .active
    }

    var body: some View {
        page
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
            .presentsPlayerFromRoot($playingItem) {
                Task { await refreshPlaybackProgress() }
            }
            .onAppear {
                isOnScreen = true
                if let loadedTheme, !themeIsPaused {
                    theme.start(loadedTheme)
                }
            }
            .onDisappear {
                isOnScreen = false
                theme.stop()
            }
            .onChange(of: themeIsPaused) { _, paused in
                if paused {
                    theme.suspend()
                } else {
                    theme.resume()
                }
            }
            .fullScreenCover(item: $playingWebTrailer) { trailer in
                if let url = trailer.externalWatchURL {
                    TrailerSafariView(url: url)
                        .ignoresSafeArea()
                }
            }
            #if os(tvOS)
            .modifier(TVArtworkSource(url: item.flatMap { session.library?.artworkURL(for: $0, style: .portrait) }))
            #endif
            .zelefinTitlePage(isPresented: $showsCollectionEditor) {
                if let item {
                    CollectionEditSheet(item: item) {
                        showsCollectionEditor = false
                        Task { await refreshCollections() }
                    }
                    .zelefinSheetStores(session, downloads)
                }
            }
            .zelefinTitlePage(isPresented: $showsPlayOnDevice) {
                if let item {
                    PlayOnDeviceSheet(item: item) {
                        showsPlayOnDevice = false
                    }
                    .zelefinSheetStores(session, downloads)
                }
            }
            .zelefinTitlePage(isPresented: $showsSyncPlay) {
                if let item {
                    SyncPlayPlaySheet(item: item) {
                        showsSyncPlay = false
                    }
                    .zelefinSheetStores(session, downloads)
                }
            }
            .zelefinTitlePage(isPresented: $showsRemoteImages, onDismiss: {
                Task { await refreshFromServer() }
            }) {
                if let item {
                    RemoteImagePickerView(item: item) {
                        showsRemoteImages = false
                    }
                    .zelefinSheetStores(session, downloads)
                }
            }
            .zelefinTitlePage(isPresented: $showsIdentify, onDismiss: {
                Task { await refreshFromServer() }
            }) {
                if let item {
                    IdentifySheet(item: item) { showsIdentify = false }
                        .zelefinSheetStores(session, downloads)
                }
            }
            .zelefinTitlePage(isPresented: $showsEditMetadata, onDismiss: {
                Task { await refreshFromServer() }
            }) {
                if let item {
                    EditMetadataSheet(item: item) { showsEditMetadata = false }
                        .zelefinSheetStores(session, downloads)
                }
            }
            .fullScreenCover(item: $viewingPhoto) { photo in
                NavigationStack {
                    PhotoViewerView(item: photo)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                CloseButton { viewingPhoto = nil }
                            }
                        }
                }
                .zelefinSheetStores(session, downloads)
            }
            .alert(
                "Delete this title from the library?",
                isPresented: $showsDeleteConfirm
            ) {
                Button(AppLanguage.string("detail.delete_files", default: "Delete Files"), role: .destructive) {
                    Task { await deleteFromLibrary() }
                }
                Button(AppLanguage.string("common.cancel", default: "Cancel"), role: .cancel) {}
            } message: {
                Text(AppLanguage.string("detail.delete_files_message", default: "Jellyfin will remove this item and its files from the server. This cannot be undone."))
            }
            .zelefinTitlePage(isPresented: $showsMoreInfo) {
                if let item {
                    TitleMoreInfoView(item: item, info: moreInfo) {
                        showsMoreInfo = false
                    }
                    .zelefinSheetStores(session, downloads)
                    .presentationBackground(TitleMoreInfoView.sheetBackground)
                }
            }
            .zelefinTitlePage(isPresented: $showsAboutPage) {
                if let item {
                    TitleAboutPage(item: item) {
                        showsAboutPage = false
                    }
                    .zelefinSheetStores(session, downloads)
                    .presentationBackground(TitleMoreInfoView.sheetBackground)
                }
            }
            .alert(AppLanguage.string("settings.playback", default: "Playback"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .downloadRemovalConfirmation($downloadRemovalPrompt) {
                if let downloadRemovalItem {
                    downloads.removeDownloaded(item: downloadRemovalItem, account: session.session)
                }
                downloadRemovalItem = nil
            }
            .openSubtitlesSearch(item: $subtitleSearchItem)
            .onReceive(NotificationCenter.default.publisher(for: .zelefinSubtitlesSaved)) { notification in
                guard let savedID = notification.userInfo?[SubtitleCatalogRefresh.itemIDKey] as? String else {
                    return
                }
                Task { await refreshAfterSubtitleSave(savedItemID: savedID) }
            }
    }

    private var page: some View {
        GeometryReader { geo in
            let heroSize = detailHeroSize(in: geo)
            Group {
                if isLoading {
                    SkeletonDetail()
                } else if let item, item.isYouTube {
                    YouTubeDetailPage(
                        item: item,
                        channel: channel,
                        videos: episodes,
                        isLoadingVideos: !hasLoadedDetail,
                        onPlay: { playingItem = $0 },
                        onChangeItem: { self.item = $0 },
                        onChangeChannel: { channel = $0 },
                        onChangeVideos: { episodes = $0 },
                        chromeVisible: $youtubeChromeVisible
                    )
                } else if let item {
                    ScrollView(showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            hero(for: item, width: heroSize.width, height: heroLock.height(for: heroSize))

                            #if os(tvOS)
                            tvHeroDetails(for: item)
                            #endif

                            if item.kind == .collection {
                                collectionMemberSections(for: item)
                            }

                            if item.kind == .series, !seasons.isEmpty {
                                seasonsSection
                                    .padding(.top, 4)
                                    .padding(.bottom, 20)
                            } else if item.kind == .series, !hasLoadedDetail {
                                SkeletonEpisodes(width: wideCardWidth)
                                    .padding(.top, 4)
                                    .padding(.bottom, 20)
                            }

                            if !additionalParts.isEmpty {
                                additionalPartsSection
                                    .padding(.bottom, 20)
                            }

                            if !trailers.isEmpty {
                                trailersSection(for: item)
                                    .padding(.top, item.kind == .series ? 0 : 4)
                                    .padding(.bottom, 20)
                            }

                            if !extras.isEmpty {
                                extrasSection(for: item)
                                    .padding(.bottom, 20)
                            }

                            // Related titles and cast aren't known yet.
                            if !hasLoadedDetail, !downloadsOnly, related.isEmpty, credits.isEmpty {
                                SkeletonPosterRow()
                                    .padding(.bottom, 20)
                            }

                            if !related.isEmpty {
                                relatedSection
                                    .padding(.bottom, 20)
                            }

                            if !credits.isEmpty {
                                castSection
                                    .padding(.bottom, 20)
                            }

                            ForEach(collections) { membership in
                                collectionSection(membership)
                                    .padding(.bottom, 20)
                            }

                            if !TitleAboutCards.cards(for: item).isEmpty {
                                TitleAboutRow(item: item) {
                                    showsAboutPage = true
                                }
                                .padding(.bottom, 20)
                            }

                            TitleEnhancedExtras(item: item)

                            if !moreInfo.information.isEmpty {
                                TitleFactsSection(title: AppLanguage.string("detail.information", default: "Information"), rows: moreInfo.information)
                                    .padding(.bottom, 20)
                            }

                            if !moreInfo.languages.isEmpty {
                                TitleFactsSection(title: AppLanguage.string("detail.languages", default: "Languages"), rows: moreInfo.languages)
                                    .padding(.bottom, 20)
                            }

                            if !moreInfo.file.isEmpty {
                                TitleFactsSection(title: AppLanguage.string("detail.file", default: "File"), rows: moreInfo.file)
                                    .padding(.bottom, 20)
                            }
                        }
                        .padding(.bottom, 40)
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    #if os(tvOS)
                    // Pushed pages still inset scroll content under the top overscan; drop it
                    // so the hero starts on Home's top edge from Movies/Shows/Library too.
                    .contentMargins(.top, 0, for: .scrollContent)
                    .ignoresSafeArea(.container, edges: [.horizontal, .top])
                    #endif
                    .zelefinScrollEdgeHidden()
                    .zelefinPinnedBottomEdge()
                } else {
                    ContentUnavailableView(AppLanguage.string("detail.title_unavailable", default: "Title Unavailable"), systemImage: "film")
                }
            }
            .onAppear { heroLock.lock(heroSize) }
            .onChange(of: geo.size.width) { heroLock.lock(detailHeroSize(in: geo)) }
            .onChange(of: heroSizeRaw) {
                heroLock = HeroHeightLock()
                heroLock.lock(detailHeroSize(in: geo))
            }
        }
        .background {
            TitlePageBackdrop(
                url: item.flatMap { session.library?.backdropURL(for: $0) },
                placeholderURL: item.flatMap { session.library?.primaryURL(for: $0) },
                enabled: titlePageBackdrop
            )
        }
        #if os(tvOS)
        // Same measurement as Home: full page width and up to the top edge, so the hero art
        // matches the featured banner instead of sitting inside the TV safe margins.
        .ignoresSafeArea(.container, edges: [.horizontal, .top])
        .focusSection()
        // The top dock floats over this page's hero, as it does when opened from Home.
        .tvDockFloatsOverPage()
        .tvDockHidesAccessory()
        #else
        .ignoresSafeArea(edges: .top)
        #endif
        .zelefinPushedChrome(
            contentIgnoresTopSafeArea: true,
            hidesToolbarBackground: true,
            chromeVisible: item?.isYouTube != true || youtubeChromeVisible
        ) {
            if let item {
                detailTrailingChrome(for: item)
            }
        }
        .tint(.white)
        .onChange(of: itemID) { _, _ in
            youtubeChromeVisible = true
        }
        .onChange(of: item.flatMap { session.launchOptions(for: $0.id).mediaSourceID }) { _, _ in
            guard let item, item.kind == .movie || item.kind == .episode else { return }
            Task { await loadStreamTracks(for: item) }
        }
        .task { await load() }
    }

    /// Same container measure as Home so the artwork and copy share one vertical line.
    private func detailHeroSize(in geo: GeometryProxy) -> CGSize {
        HeroLayoutMetrics.containerSize(width: geo.size.width, layoutHeight: geo.size.height)
    }

    /// Everything a title can have done to it: the More menu's contents, and Apple TV's expanding row.
    @ViewBuilder
    private func detailActions(for item: MediaItem) -> some View {
        if item.isYouTube {
            YouTubeUserActions(
                item: item,
                channel: channel,
                onPlay: { playYouTube(item) },
                onChange: { self.item = $0 },
                onPlayElsewhere: session.isSiloServer ? nil : { showsPlayOnDevice = true },
                onSyncPlay: !session.supportsWatchTogether || !item.kind.usesVideoPlayer
                    ? nil
                    : { showsSyncPlay = true },
                onRefreshMetadata: session.isAdministrator
                    ? { Task { await refreshMetadata() } }
                    : nil
            )
        } else {
            TitleUserActions(
                item: item,
                onChange: { self.item = $0 },
                onCollections: session.isSiloServer || session.isEveyServer || item.kind == .collection ? nil : { showsCollectionEditor = true },
                onPlayElsewhere: session.isSiloServer ? nil : { showsPlayOnDevice = true },
                onSyncPlay: !session.supportsWatchTogether || !item.kind.usesVideoPlayer
                    ? nil
                    : { showsSyncPlay = true },
                onRefreshMetadata: session.isAdministrator
                    ? { Task { await refreshMetadata() } }
                    : nil,
                onRemoteImage: session.isAdministrator
                    ? { showsRemoteImages = true }
                    : nil,
                onDelete: session.isAdministrator && item.kind != .collection
                    ? { showsDeleteConfirm = true }
                    : nil,
                onIdentify: session.isAdministrator
                    ? { showsIdentify = true }
                    : nil,
                onEditMetadata: session.isAdministrator
                    ? { showsEditMetadata = true }
                    : nil
            )
            if item.kind == .movie || item.kind == .episode {
                Divider()
                TitlePlaybackMenus(
                    item: item,
                    audioTracks: audioTracks,
                    subtitleTracks: subtitleTracks,
                    streamRevision: mediaStreamRevision,
                    onAddSubtitles: { subtitleSearchItem = item }
                )
            }
        }
    }

    private func detailTrailingChrome(for item: MediaItem) -> some View {
        HStack(spacing: 8) {
            Menu {
                detailActions(for: item)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: ZelefinPillMetrics.height, height: ZelefinPillMetrics.height)
                    .contentShape(Circle())
            }
            .zelefinPosterButton()
            .zelefinLiquidGlassCircle()
            .accessibilityLabel(AppLanguage.string("common.more", default: "More"))
            DetailDownloadSharePill(item: item, seasons: seasons, episodes: episodes)
        }
    }

    private func hero(for item: MediaItem, width: CGFloat, height: CGFloat) -> some View {
        #if os(tvOS)
        tvHero(for: item, width: width, height: height)
        #else
        phoneHero(for: item, width: width, height: height)
        #endif
    }

    #if os(tvOS)
    /// Left-aligned like Home's featured banner: same art size, same copy margin, TV-sized Play.
    private func tvHero(for item: MediaItem, width: CGFloat, height: CGFloat) -> some View {
        let playbackItem = heroPlaybackItem(for: item)
        return ZStack(alignment: .bottomLeading) {
            Color.clear
            VStack(alignment: .leading, spacing: 20) {
                TitleLogo(
                    item: item,
                    maxHeight: 140,
                    fallbackFont: .system(size: 56, weight: .bold),
                    alignment: .leading
                )
                .frame(width: 520, alignment: .leading)
                .allowsHitTesting(false)

                HStack(spacing: 12) {
                    // The same spacing as Home's featured banner. A collection keeps its own line.
                    Text(item.kind == .collection ? detailMetadataLine(for: item) : item.heroMetadataLine)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(1)
                    if let rating = item.officialRating, !rating.isEmpty {
                        RatingBadge(rating: rating)
                    }
                }
                .allowsHitTesting(false)

                if let overview = item.overview, !overview.isEmpty {
                    SpoilerOverview(item: item) {
                        Text(overview)
                            .font(.system(size: 24))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(3)
                            .frame(width: 860, alignment: .leading)
                    }
                    .frame(width: 860, alignment: .leading)
                } else if !hasLoadedDetail {
                    SkeletonLines(width: 860)
                }

                // Same stack as Home's featured banner so the art reads the same size.
                tvPlayRow(for: playbackItem, title: item)
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, TVHomeLayout.margin)
            .padding(.bottom, 92)
        }
        .frame(width: width, height: height, alignment: .bottomLeading)
        .background(alignment: .top) {
            heroArtworkStack(for: item, width: width, height: height, tvLeadingScrim: true)
        }
        .focusSection()
        .defaultFocus($tvPlayFocused, true)
    }

    /// The round More button, which opens into one wide pill holding every action as an icon. The
    /// button stays the same view throughout, so it keeps focus while the pill grows around it.
    private func tvMorePill(for title: MediaItem) -> some View {
        HStack(spacing: 4) {
            tvMoreButton
            if tvActionsExpanded {
                // Scrolls only when a title has more actions than the screen can hold.
                ViewThatFits(in: .horizontal) {
                    tvActionIcons(for: title)
                    ScrollView(.horizontal, showsIndicators: false) {
                        tvActionIcons(for: title)
                    }
                }
            }
        }
        .padding(tvActionsExpanded ? 4 : 0)
        .background {
            if tvActionsExpanded {
                Capsule()
                    .fill(Color.black.opacity(0.55))
                    .overlay { Capsule().fill(Color.accentColor.opacity(0.08)) }
                    .overlay { Capsule().strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 2) }
            }
        }
        .focusSection()
    }

    private var tvMoreButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { tvActionsExpanded.toggle() }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 26, weight: .semibold))
                .frame(width: 64, height: tvActionsExpanded ? TVActionPill.height : 64)
                .modifier(TVAccentPill(washed: true, bare: tvActionsExpanded))
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .focused($tvMoreFocused)
        .accessibilityLabel(AppLanguage.string("common.more", default: "More"))
    }

    private func tvActionIcons(for title: MediaItem) -> some View {
        HStack(spacing: 4) {
            if moreInfo.hasDetails || !(title.overview?.isEmpty ?? true) {
                Button(AppLanguage.string("common.more_info", default: "More Info"), systemImage: "info.circle") {
                    showsMoreInfo = true
                }
            }
            detailActions(for: title)
        }
        .buttonStyle(TVActionPillStyle())
        .menuStyle(.button)
        .labelStyle(.iconOnly)
        .environment(\.zelefinInActionRow, true)
        // The page tints itself white, and a menu's label would take that for the accent.
        .tint(AccentPreferences.current)
        .frame(height: TVActionPill.height)
    }

    private func closeTVActions() {
        tvActionsExpanded = false
        tvMoreFocused = true
    }

    private func tvHeroDetails(for item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TitleSpecsRow(item: item)
            TitleDirectorsLine(people: credits, itemKind: item.kind)
        }
        .padding(.horizontal, TVHomeLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func tvPlayRow(for playbackItem: MediaItem, title: MediaItem) -> some View {
        let showsVersionPicker = title.kind != .series && title.kind != .season
            && (playbackItem.kind == .movie || playbackItem.kind == .episode)
        return HStack(spacing: 16) {
            // Play makes room while the actions are open.
            if tvActionsExpanded || title.kind == .book || playbackItem.kind == .collection {
                EmptyView()
            } else if title.kind == .photo {
                Button {
                    viewingPhoto = title
                } label: {
                    Label(AppLanguage.string("detail.view", default: "View"), systemImage: "photo")
                        .font(.system(size: 26, weight: .semibold))
                        .padding(.horizontal, 44)
                        .padding(.vertical, 16)
                        .modifier(TVAccentPill())
                }
                .buttonStyle(TVPlainButtonStyle())
                .focusEffectDisabled()
                .focused($tvPlayFocused)
            } else {
                TVResumePlayButton(item: playbackItem, focused: $tvPlayFocused, onExpandedChange: { tvPlayExpanded = $0 }) {
                    play($0, allowRelatedDownload: true)
                } label: {
                    TVPlayLabel(item: playbackItem)
                }

                if showsVersionPicker {
                    TitleVersionPicker(item: playbackItem, versions: session.mediaVersions[playbackItem.id] ?? [])
                }
            }

            if !tvPlayExpanded {
                tvMorePill(for: title)
            }
        }
        // Back closes the row first and puts focus back on the button that opened it.
        .onExitCommand(perform: tvActionsExpanded ? { closeTVActions() } : nil)
        .onChange(of: title.id) { _, _ in tvActionsExpanded = false }
        .task(id: playbackItem.id) {
            guard showsVersionPicker else { return }
            await session.loadVersions(for: playbackItem.id)
        }
    }
    #endif

    private func phoneHero(for item: MediaItem, width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 14) {
            TitleLogo(
                item: item,
                maxHeight: 72,
                fallbackFont: .largeTitle.bold(),
                alignment: .center
            )
            .frame(minHeight: 44)
            .shadow(color: .black.opacity(0.7), radius: 10, y: 1)

            Text(detailMetadataLine(for: item))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            playProgressRow(for: heroPlaybackItem(for: item))

            if let overview = item.overview, !overview.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    overviewBlock(overview, item: item)
                    TitleSpecsRow(item: item)
                    TitleDirectorsLine(people: credits, itemKind: item.kind)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if !hasLoadedDetail {
                        SkeletonLines()
                    }
                    TitleSpecsRow(item: item)
                    TitleDirectorsLine(people: credits, itemKind: item.kind)
                    if moreInfo.hasDetails {
                        moreInfoButton
                    }
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 24)
        .frame(width: width, height: height, alignment: .bottom)
        .background(alignment: .top) {
            heroArtworkStack(for: item, width: width, height: height, tvLeadingScrim: false)
        }
    }

    private func heroArtworkStack(for item: MediaItem, width: CGFloat, height: CGFloat, tvLeadingScrim: Bool) -> some View {
        let artHeight = TitlePageBackdropPreferences.heroArtHeight(height, enabled: titlePageBackdrop)
        return ZStack {
            HeroArtwork(
                url: session.library?.backdropURL(for: item),
                placeholderURL: session.library?.primaryURL(for: item),
                size: CGSize(width: width, height: artHeight)
            )

            if let player = theme.videoPlayer {
                ThemeVideoView(player: player) { theme.videoIsReady = true }
                    .frame(width: width, height: artHeight)
                    .clipped()
                    .opacity(theme.videoIsReady ? 1 : 0)
                    .animation(.easeInOut(duration: 0.6), value: theme.videoIsReady)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            LinearGradient(
                colors: [.black.opacity(0.5), .clear],
                startPoint: .top,
                endPoint: .center
            )

            TitleHeroBottomFade(enabled: titlePageBackdrop)

            if tvLeadingScrim {
                LinearGradient(
                    colors: [.black.opacity(0.8), .black.opacity(0.35), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
        .frame(width: width, height: artHeight)
        .titleHeroArtworkBlend(enabled: titlePageBackdrop)
        .zelefinHeroBackgroundExtension()
    }

    /// What Play starts: the next episode for a show, the next unwatched title for a collection.
    private func heroPlaybackItem(for item: MediaItem) -> MediaItem {
        guard item.kind == .collection else {
            return MediaItem.heroPlaybackItem(title: item, episodes: episodes)
        }
        let playable = collectionMembers.filter { [.movie, .episode, .unknown].contains($0.kind) }
        return MediaItem.preferredEpisode(in: playable) ?? item
    }

    private func detailMetadataLine(for item: MediaItem) -> String {
        if item.kind == .collection {
            return CollectionMemberGroup.metadataLine(for: item, members: collectionMembers)
        }
        var parts = [item.kindLabel]
        parts.append(contentsOf: Array(item.genres.prefix(2)))
        return parts.joined(separator: " · ")
    }

    private func playProgressRow(for playbackItem: MediaItem) -> some View {
        let title = item ?? playbackItem
        // A show picks per episode, from each episode's menu and the player.
        let showsVersionPicker = title.kind != .series && title.kind != .season
            && (playbackItem.kind == .movie || playbackItem.kind == .episode)
        return VStack(spacing: 10) {
            if title.kind == .book || playbackItem.kind == .collection {
                EmptyView()
            } else if title.kind == .photo {
                Button {
                    viewingPhoto = title
                } label: {
                    Label(AppLanguage.string("detail.view", default: "View"), systemImage: "photo")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 175, height: 45)
                        .background(Color.white, in: Capsule())
                }
                .zelefinPosterButton()
            } else {
                HStack(spacing: 10) {
                    playProgressButton(for: playbackItem, allowRelatedDownload: true)
                    if showsVersionPicker {
                        TitleVersionPicker(item: playbackItem, versions: session.mediaVersions[playbackItem.id] ?? [])
                    }
                }
            }
            DownloadStatusBanner(item: title)
        }
        .task(id: playbackItem.id) {
            guard showsVersionPicker else { return }
            await session.loadVersions(for: playbackItem.id)
        }
    }

    private func playProgressButton(for item: MediaItem, allowRelatedDownload: Bool = false) -> some View {
        Button {
            play(item, allowRelatedDownload: allowRelatedDownload)
        } label: {
            HStack(spacing: PlayButtonLayout.spacing) {
                Image(systemName: "play.fill")
                    .font(PlayButtonLayout.iconFont)
                    .frame(width: PlayButtonLayout.iconWidth)

                CapsuleProgressBar(
                    progress: item.progress,
                    width: PlayButtonLayout.progressWidth,
                    height: PlayButtonLayout.progressHeight
                )

                playButtonLabel(for: item)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, PlayButtonLayout.horizontalPadding)
            .frame(width: 175, height: 45)
            .background(Color.white, in: Capsule())
        }
        .zelefinPosterButton()
        .accessibilityLabel(item.playbackPosition > 5 ? "Resume" : AppLanguage.string("common.play", default: "Play"))
        .accessibilityValue(item.playActionDurationLabel ?? "")
    }

    @ViewBuilder
    private func playButtonLabel(for item: MediaItem) -> some View {
        Text(item.playActionDurationLabel ?? AppLanguage.string("common.play", default: "Play"))
            .font(PlayButtonLayout.labelFont)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    private enum PlayButtonLayout {
        static let spacing: CGFloat = 8
        static let iconFont: Font = .body.weight(.bold)
        static let iconWidth: CGFloat = 10
        static let progressWidth: CGFloat = 55
        static let progressHeight: CGFloat = 7
        static let labelFont: Font = .subheadline.weight(.semibold)
        static let horizontalPadding: CGFloat = 12
        static let minWidth: CGFloat = 175
        static let height: CGFloat = 45
    }

    private func overviewBlock(_ overview: String, item: MediaItem) -> some View {
        SpoilerOverview(item: item) {
            overviewText(overview, item: item)
        }
    }

    private func overviewText(_ overview: String, item: MediaItem) -> some View {
        let concealed = SpoilerProtection.isConcealed(item) || SpoilerReveal.shared.isPending(item.id)
        let showMore = !concealed && showsOverviewMore(overview)
        return ZStack(alignment: .bottomTrailing) {
            Text(overview)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.88))
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, showMore ? 56 : 0)
                .titleOverviewMoreMask(enabled: titlePageBackdrop && showMore, reserve: 56)

            if showMore {
                HStack(spacing: 0) {
                    TitleOverviewMoreFade()
                    moreInfoButton
                }
            }
        }
    }

    private var moreInfoButton: some View {
        Button {
            showsMoreInfo = true
        } label: {
            Text(AppLanguage.string("detail.more_caps", default: "MORE"))
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .clipShape(Capsule())
        }
        .zelefinPosterButton()
        .accessibilityLabel(AppLanguage.string("detail.more_information", default: "More information"))
    }

    private func showsOverviewMore(_ overview: String) -> Bool {
        overview.count > 90 || moreInfo.hasDetails
    }

    private var selectedSeasonTitle: String {
        seasons.first(where: { $0.id == selectedSeasonID })?.seasonMenuTitle ?? "Season"
    }

    private var episodeStrip: [EpisodeCarouselCard] {
        EpisodeCarousel.cards(seasons: seasons, episodes: episodes)
    }

    private var seasonsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Menu {
                ForEach(seasons) { season in
                    Button(season.seasonMenuTitle) {
                        selectSeason(season)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedSeasonTitle)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white.opacity(0.55))
                    #if os(tvOS)
                    // Full width so the remote can reach the picker from any card below it.
                    Spacer(minLength: 0)
                    #endif
                }
                // The season menu opens as wide as this label, so elsewhere it hugs its text.
                .padding(.horizontal, DetailRowLayout.inset)
                .contentShape(Rectangle())
            }
            .zelefinTextLinkButton()
            .accessibilityLabel(selectedSeasonTitle)
            .accessibilityHint(AppLanguage.string("ui.choose_a_season", default: "Choose a season"))

            if !episodeStrip.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DetailRowLayout.spacing) {
                        ForEach(episodeStrip) { card in
                            ZStack(alignment: .bottomTrailing) {
                                if card.episode.isUnreleasedEpisode {
                                    EpisodeShowcaseCard(
                                        item: card.episode,
                                        imageURL: session.library?.primaryURL(for: card.episode, maxHeight: 480),
                                        showsOverflowIcon: false,
                                        width: wideCardWidth
                                    )
                                } else {
                                Button {
                                    if SpoilerProtection.uncoverIfNeeded(card.episode) { return }
                                    play(card.episode)
                                } label: {
                                    EpisodeShowcaseCard(
                                        item: card.episode,
                                        imageURL: session.library?.primaryURL(for: card.episode, maxHeight: 480),
                                        showsOverflowIcon: false,
                                        width: wideCardWidth
                                    )
                                }
                                .zelefinPosterButton(artworkAspect: 16 / 9)
                                }

                                #if !os(tvOS)
                                if !card.episode.isUnreleasedEpisode {
                                PlaybackQueueOverflowButton(
                                    item: card.episode,
                                    context: .episode,
                                    onPlay: { play(card.episode) },
                                    onDidChange: { Task { await refreshPlaybackProgress() } },
                                    labelOpacity: 0.72,
                                    usesCardChrome: false
                                )
                                .padding(.trailing, 2)
                                .padding(.bottom, 2)
                                }
                                #endif
                            }
                            .frame(width: episodeCardSize.width, height: episodeCardSize.height)
                            .accessibilityHidden(card.copy != EpisodeCarousel.homeCopy)
                        }
                    }
                    .scrollTargetLayout()
                }
                .frame(height: episodeCardSize.height)
                .contentMargins(.horizontal, DetailRowLayout.inset, for: .scrollContent)
                #if os(tvOS)
                .scrollClipDisabled()
                .focusSection()
                #endif
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $scrolledEpisodeID)
                .onChange(of: scrolledEpisodeID) { _, newValue in
                    handleEpisodeScroll(newValue)
                }
                .onScrollPhaseChange { _, phase in
                    guard phase == .idle else { return }
                    isJumpingSeason = false
                    recenterLoopIfNeeded()
                }
                .onAppear {
                    if scrolledEpisodeID == nil {
                        syncCarouselPosition(forceSeasonStart: true)
                    }
                }
            }
        }
    }

    private var additionalPartsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: AppLanguage.string("ui.additional_parts", default: "Additional Parts"), showsChevron: false)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: DetailRowLayout.spacing) {
                    ForEach(additionalParts) { part in
                        Button {
                            play(part)
                        } label: {
                            TrailerLandscapeCard(
                                title: part.name,
                                caption: "Part",
                                imageURL: session.library?.artworkURL(for: part, style: .replayLandscape)
                                    ?? session.library?.backdropURL(for: part),
                                width: wideCardWidth
                            )
                        }
                        .zelefinPosterButton()
                    }
                }
                .padding(.horizontal, DetailRowLayout.inset)
            }
            .frame(height: landscapeCardHeight)
        }
    }

    private func trailersSection(for item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                TrailerListView(
                    trailers: trailers,
                    thumbnailURL: { thumbnailURL(for: $0, title: item) },
                    onPlay: playTrailer
                )
            } label: {
                SectionHeader(title: AppLanguage.string("detail.trailers", default: "Trailers"))
            }
            .zelefinTextLinkButton()

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: DetailRowLayout.spacing) {
                    ForEach(trailers) { trailer in
                        Button {
                            playTrailer(trailer)
                        } label: {
                            TrailerLandscapeCard(
                                title: trailer.title,
                                caption: trailer.caption,
                                imageURL: thumbnailURL(for: trailer, title: item),
                                width: wideCardWidth
                            )
                        }
                        .zelefinPosterButton()
                    }
                }
                .padding(.horizontal, DetailRowLayout.inset)
            }
            .frame(height: landscapeCardHeight)
        }
    }

    private func extrasSection(for item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: AppLanguage.string("ui.extras", default: "Extras"), showsChevron: false)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: DetailRowLayout.spacing) {
                    ForEach(extras) { extra in
                        Button {
                            play(extra.item)
                        } label: {
                            TrailerLandscapeCard(
                                title: extra.title,
                                caption: extra.caption,
                                imageURL: session.library?.artworkURL(for: extra.item, style: .replayLandscape)
                                    ?? session.library?.backdropURL(for: extra.item)
                                    ?? session.library?.backdropURL(for: item),
                                width: wideCardWidth
                            )
                        }
                        .zelefinPosterButton()
                    }
                }
                .padding(.horizontal, DetailRowLayout.inset)
            }
            .frame(height: landscapeCardHeight)
        }
    }

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                SectionGridView(
                    section: HomeSection(id: "related", title: AppLanguage.string("detail.related", default: "Related"), style: .portrait, items: related)
                )
            } label: {
                SectionHeader(title: AppLanguage.string("detail.related", default: "Related"))
            }
            .zelefinTextLinkButton()

            posterScroller(related)
        }
    }

    private var castSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                CastCrewListView(people: credits)
            } label: {
                SectionHeader(title: AppLanguage.string("detail.cast_crew", default: "Cast & Crew"))
            }
            .zelefinTextLinkButton()

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: DetailRowLayout.spacing) {
                    ForEach(credits, id: \.self) { person in
                        NavigationLink {
                            PersonDetailView(
                                personID: person.id,
                                name: person.name,
                                imageTag: person.imageTag,
                                imageURL: person.imageURL
                            )
                        } label: {
                            CastMemberCard(
                                person: person,
                                imageURL: person.portraitURL(library: session.library),
                                width: DetailRowLayout.cardWidth(fitting: 10, in: rowWidth)
                            )
                        }
                        .zelefinCastButton()
                    }
                }
                .padding(.horizontal, DetailRowLayout.inset)
            }
            #if os(tvOS)
            .scrollClipDisabled()
            .focusSection()
            #endif
        }
    }

    /// A collection's titles in release order, one row per kind. Each header opens the full grid
    /// with sorting and filters.
    private func collectionMemberSections(for collection: MediaItem) -> some View {
        ForEach(CollectionMemberGroup.groups(from: collectionMembers)) { group in
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink {
                    CatalogGridView(title: collection.browsingCardTitle, query: .parent(collection.id))
                } label: {
                    SectionHeader(title: group.title)
                }
                .zelefinTextLinkButton()

                posterScroller(group.items)
            }
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
    }

    private func collectionSection(_ membership: ItemCollectionMembership) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                LibraryItemRoute(item: membership.collection)
            } label: {
                SectionHeader(title: collections.count > 1 ? membership.collection.browsingCardTitle : AppLanguage.string("detail.collection", default: "Collection"))
            }
            .zelefinTextLinkButton()

            posterScroller(membership.items)
        }
    }

    private func posterScroller(_ items: [MediaItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: DetailRowLayout.spacing) {
                ForEach(items) { item in
                    NavigationLink {
                        LibraryItemRoute(item: item)
                    } label: {
                        PortraitPoster(
                            item: item,
                            imageURL: session.library?.primaryURL(for: item),
                            size: rowPosterSize
                        )
                    }
                    .zelefinPosterButton()
                }
            }
            .padding(.horizontal, DetailRowLayout.inset)
        }
        .frame(height: rowPosterSize?.height ?? PosterMetrics.portraitSize.height * sidebarLayout.scale)
    }

    /// Five episode, trailer or extra cards across the Mac's visible width; nil keeps the phone sizes.
    private var wideCardWidth: CGFloat? {
        DetailRowLayout.cardWidth(fitting: 5, in: rowWidth)
    }

    private var rowWidth: CGFloat {
        pageWidth > 1 ? pageWidth : sidebarLayout.contentWidth
    }

    private var episodeCardSize: CGSize {
        wideCardWidth.map(PosterMetrics.episodeCardSize(width:))
            ?? PosterMetrics.episodeCardSize.scaled(by: sidebarLayout.scale)
    }

    private var landscapeCardHeight: CGFloat {
        wideCardWidth.map { ($0 * 9 / 16).rounded() } ?? PosterMetrics.landscapeSize.height * sidebarLayout.scale
    }

    /// Eight related posters across the Mac's visible width.
    private var rowPosterSize: CGSize? {
        DetailRowLayout.cardWidth(fitting: 8, in: rowWidth).map { CGSize(width: $0, height: ($0 * 1.5).rounded()) }
    }

    private func thumbnailURL(for trailer: TitleTrailer, title: MediaItem) -> URL? {
        if let url = trailer.thumbnailURL {
            return url
        }
        if let local = trailer.jellyfinItem {
            return session.library?.artworkURL(for: local, style: .replayLandscape)
                ?? session.library?.backdropURL(for: local)
        }
        return session.library?.backdropURL(for: title)
    }

    private func playTrailer(_ trailer: TitleTrailer) {
        if let local = trailer.jellyfinItem {
            play(local)
            return
        }
        playingWebTrailer = trailer
    }

    private func loadStreamTracks(for item: MediaItem) async {
        let version = session.launchOptions(for: item.id).mediaSourceID
        let fetched = await session.library?.streamTracks(for: item.id, mediaSourceID: version)
        audioTracks = fetched?.audio ?? []
        subtitleTracks = fetched?.subtitles ?? []
    }

    private func load() async {
        if hasLoadedDetail { return }
        if downloadsOnly {
            await loadDownloadsDetail()
            hasLoadedDetail = true
            return
        }
        guard session.library != nil else { return }

        if let snapshot = session.cachedItemDetail(itemID: itemID) {
            apply(snapshot)
            applyFocusedEpisode()
            isLoading = false
        } else if item != nil {
            isLoading = false
        }
        await refreshFromServer()
        hasLoadedDetail = true
    }

    /// The Downloaded page's detail: the same layout, but just the title and its downloaded episodes,
    /// and no online-only sections. Works offline — a live library only sharpens the season/episode
    /// data and the hero metadata when it's reachable.
    private func loadDownloadsDetail() async {
        if let snapshot = session.cachedItemDetail(itemID: itemID) {
            item = snapshot.item
            seasons = MediaItem.orderedSeasons(snapshot.seasons)
            episodes = MediaItem.orderedShowEpisodes(snapshot.episodes, seasons: seasons)
            credits = snapshot.credits
            UnstartedShows.shared.recordCached(show: snapshot.item.id, episodes: episodes)
        }
        if let library = session.library {
            if let loaded = try? await library.item(id: itemID) { item = loaded }
            if let loaded = item {
                if loaded.kind == .series {
                    async let fetchedSeasons = library.seasons(seriesID: itemID)
                    async let fetchedEpisodes = library.episodes(seriesID: itemID)
                    async let fetchedCredits = library.credits(for: loaded)
                    let loadedSeasons = MediaItem.orderedSeasons((try? await fetchedSeasons) ?? [])
                    let loadedEpisodes = MediaItem.orderedShowEpisodes(
                        (try? await fetchedEpisodes) ?? [],
                        seasons: loadedSeasons
                    )
                    if !loadedSeasons.isEmpty { seasons = loadedSeasons }
                    if !loadedEpisodes.isEmpty { episodes = loadedEpisodes }
                    UnstartedShows.shared.record(show: loaded.id, episodes: loadedEpisodes)
                    credits = Self.keepingCastPhotos(await fetchedCredits, from: credits)
                } else {
                    credits = Self.keepingCastPhotos(await library.credits(for: loaded), from: credits)
                }
                Task { await fillCastPhotos(library: library, for: itemID) }
            }
        }
        applyDownloadsFilter()
        isLoading = false
    }

    /// Keep only the episodes that are downloaded, reusing the real season objects when they loaded
    /// (online or cached) and falling back to the downloaded items themselves when offline.
    private func applyDownloadsFilter() {
        let records = downloads.libraryRow(id: itemID, account: session.session)?.records ?? []
        let downloadedIDs = Set(records.map(\.item.id))
        var kept = episodes.filter { downloadedIDs.contains($0.id) }
        if kept.isEmpty {
            // Unique by id — a rebuild mid-transfer could have written the same episode twice.
            var seen = Set<String>()
            kept = records.map(\.item).filter { seen.insert($0.id).inserted }
        }
        let keptSeasonNumbers = Set(kept.compactMap(\.seasonIndex))
        var filteredSeasons = seasons.filter { season in
            season.resolvedSeasonNumber.map { keptSeasonNumbers.contains($0) } ?? false
        }
        // Offline with no cached seasons: build season rows from the downloaded episodes.
        if filteredSeasons.isEmpty, !records.isEmpty {
            filteredSeasons = DownloadSeasonLayout.groups(from: records).map { group in
                MediaItem(
                    id: "\(itemID)-season-\(group.id)",
                    name: group.title,
                    kind: .season,
                    overview: nil,
                    year: nil,
                    runtime: nil,
                    officialRating: nil,
                    genres: [],
                    seriesName: item?.name ?? item?.seriesName,
                    seasonIndex: group.seasonIndex,
                    episodeIndex: nil,
                    playbackPosition: 0,
                    unplayedCount: nil,
                    isPlayed: false,
                    primaryImageTag: nil,
                    thumbImageTag: nil,
                    backdropImageTag: nil,
                    backdropImageTags: [],
                    logoImageTag: nil,
                    parentBackdropItemID: itemID,
                    parentThumbItemID: itemID,
                    parentThumbImageTag: nil,
                    parentLogoItemID: nil,
                    parentLogoImageTag: nil,
                    seriesThumbImageTag: nil,
                    seriesID: itemID,
                    imageItemID: nil,
                    queueKind: .nextUp,
                    videoRange: .sdr,
                    audioFormat: .unknown
                )
            }
        }
        seasons = filteredSeasons
        episodes = MediaItem.orderedShowEpisodes(kept, seasons: filteredSeasons)
        selectedSeasonID = filteredSeasons.first?.id
        scrolledEpisodeID = EpisodeCarousel.homePosition(
            seasonID: selectedSeasonID,
            seasons: seasons,
            episodes: episodes
        )
    }

    private func apply(_ snapshot: ItemDetailSnapshot) {
        item = snapshot.item
        trailers = snapshot.trailers
        extras = snapshot.extras
        related = snapshot.related
        credits = snapshot.credits
        collections = snapshot.collections
        seasons = MediaItem.orderedSeasons(snapshot.seasons)
        episodes = MediaItem.orderedShowEpisodes(snapshot.episodes, seasons: seasons)
        if snapshot.item.kind == .series {
            UnstartedShows.shared.recordCached(show: snapshot.item.id, episodes: episodes)
        }
        selectedSeasonID = snapshot.selectedSeasonID
        if scrolledEpisodeID == nil {
            scrolledEpisodeID = EpisodeCarousel.homePosition(
                seasonID: selectedSeasonID,
                seasons: seasons,
                episodes: episodes
            )
        }
    }

    private func persistSnapshot() {
        guard !downloadsOnly else { return }
        guard let item else { return }
        session.persistItemDetail(
            item: item,
            trailers: trailers,
            extras: extras,
            related: related,
            credits: credits,
            collections: collections,
            seasons: seasons,
            episodes: episodes,
            selectedSeasonID: selectedSeasonID
        )
    }

    /// A fresh title read drops person tags the cached copy already learned; keep those so
    /// the cast row never blanks between loads.
    private static func keepingCastPhotos(_ fresh: [CreditPerson], from cached: [CreditPerson]) -> [CreditPerson] {
        let known = Dictionary(
            cached.filter { !($0.imageTag ?? "").isEmpty }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard !known.isEmpty else { return fresh }
        return fresh.map { person in
            guard (person.imageTag ?? "").isEmpty, let hit = known[person.id] else { return person }
            return Self.person(person, withPhotoFrom: hit)
        }
    }

    /// A title lists a person without a Primary tag until Jellyfin has refreshed that person.
    /// Reading the person item is what makes Jellyfin fetch the portrait on demand, so this does
    /// what tapping each cast member used to do and fills the row in as each batch lands.
    private func fillCastPhotos(library: any LibraryServing, for titleID: String) async {
        let missing = credits.filter { ($0.imageTag ?? "").isEmpty && $0.imageURL == nil && !$0.id.isEmpty }
        guard !missing.isEmpty else { return }
        var found: [String: CreditPerson] = [:]
        let ids = missing.map(\.id)
        var start = 0
        while start < ids.count, itemID == titleID {
            let batch = ids[start ..< min(start + 6, ids.count)]
            start += batch.count
            var changed = false
            await withTaskGroup(of: CreditPerson?.self) { group in
                for id in batch {
                    group.addTask { await library.person(id: id) }
                }
                for await profile in group {
                    guard let profile, !(profile.imageTag ?? "").isEmpty else { continue }
                    found[profile.id] = profile
                    changed = true
                }
            }
            guard changed, itemID == titleID else { continue }
            credits = credits.map { person in
                guard (person.imageTag ?? "").isEmpty, let hit = found[person.id] else { return person }
                return Self.person(person, withPhotoFrom: hit)
            }
            persistSnapshot()
        }
    }

    private static func person(_ person: CreditPerson, withPhotoFrom profile: CreditPerson) -> CreditPerson {
        CreditPerson(
            id: person.id,
            name: person.name,
            roleLabel: person.roleLabel,
            imageTag: profile.imageTag ?? person.imageTag,
            rank: person.rank,
            overview: person.overview ?? profile.overview,
            birthYear: person.birthYear ?? profile.birthYear,
            imageURL: profile.imageURL ?? person.imageURL
        )
    }

    /// Theme song and video, when the user turned them on in Settings → Playback and Jellyfin has them.
    private func loadTheme(library: any LibraryServing, for loaded: MediaItem) async {
        guard PlaybackPreferences.themeSongsEnabled || PlaybackPreferences.themeVideosEnabled else { return }
        let media = await library.themeMedia(for: loaded.id)
        guard !media.isEmpty, media != loadedTheme else { return }
        loadedTheme = media
        guard isOnScreen, !themeIsPaused else { return }
        theme.start(media)
    }

    private func refreshFromServer() async {
        guard let library = session.library else { return }
        do {
            let loaded = try await library.item(id: itemID)
            item = loaded
            moreInfo = await library.titleMoreInfo(for: loaded)
            isLoading = false

            if loaded.kind == .collection {
                Task { await loadTheme(library: library, for: loaded) }
                await loadCollection(library: library, collection: loaded)
                return
            }

            await loadStreamTracks(for: loaded)

            if loaded.isYouTube {
                await loadYouTubeDetail(library: library, loaded: loaded)
                persistSnapshot()
                return
            }

            Task { await loadTheme(library: library, for: loaded) }
            async let fetchedTrailers = library.trailers(for: loaded)
            async let fetchedExtras = library.specialFeatures(for: loaded.id)
            async let fetchedThemes = library.themeVideos(for: loaded.id)
            async let fetchedRelated = library.similarItems(for: loaded)
            async let fetchedCredits = library.credits(for: loaded)

            if loaded.kind == .series {
                async let fetchedSeasons = library.seasons(seriesID: loaded.id)
                async let fetchedEpisodes = library.episodes(seriesID: loaded.id)
                let loadedSeasons = MediaItem.orderedSeasons((try? await fetchedSeasons) ?? [])
                let loadedEpisodes = MediaItem.orderedShowEpisodes(
                    (try? await fetchedEpisodes) ?? [],
                    seasons: loadedSeasons
                )
                seasons = loadedSeasons
                if selectedSeasonID == nil || !loadedSeasons.contains(where: { $0.id == selectedSeasonID }) {
                    selectedSeasonID = loadedSeasons.first?.id
                }
                episodes = loadedEpisodes
                UnstartedShows.shared.record(show: loaded.id, episodes: loadedEpisodes)
                applyFocusedEpisode()
                syncCarouselPosition(forceSeasonStart: scrolledEpisodeID == nil)
                persistSnapshot()
                await fillSeriesMedia(library: library, title: loaded)
            } else {
                seasons = []
                episodes = []
                selectedSeasonID = nil
                scrolledEpisodeID = nil
            }

            related = await fetchedRelated
            credits = Self.keepingCastPhotos(await fetchedCredits, from: credits)
            persistSnapshot()
            Task { await fillCastPhotos(library: library, for: loaded.id) }

            trailers = await fetchedTrailers
            persistSnapshot()

            var extrasList = await fetchedExtras
            // With Theme Videos on they play as the backdrop, so they are not listed again here.
            let themes = PlaybackPreferences.themeVideosEnabled ? [] : await fetchedThemes
            if PlaybackPreferences.themeVideosEnabled {
                extrasList.removeAll { $0.caption == ItemMapper.themeVideoCaption }
            }
            let extraIDs = Set(extrasList.map(\.id))
            extrasList.append(contentsOf: themes.filter { !extraIDs.contains($0.id) })
            extras = extrasList
            persistSnapshot()

            additionalParts = await library.additionalParts(for: loaded.id)
            persistSnapshot()

            collections = await library.collections(containing: loaded.id)
            persistSnapshot()
        } catch {
            if item == nil {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }

    private func fillSeriesMedia(library: any LibraryServing, title: MediaItem) async {
        guard moreInfo.needsEpisodeMedia else { return }
        let hero = MediaItem.heroPlaybackItem(title: title, episodes: episodes)
        guard hero.kind == .episode, hero.id != title.id else { return }
        guard let episode = try? await library.item(id: hero.id) else { return }
        moreInfo = moreInfo.mergingMedia(from: episode)
    }

    private func refreshPlaybackProgress() async {
        guard let library = session.library else { return }
        guard let loaded = try? await library.item(id: itemID) else { return }
        item = loaded
        if loaded.kind == .collection {
            collectionMembers = await Self.members(of: loaded, library: library) ?? collectionMembers
        } else if loaded.isYouTube {
            await loadYouTubeVideos(library: library, loaded: loaded)
        } else if loaded.kind == .series {
            let fetched = (try? await library.episodes(seriesID: loaded.id)) ?? []
            episodes = MediaItem.orderedShowEpisodes(fetched, seasons: seasons)
            UnstartedShows.shared.record(show: loaded.id, episodes: episodes)
            if downloadsOnly { applyDownloadsFilter() }
        }
        persistSnapshot()
    }

    /// Jellyfin's BoxSet item gives the hero; its children, in release order, fill the rows.
    private func loadCollection(library: any LibraryServing, collection: MediaItem) async {
        collectionMembers = await Self.members(of: collection, library: library) ?? collectionMembers
        credits = Self.keepingCastPhotos(await library.credits(for: collection), from: credits)
        persistSnapshot()
    }

    private static func members(of collection: MediaItem, library: any LibraryServing) async -> [MediaItem]? {
        var query = CatalogBrowseQuery.default
        query.sort = .releaseDate
        return try? await library.items(parentID: collection.id, query: query, onPage: nil)
    }

    private func loadYouTubeDetail(library: any LibraryServing, loaded: MediaItem) async {
        let channelID = loaded.kind == .series ? loaded.id : loaded.seriesID
        if loaded.kind == .series {
            channel = loaded
        } else if let channelID {
            channel = try? await library.item(id: channelID)
        } else {
            channel = nil
        }
        await loadYouTubeVideos(library: library, loaded: loaded)
        seasons = []
        selectedSeasonID = nil
        scrolledEpisodeID = nil
        trailers = []
        extras = []
        related = []
        credits = []
        additionalParts = []
        collections = []
    }

    private func loadYouTubeVideos(library: any LibraryServing, loaded: MediaItem) async {
        let channelID = loaded.kind == .series ? loaded.id : loaded.seriesID
        guard let channelID else {
            episodes = []
            return
        }
        let fetched = (try? await library.episodes(seriesID: channelID)) ?? []
        episodes = MediaItem.orderedYouTubeVideos(fetched)
    }

    private func playYouTube(_ item: MediaItem) {
        if item.kind == .series {
            let resume = episodes.first(where: \.showsResumeProgress)
            playingItem = resume ?? episodes.first ?? item
            return
        }
        playingItem = item
    }

    private func refreshCollections() async {
        guard let library = session.library else { return }
        collections = await library.collections(containing: itemID)
        persistSnapshot()
    }

    private func refreshAfterSubtitleSave(savedItemID: String) async {
        guard SubtitleCatalogRefresh.shouldRefreshDetail(
            detailItemID: itemID,
            episodeIDs: episodes.map(\.id),
            savedItemID: savedItemID
        ) else { return }
        guard let library = session.library else { return }

        if savedItemID == itemID {
            if let loaded = try? await library.item(id: itemID) {
                item = loaded
            }
        } else if let index = episodes.firstIndex(where: { $0.id == savedItemID }) {
            if let loaded = try? await library.item(id: savedItemID) {
                episodes[index] = loaded
            }
        }
        mediaStreamRevision += 1
        persistSnapshot()
    }

    private func applyFocusedEpisode() {
        guard let focusEpisodeID, episodes.contains(where: { $0.id == focusEpisodeID }) else { return }
        if let seasonID = EpisodeCarousel.seasonID(for: focusEpisodeID, in: episodeStrip) {
            selectedSeasonID = seasonID
        }
        scrolledEpisodeID = EpisodeCarousel.position(episodeID: focusEpisodeID)
    }

    private func selectSeason(_ season: MediaItem) {
        selectedSeasonID = season.id
        guard let position = EpisodeCarousel.homePosition(
            seasonID: season.id,
            seasons: seasons,
            episodes: episodes
        ) else { return }
        isJumpingSeason = true
        withAnimation(.smooth(duration: 0.5)) {
            scrolledEpisodeID = position
        }
        persistSnapshot()
    }

    private func jumpToSeasonStart(_ seasonID: String) {
        guard let position = EpisodeCarousel.homePosition(
            seasonID: seasonID,
            seasons: seasons,
            episodes: episodes
        ) else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scrolledEpisodeID = position
        }
    }

    private func syncCarouselPosition(forceSeasonStart: Bool) {
        let strip = episodeStrip
        if forceSeasonStart {
            jumpToSeasonStart(selectedSeasonID ?? seasons.first?.id ?? "")
            return
        }
        if let scrolledEpisodeID, strip.contains(where: { $0.id == scrolledEpisodeID }) {
            return
        }
        if let scrolledEpisodeID,
           strip.contains(where: { $0.copy == EpisodeCarousel.homeCopy && $0.episode.id == scrolledEpisodeID.episodeID }) {
            self.scrolledEpisodeID = EpisodeCarouselCard.ID(
                copy: EpisodeCarousel.homeCopy,
                episodeID: scrolledEpisodeID.episodeID
            )
            return
        }
        jumpToSeasonStart(selectedSeasonID ?? seasons.first?.id ?? "")
    }

    private func handleEpisodeScroll(_ id: EpisodeCarouselCard.ID?) {
        guard let id else { return }
        if let seasonID = EpisodeCarousel.seasonID(for: id.episodeID, in: episodeStrip),
           selectedSeasonID != seasonID {
            selectedSeasonID = seasonID
        }
    }

    private func recenterLoopIfNeeded() {
        guard !isJumpingSeason, let id = scrolledEpisodeID,
              let recentered = EpisodeCarousel.recentered(id)
        else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scrolledEpisodeID = recentered
        }
        persistSnapshot()
    }

    private func play(_ item: MediaItem, allowRelatedDownload: Bool = false) {
        if item.kind == .photo {
            viewingPhoto = item
            return
        }
        if session.playIfSyncPlay(item) { return }
        if let local = downloads.playableItem(
            for: item,
            allowRelated: allowRelatedDownload,
            account: session.session
        ) {
            playingItem = local
            return
        }
        playingItem = item
    }

    private func refreshMetadata() async {
        guard let item else { return }
        do {
            try await session.library?.refreshItemMetadata(itemID: item.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteFromLibrary() async {
        guard let item else { return }
        do {
            try await session.library?.deleteLibraryItem(itemID: item.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

}

extension PlaybackPlan: Identifiable {
    var id: String { item.id }
}

private struct TrailerListView: View {
    let trailers: [TitleTrailer]
    let thumbnailURL: (TitleTrailer) -> URL?
    let onPlay: (TitleTrailer) -> Void

    var body: some View {
        ScrollView(showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(trailers) { trailer in
                    Button {
                        onPlay(trailer)
                    } label: {
                        TrailerLandscapeCard(
                            title: trailer.title,
                            caption: trailer.caption,
                            imageURL: thumbnailURL(trailer)
                        )
                    }
                    .zelefinPosterButton()
                }
            }
            .padding(16)
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .navigationTitle(AppLanguage.string("detail.trailers", default: "Trailers"))
        .navigationBarTitleDisplayMode(.inline)
        #if !os(tvOS)
        .navigationBarBackButtonHidden(false)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Color.zelefinPage, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }
}

private struct CastCrewListView: View {
    @Environment(SessionStore.self) private var session
    let people: [CreditPerson]

    var body: some View {
        ScrollView(showsIndicators: true) {
            #if os(tvOS)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 36), count: 6),
                spacing: 44
            ) {
                ForEach(people, id: \.self) { person in
                    NavigationLink {
                        PersonDetailView(
                            personID: person.id,
                            name: person.name,
                            imageTag: person.imageTag,
                            imageURL: person.imageURL
                        )
                    } label: {
                        CastMemberCard(
                            person: person,
                            imageURL: person.portraitURL(library: session.library)
                        )
                    }
                    .zelefinCastButton()
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, TVHomeLayout.margin)
            .padding(.top, 48)
            .padding(.bottom, 60)
            .focusSection()
            #else
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(people, id: \.self) { person in
                    NavigationLink {
                        PersonDetailView(
                            personID: person.id,
                            name: person.name,
                            imageTag: person.imageTag,
                            imageURL: person.imageURL
                        )
                    } label: {
                        HStack(spacing: 14) {
                            PosterImage(
                                url: person.portraitURL(library: session.library),
                                aspectRatio: 1
                            )
                            .frame(width: 56, height: 56)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text(person.roleLabel)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(.white.opacity(0.35))
                        }
                    }
                    .zelefinPosterButton()
                }
            }
            .padding(16)
            #endif
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .navigationTitle(AppLanguage.string("detail.cast_crew", default: "Cast & Crew"))
        .navigationBarTitleDisplayMode(.inline)
        #if !os(tvOS)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Color.zelefinPage, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }
}

struct TrailerSafariView: View {
    let url: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        #if os(tvOS)
        Color.clear.task { openURL(url) }
        #else
        TrailerSafariController(url: url)
        #endif
    }
}

#if !os(tvOS)
private struct TrailerSafariController: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.barCollapsingEnabled = true
        let controller = SFSafariViewController(url: url, configuration: configuration)
        controller.dismissButtonStyle = .close
        controller.preferredBarTintColor = .black
        controller.preferredControlTintColor = .white
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
#endif

/// A collection's titles split into rows by kind, with the hero's summary line.
private struct CollectionMemberGroup: Identifiable {
    let title: String
    let items: [MediaItem]
    var id: String { title }

    static func groups(from members: [MediaItem]) -> [CollectionMemberGroup] {
        let movies = members.filter { $0.kind == .movie }
        let shows = members.filter { $0.kind == .series || $0.kind == .season }
        let episodes = members.filter { $0.kind == .episode }
        let other = members.filter { ![.movie, .series, .season, .episode].contains($0.kind) }
        return [
            CollectionMemberGroup(title: AppLanguage.string("tab.movies", default: "Movies"), items: movies),
            CollectionMemberGroup(title: AppLanguage.string("tab.shows", default: "Shows"), items: shows),
            CollectionMemberGroup(title: AppLanguage.string("ui.episodes", default: "Episodes"), items: episodes),
            CollectionMemberGroup(title: other.count == members.count ? "Titles" : AppLanguage.string("common.more", default: "More"), items: other)
        ].filter { !$0.items.isEmpty }
    }

    /// "Collection · 3 Movies · 1985–1990"
    static func metadataLine(for collection: MediaItem, members: [MediaItem]) -> String {
        var parts = [collection.kindLabel]
        if !members.isEmpty {
            let allMovies = members.allSatisfy { $0.kind == .movie }
            let noun = allMovies ? (members.count == 1 ? "Movie" : "Movies") : (members.count == 1 ? "Title" : "Titles")
            parts.append("\(members.count) \(noun)")
        }
        let years = members.compactMap(\.year)
        if let first = years.min(), let last = years.max() {
            parts.append(first == last ? "\(first)" : "\(first)–\(last)")
        } else {
            parts.append(contentsOf: collection.genres.prefix(2))
        }
        return parts.joined(separator: " · ")
    }
}

/// Plays a title's Jellyfin theme video, looping and muted unless Theme Video Sound is on, or else its
/// theme song. As in Jellyfin, a theme video is preferred and the song does not play alongside it.
@MainActor
@Observable
final class ThemeMediaController {
    private(set) var videoPlayer: AVPlayer?
    var videoIsReady = false
    /// Whichever player is heard: the theme song, or the video when its sound is on.
    private var soundPlayer: AVPlayer?
    private var media: ThemeMedia?
    private var isSuspended = false
    private var fadeTask: Task<Void, Never>?
    private var loopObserver: NSObjectProtocol?

    func start(_ next: ThemeMedia) {
        stop()
        media = next
        isSuspended = false
        let videoURL = PlaybackPreferences.themeVideosEnabled ? next.videoURL : nil
        let songURL = videoURL == nil && PlaybackPreferences.themeSongsEnabled ? next.songURL : nil
        if songURL != nil || (videoURL != nil && PlaybackPreferences.themeVideoSoundEnabled) {
            PlaybackAudioSession.activateForThemeMedia()
        }
        if let url = songURL {
            let player = AVPlayer(playerItem: Self.item(for: url))
            player.volume = 0
            soundPlayer = player
            player.play()
            fade(player, to: 1, over: 1.2)
        }
        if let url = videoURL {
            let item = Self.item(for: url)
            let player = AVPlayer(playerItem: item)
            player.actionAtItemEnd = .none
            loopObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification,
                object: item,
                queue: .main
            ) { [weak player] _ in
                MainActor.assumeIsolated {
                    player?.seek(to: .zero)
                    player?.play()
                }
            }
            videoPlayer = player
            if PlaybackPreferences.themeVideoSoundEnabled {
                player.volume = 0
                soundPlayer = player
                player.play()
                fade(player, to: 1, over: 1.2)
            } else {
                player.isMuted = true
                player.play()
            }
        }
    }

    func suspend() {
        guard media != nil, !isSuspended else { return }
        isSuspended = true
        fadeTask?.cancel()
        soundPlayer?.pause()
        videoPlayer?.pause()
    }

    func resume() {
        guard media != nil, isSuspended else { return }
        isSuspended = false
        videoPlayer?.play()
        if let soundPlayer {
            PlaybackAudioSession.activateForThemeMedia()
            soundPlayer.play()
            fade(soundPlayer, to: 1, over: 0.6)
        }
    }

    /// Fades the sound out rather than cutting it when the page goes away.
    func stop() {
        fadeTask?.cancel()
        if let soundPlayer {
            let fading = soundPlayer
            Task { @MainActor in
                let steps = 8
                let start = fading.volume
                for step in 1...steps {
                    try? await Task.sleep(for: .milliseconds(40))
                    fading.volume = start * Float(steps - step) / Float(steps)
                }
                fading.pause()
            }
        }
        if videoPlayer !== soundPlayer {
            videoPlayer?.pause()
        }
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
        }
        loopObserver = nil
        soundPlayer = nil
        videoPlayer = nil
        videoIsReady = false
        media = nil
    }

    private func fade(_ player: AVPlayer, to target: Float, over seconds: Double) {
        fadeTask?.cancel()
        fadeTask = Task { @MainActor in
            let steps = 20
            let start = player.volume
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(Int(seconds * 1_000) / steps))
                if Task.isCancelled { return }
                player.volume = start + (target - start) * Float(step) / Float(steps)
            }
        }
    }

    private static func item(for url: URL) -> AVPlayerItem {
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": PlaybackHTTPHeaders.fields(for: url)])
        return AVPlayerItem(asset: asset)
    }
}

/// The theme video filling the hero. Reports once its first frame can show, so the backdrop
/// stays until then instead of flashing black.
private struct ThemeVideoView: UIViewRepresentable {
    let player: AVPlayer
    var onReady: () -> Void

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        view.onReady = onReady
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
        view.onReady = onReady
    }

    final class PlayerLayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var onReady: (() -> Void)?
        private var readiness: AnyCancellable?

        override init(frame: CGRect) {
            super.init(frame: frame)
            readiness = playerLayer.publisher(for: \.isReadyForDisplay)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] ready in
                    if ready { self?.onReady?() }
                }
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }
}
