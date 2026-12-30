import SwiftUI

#if os(tvOS)
/// Apple TV home: the hero runs the full page width and the copy and rows share one left margin.
enum TVHomeLayout {
    static let margin: CGFloat = 80
}
#endif

struct HomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @AppStorage(HomeRowKind.orderStorageKey) private var homeRowOrder = HomeRowKind.defaultOrderRaw
    @AppStorage(HomeRowKind.hiddenStorageKey) private var homeRowHidden = HomeRowKind.defaultHiddenRaw
    @AppStorage(HeroSizePreferences.storageKey) private var heroSizeRaw = HeroSizePreferences.compact.rawValue
    @AppStorage(HomeArtworkBackdropPreferences.enabledKey) private var homeArtworkBackdrop = false
    @State private var headerVisible = true
    @State private var heroLock = HeroHeightLock()
    @State private var featuredItem: MediaItem?

    private var homeFeed: [HomeFeedItem] {
        let customIDs = Set(CustomHomeRows.rows.map(\.id))
        return HomeLayoutPreferences.feed(
            featured: session.homeLayout.featured,
            sections: session.homeLayout.sections,
            slots: HomeRowSlot.ordered(from: homeRowOrder, customIDs: customIDs),
            hidden: HomeRowKind.hidden(from: homeRowHidden)
        )
    }

    private var hasHomeCatalog: Bool {
        !session.homeLayout.featured.isEmpty || !session.homeLayout.sections.isEmpty
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Group {
                    if session.isLoadingHome && !hasHomeCatalog {
                        SkeletonHome()
                    } else if let errorMessage = session.homeError, !hasHomeCatalog {
                        ContentUnavailableView(
                            AppLanguage.string("home.couldnt_load", default: "Couldn’t Load Home"),
                            systemImage: "wifi.exclamationmark",
                            description: Text(errorMessage)
                        )
                    } else if !hasHomeCatalog {
                        ContentUnavailableView(
                            AppLanguage.string("library.no_titles", default: "No Titles Yet"),
                            systemImage: "play.rectangle.on.rectangle",
                            description: Text(AppLanguage.string("home.no_titles_body", default: "Movies and shows from this server will show up here."))
                        )
                    } else if homeFeed.isEmpty {
                        ContentUnavailableView(
                            AppLanguage.string("home.rows_hidden", default: "Home Rows Hidden"),
                            systemImage: "rectangle.3.group",
                            description: Text(AppLanguage.string("home.rows_hidden_body", default: "Turn rows back on in Interface settings."))
                        )
                    } else {
                        ScrollView(showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 28) {
                                ForEach(homeFeed) { item in
                                    switch item {
                                    case let .featured(items):
                                        let measure = homeHeroMeasure(in: geo)
                                        let heroSize = CGSize(
                                            width: measure.width,
                                            height: heroLock.height(for: measure)
                                        )
                                        FeaturedHero(
                                            items: items,
                                            size: heroSize,
                                            imageURL: { session.library?.backdropURL(for: $0) },
                                            onCurrentItemChange: { featuredItem = $0 }
                                        )
                                        .frame(width: heroSize.width, height: heroSize.height)
                                    case let .section(section):
                                        MediaRow(section: section)
                                    }
                                    #if targetEnvironment(macCatalyst)
                                    if session.isEveyServer, item.id == homeFeed.first?.id {
                                        EveyWeatherButton()
                                    }
                                    #endif
                                }
                            }
                        .padding(.top, feedTopPadding)
                        .padding(.bottom, 48)
                    }
                    #if os(tvOS)
                    .focusSection()
                    .scrollClipDisabled()
                    #else
                    .refreshable { await session.refreshHome() }
                    .scrollClipDisabled()
                    .zelefinScrollEdgeBlur()
                    .zelefinPinnedBottomEdge()
                    .zelefinHeaderScrollVisibility($headerVisible)
                    #endif
                    }
                }

                #if !os(tvOS)
                FloatingPageHeader(title: AppLanguage.string("tab.home", default: "Home"), isVisible: RootPageChrome.showsTitle ? headerVisible : true)
                    .padding(.top, ScreenInsets.top)
                    .transition(.opacity)
                #endif
            }
            .onAppear { heroLock.lock(homeHeroMeasure(in: geo)) }
            .onChange(of: geo.size.width) { heroLock.lock(homeHeroMeasure(in: geo)) }
            .onChange(of: heroSizeRaw) {
                heroLock = HeroHeightLock()
                heroLock.lock(homeHeroMeasure(in: geo))
            }
        }
        #if os(tvOS)
        // Full page width and up to the top edge, past the safe-area margins, so the hero is edge to edge.
        .ignoresSafeArea(.container, edges: [.horizontal, .top])
        #endif
        .background {
            TitlePageBackdrop(
                url: featuredItem.flatMap { session.library?.backdropURL(for: $0) },
                placeholderURL: featuredItem.flatMap { session.library?.primaryURL(for: $0) },
                enabled: homeArtworkBackdrop
            )
            .animation(.easeInOut(duration: 0.45), value: featuredItem?.id)
        }
        #if os(tvOS)
        .focusSection()
        #else
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        #if !os(tvOS)
        .animation(ZelefinMotion.sidebarChrome, value: tabBarPlacement)
        #endif
    }

    private func homeHeroMeasure(in geo: GeometryProxy) -> CGSize {
        HeroLayoutMetrics.containerSize(width: geo.size.width, layoutHeight: geo.size.height)
    }

    private var feedTopPadding: CGFloat {
        #if os(tvOS)
        if case .featured = homeFeed.first { return 0 }
        return 96
        #else
        if case .featured = homeFeed.first { return 0 }
        if RootPageChrome.showsTitle { return ScreenInsets.top + RootPageChrome.headerRowHeight }
        // Home draws from the screen top, so without a featured banner the rows start below the iPad tab bar here.
        return ScreenInsets.top + (tabBarPlacement == .topBar ? RootPageChrome.padTopTabBarClearance : 0) + 8
        #endif
    }
}

struct MediaRow: View {
    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let section: HomeSection
    @State private var playingItem: MediaItem?
    @State private var playbackError: String?
    @State private var removalPrompt: DownloadRemovalPrompt?
    @State private var removalItem: MediaItem?
    @State private var rowWidth: CGFloat = 0
    #if os(tvOS)
    @State private var hold = TVHoldToDetail()
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(tvOS)
            SectionHeader(title: section.title, showsChevron: false)
            #else
            if section.showsChevron {
                NavigationLink {
                    sectionDestination
                } label: {
                    SectionHeader(title: section.title)
                }
                .zelefinTextLinkButton()
            } else {
                SectionHeader(title: section.title, showsChevron: false)
            }
            #endif

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: DetailRowLayout.spacing) {
                    ForEach(Array(section.displayItems.enumerated()), id: \.element.id) { index, item in
                        queueCard(item, rank: index + 1)
                            .frame(width: cardWidth(for: section.style), alignment: .leading)
                    }
                    #if os(tvOS)
                    if section.showsChevron {
                        NavigationLink {
                            sectionDestination
                        } label: {
                            SeeAllShelfCard(style: section.style, width: cardWidth(for: section.style))
                        }
                        .zelefinPosterButton()
                    }
                    #endif
                }
                .padding(.horizontal, rowContentInset)
            }
            #if os(tvOS)
            .contentMargins(.horizontal, TVHomeLayout.margin, for: .scrollContent)
            .scrollClipDisabled()
            .focusSection()
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .presentsPlayerFromRoot($playingItem)
        #if os(tvOS)
        .tvHeldItemDestination($hold)
        #endif
        .alert(AppLanguage.string("home.playback", default: "Playback"), isPresented: Binding(
            get: { playbackError != nil },
            set: { if !$0 { playbackError = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
        .downloadRemovalConfirmation($removalPrompt) {
            if let removalItem {
                downloads.removeDownloaded(item: removalItem, account: session.session)
            }
            removalItem = nil
        }
    }

    @ViewBuilder
    private var sectionDestination: some View {
        if HomeLayoutPreferences.isPlaybackQueueSection(section.id) {
            ContinueWatchingListView(
                title: section.title,
                items: section.items,
                mode: .upNext,
                menuContext: HomeLayoutPreferences.menuContext(forSectionID: section.id) ?? .continueWatching
            )
        } else if section.isRecentlyWatched {
            ContinueWatchingListView(
                title: section.title,
                items: section.items,
                mode: .watched,
                menuContext: .recentlyWatched
            )
        } else if let rowID = section.customHomeRowID(), let row = CustomHomeRows.row(id: rowID) {
            CatalogBrowseView(
                title: section.title,
                libraryKind: row.resolvedScope.primaryLibraryKind,
                catalogKinds: row.resolvedScope.catalogKinds,
                showsBackButton: true,
                queryStorageKey: CustomHomeRows.queryStoreKey(id: rowID),
                seededQuery: row.browseQuery
            )
        } else if section.isCatalogBrowse {
            CatalogCardGridView(section: section)
        } else {
            SectionGridView(section: section)
        }
    }

    /// Apple TV rows take their margin from the scroll view, so a focused card can grow past it.
    private var rowContentInset: CGFloat {
        #if os(tvOS)
        0
        #else
        PosterGridLayout.horizontalInset
        #endif
    }

    @ViewBuilder
    private func itemDestination(_ item: MediaItem) -> some View {
        if item.kind == .genre {
            CatalogGridView(title: item.name, query: .genre(item.id))
        } else {
            LibraryItemRoute(item: item)
        }
    }

    @ViewBuilder
    private func queueCard(_ item: MediaItem, rank: Int) -> some View {
        let context = HomeLayoutPreferences.menuContext(forSectionID: section.id)
        let cardView = card(for: item, rank: rank, showsOverflowIcon: context == nil)
        ZStack(alignment: .bottomTrailing) {
            Group {
                if section.id == "upcoming" || item.isUnreleasedEpisode {
                    cardView
                } else if playsOnTap(item) {
                    #if os(tvOS)
                    Button {
                        if SpoilerProtection.uncoverIfNeeded(item) { return }
                        if !hold.consumeClick(item) { play(item) }
                    } label: {
                        cardView
                    }
                    .tvHoldOpensDetail(item, $hold, enabled: context == .continueWatching)
                    #else
                    Button {
                        if SpoilerProtection.uncoverIfNeeded(item) { return }
                        play(item)
                    } label: {
                        cardView
                    }
                    #endif
                } else {
                    SpoilerNavigationLink(item: item) {
                        itemDestination(item)
                    } label: {
                        cardView
                    }
                }
            }
            .zelefinPosterButton()

            #if !os(tvOS)
            if let context {
                PlaybackQueueOverflowButton(
                    item: item,
                    context: context,
                    onPlay: { play(item) }
                )
                .padding(.trailing, 2)
                .padding(.bottom, 2)
            }
            #endif
        }
    }

    @ViewBuilder
    private func card(for item: MediaItem, rank: Int, showsOverflowIcon: Bool = true) -> some View {
        let url = session.library?.artworkURL(for: item, style: section.style)
        let poster = fittedPosterSize
        switch section.style {
        case .landscape:
            LandscapeCard(item: item, imageURL: url, showsOverflowIcon: showsOverflowIcon, width: fittedCardWidth)
        case .replayLandscape:
            ReplayLandscapeCard(item: item, imageURL: url, showsOverflowIcon: showsOverflowIcon, width: fittedCardWidth)
        case .portrait:
            PortraitPoster(item: item, imageURL: url, size: poster)
        case .ranked:
            PortraitPoster(item: item, imageURL: url, rank: rank, size: poster)
        case .labeledPortrait:
            if item.kind == .genre {
                GenrePosterCard(
                    title: item.browsingCardTitle,
                    imageURL: session.library?.artworkURL(for: item, style: .labeledPortrait),
                    width: poster?.width,
                    height: poster?.height
                )
            } else {
                LabeledPortraitCard(
                    title: item.browsingCardTitle,
                    imageURL: url,
                    collection: item.kind == .collection ? item : nil,
                    width: poster?.width,
                    height: poster?.height
                )
            }
        }
    }

    /// Five wide cards across the Mac's visible width; nil keeps the phone sizes.
    private var fittedCardWidth: CGFloat? {
        DetailRowLayout.cardWidth(fitting: 5, in: rowWidth)
    }

    /// Eight posters across the Mac's visible width.
    private var fittedPosterSize: CGSize? {
        DetailRowLayout.cardWidth(fitting: 8, in: rowWidth).map { CGSize(width: $0, height: ($0 * 1.5).rounded()) }
    }

    private func cardWidth(for style: HomeSection.Style) -> CGFloat {
        let scale = sidebarLayout.scale
        switch style {
        case .landscape, .replayLandscape:
            return fittedCardWidth ?? PosterMetrics.landscapeSize.width * scale
        case .portrait, .ranked, .labeledPortrait:
            return fittedPosterSize?.width ?? PosterMetrics.portraitSize.width * scale
        }
    }

    private func playsOnTap(_ item: MediaItem) -> Bool {
        item.kind == .episode && HomeLayoutPreferences.playsEpisodesOnTap(section.id)
    }

    private func play(_ item: MediaItem) {
        if session.playIfSyncPlay(item) { return }
        playingItem = item
    }

}

#if os(tvOS)
/// Holding Select on a card that plays on click opens its details page instead.
private struct TVHoldToDetail {
    var item: MediaItem?
    private var heldID: String?

    mutating func held(_ target: MediaItem) {
        heldID = target.id
        item = target
    }

    /// The button can still fire when the held remote button is let go; that one isn't a click.
    mutating func consumeClick(_ target: MediaItem) -> Bool {
        defer { heldID = nil }
        return heldID == target.id
    }

    mutating func closed() {
        heldID = nil
    }
}

private extension View {
    @ViewBuilder
    func tvHoldOpensDetail(_ item: MediaItem, _ hold: Binding<TVHoldToDetail>, enabled: Bool) -> some View {
        if enabled {
            simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                hold.wrappedValue.held(item)
            })
            .accessibilityAction(named: AppLanguage.string("common.details", default: "Details")) {
                hold.wrappedValue.item = item
            }
        } else {
            self
        }
    }

    func tvHeldItemDestination(_ hold: Binding<TVHoldToDetail>) -> some View {
        navigationDestination(item: hold.item) { ItemDetailView(item: $0) }
            .onChange(of: hold.wrappedValue.item) { _, shown in
                if shown == nil { hold.wrappedValue.closed() }
            }
    }
}

/// Last card on a shelf. The row title stays plain text so the remote moves through posters.
private struct SeeAllShelfCard: View {
    let style: HomeSection.Style
    let width: CGFloat

    private var height: CGFloat {
        switch style {
        case .landscape, .replayLandscape:
            return (width * 9 / 16).rounded()
        case .portrait, .ranked, .labeledPortrait:
            return (width * 1.5).rounded()
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "chevron.right")
                .font(.system(size: 28, weight: .semibold))
            Text(AppLanguage.string("home.see_all", default: "See All"))
                .font(.system(size: 22, weight: .semibold))
        }
        .foregroundStyle(.white)
        .frame(width: width, height: height)
        .background(Color.white.opacity(0.08), in: PosterMetrics.shape)
    }
}
#endif

struct SectionGridView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let section: HomeSection

    private var usesLandscape: Bool {
        switch section.style {
        case .landscape, .replayLandscape:
            return true
        case .portrait, .ranked, .labeledPortrait:
            return false
        }
    }

    private var columns: [GridItem] {
        usesLandscape
            ? PosterGridLayout.landscapeColumns(for: sidebarLayout)
            : PosterGridLayout.columns(for: sidebarLayout)
    }

    var body: some View {
        ScrollView(showsIndicators: true) {
            LazyVGrid(columns: columns, spacing: usesLandscape ? 16 : PosterGridLayout.gridRowSpacing) {
                ForEach(section.items) { item in
                    SpoilerNavigationLink(item: item) {
                        LibraryItemRoute(item: item)
                    } label: {
                        if usesLandscape {
                            FillingPosterCell(aspectRatio: 16 / 9) { size in
                                LandscapeCard(
                                    item: item,
                                    imageURL: session.library?.artworkURL(for: item, style: section.style),
                                    showsOverflowIcon: false,
                                    width: size.width
                                )
                            }
                        } else {
                            FillingPortraitPoster(
                                item: item,
                                imageURL: portraitURL(for: item)
                            )
                        }
                    }
                    .zelefinPosterButton()
                }
            }
            .padding(PosterGridLayout.pushedGridInsets)
        }
        .zelefinPageBackground("section:\(section.id)")
        .zelefinPushedChrome(title: section.title) { EmptyView() }
    }

    /// Episodes often have no Primary tag; fall back to the same thumb art the home row uses.
    private func portraitURL(for item: MediaItem) -> URL? {
        session.library?.artworkURL(for: item, style: .portrait)
            ?? session.library?.artworkURL(for: item, style: .landscape)
    }
}

struct ContinueWatchingListView: View {
    @Environment(SessionStore.self) private var session
    var title: String = AppLanguage.string("home.continue_watching", default: "Continue Watching")
    let items: [MediaItem]
    var mode: Mode = .upNext
    var menuContext: PlaybackQueueMenuContext = .continueWatching
    @State private var rows: [MediaItem]
    @State private var playingItem: MediaItem?
    @State private var playbackError: String?
    #if os(tvOS)
    @State private var hold = TVHoldToDetail()
    #endif

    enum Mode {
        case upNext
        case watched
    }

    init(
        title: String = AppLanguage.string("home.continue_watching", default: "Continue Watching"),
        items: [MediaItem],
        mode: Mode = .upNext,
        menuContext: PlaybackQueueMenuContext = .continueWatching
    ) {
        self.title = title
        self.items = items
        self.mode = mode
        self.menuContext = menuContext
        _rows = State(initialValue: items)
    }

    var body: some View {
        ScrollView(showsIndicators: true) {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 0) {
                        Group {
                            if mode == .upNext, item.kind == .episode {
                                Button {
                                    #if os(tvOS)
                                    if hold.consumeClick(item) { return }
                                    #endif
                                    play(item)
                                } label: {
                                    ContinueWatchingRow(item: item, mode: mode, showsOverflow: false)
                                }
                                #if os(tvOS)
                                .tvHoldOpensDetail(item, $hold, enabled: menuContext == .continueWatching)
                                #endif
                            } else {
                                NavigationLink {
                                    ItemDetailView(item: item)
                                } label: {
                                    ContinueWatchingRow(item: item, mode: mode, showsOverflow: false)
                                }
                            }
                        }
                        .zelefinPosterButton()

                        PlaybackQueueOverflowButton(
                            item: item,
                            context: menuContext,
                            onPlay: { play(item) },
                            onDidChange: { rows.removeAll { $0.id == item.id } },
                            labelOpacity: 0.45,
                            usesCardChrome: false
                        )
                        .padding(.trailing, 4)
                    }

                    if index < rows.count - 1 {
                        Rectangle()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 1 / 3)
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .zelefinPushedChrome(title: title) { EmptyView() }
        .presentsPlayerFromRoot($playingItem)
        #if os(tvOS)
        .tvHeldItemDestination($hold)
        #endif
        .alert(AppLanguage.string("home.playback", default: "Playback"), isPresented: Binding(
            get: { playbackError != nil },
            set: { if !$0 { playbackError = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
    }

    private func play(_ item: MediaItem) {
        if session.playIfSyncPlay(item) { return }
        playingItem = item
    }
}

private struct ContinueWatchingRow: View {
    @Environment(SessionStore.self) private var session
    let item: MediaItem
    var mode: ContinueWatchingListView.Mode = .upNext
    var showsOverflow = true

    private var subtitle: String {
        switch mode {
        case .upNext: item.continueWatchingListSubtitle
        case .watched: item.recentlyWatchedListSubtitle
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            PosterImage(
                url: session.library?.artworkURL(for: item, style: mode == .watched ? .replayLandscape : .landscape),
                aspectRatio: 16 / 9
            )
            .frame(width: 118, height: 66)
            .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.continueWatchingTitle)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if showsOverflow {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, showsOverflow ? 16 : 0)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.continueWatchingTitle), \(subtitle)")
    }
}

struct CatalogCardGridView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let section: HomeSection

    private var columns: [GridItem] {
        PosterGridLayout.columns(for: sidebarLayout)
    }

    var body: some View {
        ScrollView(showsIndicators: true) {
            LazyVGrid(columns: columns, spacing: PosterGridLayout.gridRowSpacing) {
                ForEach(section.displayItems) { item in
                    NavigationLink {
                        if item.kind == .genre {
                            CatalogGridView(title: item.name, query: .genre(item.id))
                        } else if item.kind == .collection {
                            LibraryItemRoute(item: item)
                        } else {
                            CatalogGridView(title: item.name, query: .parent(item.id))
                        }
                    } label: {
                        FillingPosterCell { size in
                            if item.kind == .genre {
                                GenrePosterCard(
                                    title: item.browsingCardTitle,
                                    imageURL: session.library?.artworkURL(for: item, style: .labeledPortrait),
                                    width: size.width,
                                    height: size.height
                                )
                            } else {
                                LabeledPortraitCard(
                                    title: item.browsingCardTitle,
                                    imageURL: session.library?.artworkURL(for: item, style: .labeledPortrait),
                                    collection: item.kind == .collection ? item : nil,
                                    width: size.width,
                                    height: size.height
                                )
                            }
                        }
                    }
                    .zelefinPosterButton()
                }
            }
            .padding(PosterGridLayout.pushedGridInsets)
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .zelefinScrollEdgeBlur()
        .zelefinPinnedBottomEdge()
        .catalogPushedChrome(title: section.title) { EmptyView() }
    }
}

struct CatalogGridView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let title: String
    let query: Query

    enum Query: Hashable {
        case genre(String)
        case parent(String)
        case person(String)
        case studio(String)
    }

    @State private var items: [MediaItem] = []
    @State private var isLoading = true
    @State private var browseQuery = CatalogBrowseQuery.default
    @State private var options = CatalogFilterOptions()
    @State private var showFilters = false
    @State private var showSort = false
    @State private var indexProgress: CatalogIndexProgress?

    private var columns: [GridItem] {
        PosterGridLayout.columns(for: sidebarLayout)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView(showsIndicators: true) {
                    if isLoading {
                        PageLoadingIndicator()
                    } else if items.isEmpty {
                        ContentUnavailableView(
                            browseQuery.isDefault ? AppLanguage.string("detail.no_titles", default: "No Titles") : AppLanguage.string("library.no_matches", default: "No Matches"),
                            systemImage: "rectangle.stack",
                            description: Text(browseQuery.isDefault ? AppLanguage.string("home.nothing_in_category", default: "Nothing in this category yet.") : AppLanguage.string("library.no_matches_body", default: "No titles match these filters."))
                        )
                        .padding(.top, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            CatalogIndexBar(progress: indexProgress)
                            LazyVGrid(columns: columns, spacing: PosterGridLayout.gridRowSpacing) {
                                LetterSectionedItems(items: items, sectioned: browseQuery.sort == .name) { item in
                                    NavigationLink {
                                        LibraryItemRoute(item: item)
                                    } label: {
                                        FillingPortraitPoster(
                                            item: item,
                                            imageURL: session.library?.primaryURL(for: item)
                                        )
                                    }
                                    .zelefinPosterButton()
                                    .id(item.id)
                                }
                            }
                            .padding(PosterGridLayout.pushedGridInsets)
                            #if !os(tvOS)
                            .padding(.trailing, 14)
                            #endif
                        }
                    }
                }
                if !items.isEmpty {
                    CatalogAlphabetRail(items: items, sectioned: browseQuery.sort == .name) { id in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                }
            }
        }
        #if os(tvOS)
        .focusSection()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .zelefinPageBackground("catalog-grid:\(title)")
        #else
        .background(Color.zelefinPage.ignoresSafeArea())
        #endif
        .zelefinScrollEdgeBlur()
        .zelefinPinnedBottomEdge()
        .catalogPushedChrome(
            title: title,
            filterCount: browseQuery.activeFilterCount,
            sortTitle: browseQuery.sort.title,
            showFilters: $showFilters,
            showSort: $showSort
        )
        .catalogFilterSheets(
            query: $browseQuery,
            options: options,
            showFilters: $showFilters,
            showSort: $showSort
        )
        .task { await loadOptions() }
        .task { await load() }
        .onChange(of: browseQuery) { _, _ in
            guard !showFilters, !showSort else { return }
            Task { await load() }
        }
        .onChange(of: showFilters) { _, open in
            if !open { Task { await load() } }
        }
        .onChange(of: showSort) { _, open in
            if !open { Task { await load() } }
        }
    }

    private func loadOptions() async {
        guard let library = session.library else { return }
        switch query {
        case .genre, .person, .studio:
            options = await library.mixedCatalogFilterOptions()
        case let .parent(id):
            options = await library.collectionFilterOptions(parentID: id)
        }
    }

    private func load() async {
        guard let library = session.library else {
            isLoading = false
            indexProgress = nil
            return
        }
        do {
            let onPage: CatalogPageHandler = { update in
                indexProgress = .listing(loaded: update.items.count, total: update.totalCount)
                CatalogIndexLiveActivity.sync(indexProgress)
                guard !update.items.isEmpty else { return }
                items = update.items
                isLoading = false
            }
            switch query {
            case let .genre(id):
                items = try await library.items(genreID: id, genreName: title, query: browseQuery, onPage: onPage)
            case let .parent(id):
                items = try await library.items(parentID: id, query: browseQuery, onPage: onPage)
            case let .person(id):
                items = try await library.items(personID: id, query: browseQuery, onPage: onPage)
            case let .studio(id):
                items = try await library.items(studioID: id, query: browseQuery, onPage: onPage)
            }
        } catch is CancellationError {
            return
        } catch {
            items = []
        }
        isLoading = false
        await finishArtwork(for: items, library: library)
    }

    private func finishArtwork(for items: [MediaItem], library: any LibraryServing) async {
        guard !items.isEmpty else {
            indexProgress = nil
            CatalogIndexLiveActivity.sync(nil)
            return
        }
        let urls = PosterPrefetcher.posterURLs(for: items, library: library)
        await PosterPrefetcher.download(urls) { cached, total in
            if cached >= total {
                indexProgress = nil
            } else {
                indexProgress = .artwork(cached: cached, total: total)
            }
            CatalogIndexLiveActivity.sync(indexProgress)
        }
        indexProgress = nil
        CatalogIndexLiveActivity.sync(nil)
    }
}
