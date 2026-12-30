import SwiftUI

/// Library rows take the width of the page they are on. Backdrop art has its own ideal
/// width; that must not become the row width on iPhone.
enum LibraryPageLayout {
    static func contentWidth(pageWidth: CGFloat) -> CGFloat? {
        guard pageWidth.isFinite, pageWidth > 1 else { return nil }
        return pageWidth
    }
}

/// Library page cards share the global content squircle.
enum LibraryCardMetrics {
    static var cornerRadius: CGFloat { PosterMetrics.cornerRadius }
    static var shape: RoundedRectangle { PosterMetrics.shape }
}

struct LibraryView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @AppStorage(LibraryLayoutPreferences.orderKey) private var libraryOrderRaw = ""
    @AppStorage(LibraryLayoutPreferences.hiddenKey) private var libraryHiddenRaw = ""
    @AppStorage(LibraryLayoutPreferences.pageHiddenKey) private var pageHiddenRaw = ""
    @AppStorage(LibraryLayoutPreferences.statsHiddenKey) private var statsHidden = false
    #if os(tvOS)
    @AppStorage(TVDockPosition.storageKey) private var tvDockPositionRaw = TVDockPosition.side.rawValue
    #endif
    @State private var errorMessage: String?
    @State private var headerVisible = true
    @State private var showsOrganize = false
    @State private var randomItem: MediaItem?
    @State private var randomDiceFace = 5
    @State private var isRollingRandom = false

    private var page: LibraryPageCache { session.libraryPage }
    private var covers: [String: [MediaItem]] { page.covers }
    private var roomCounts: [String: LibraryRoomCounts] { page.roomCounts }
    private var catalogCounts: ServerCatalogCounts? { page.catalogCounts }
    private var catalog: [MediaLibrary] { eligibleLibraries(from: page.catalog) }

    private var libraries: [MediaLibrary] {
        LibraryLayoutPreferences.displayed(catalog, orderRaw: libraryOrderRaw, hiddenRaw: libraryHiddenRaw)
    }

    private var isLoading: Bool {
        page.catalog.isEmpty && !page.isLoaded && errorMessage == nil
    }

    private var showsStats: Bool { !statsHidden }
    private var statsAbove: Bool { LibraryLayoutPreferences.statsAbove(orderRaw: libraryOrderRaw) }

    private var hiddenPageBlocks: Set<LibraryPageBlock> {
        LibraryLayoutPreferences.hiddenBlocks(from: pageHiddenRaw)
    }

    private var collectionCovers: [MediaItem] {
        guard !hiddenPageBlocks.contains(.collections) else { return [] }
        return session.homeLayout.sections.first(where: { $0.id == "collections" })?.items ?? []
    }

    private var organizedCatalog: [MediaLibrary] {
        LibraryLayoutPreferences.arranged(catalog, orderRaw: libraryOrderRaw)
    }

    var body: some View {
        Group {
            if isLoading {
                ScrollView { SkeletonGrid() }
            } else if let errorMessage, libraries.isEmpty {
                ContentUnavailableView(
                    AppLanguage.string("alert.couldnt_load_library", default: "Couldn’t Load Library"),
                    systemImage: "rectangle.stack",
                    description: Text(errorMessage)
                )
            } else {
                // The page width, not a backdrop's ideal width. `scrollClipDisabled` otherwise
                // lets a room band lay out at an iPad-sized width and center the overflow on iPhone.
                GeometryReader { proxy in
                    ScrollView {
                        #if os(tvOS)
                        tvLibraryContent(pageWidth: proxy.size.width)
                        #else
                        VStack(alignment: .leading, spacing: 32) {
                            if showsOverviewStrip {
                                overviewStrip
                            }
                            if showsStats, statsAbove {
                                LibraryStatsSection(pageWidth: proxy.size.width)
                                    .padding(.horizontal, 16)
                            }
                            rooms(pageWidth: proxy.size.width)
                            if showsStats, !statsAbove {
                                LibraryStatsSection(pageWidth: proxy.size.width)
                                    .padding(.horizontal, 16)
                            }
                            if !collectionCovers.isEmpty {
                                collections
                            }
                        }
                        .frame(width: LibraryPageLayout.contentWidth(pageWidth: proxy.size.width), alignment: .leading)
                        .padding(.top, RootPageChrome.showsTitle ? RootPageChrome.headerRowHeight : 8)
                        .padding(.bottom, 32)
                        #endif
                    }
                    .scrollClipDisabled()
                    #if os(tvOS)
                    .focusSection()
                    #else
                    .zelefinScrollEdgeBlur()
                    .zelefinPinnedBottomEdge()
                    .zelefinHeaderScrollVisibility($headerVisible)
                    .refreshable { await load() }
                    #endif
                }
                #if os(tvOS)
                // Like Home: the page runs from the dock to the right edge and up to the top,
                // instead of leaving a black bar by the dock.
                // With the dock along the top, the page stays below it instead of running under it.
                .ignoresSafeArea(.container, edges: TVDockPosition.resolve(tvDockPositionRaw) == .top ? [.horizontal] : [.horizontal, .top])
                #endif
            }
        }
        .zelefinPageBackground()
        #if !os(tvOS)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            FloatingPageHeader(
                title: AppLanguage.string("library.title", default: "Library"),
                isVisible: RootPageChrome.showsTitle ? headerVisible : true,
                liftsIntoPadTabBar: true
            ) {
                HStack(spacing: 8) {
                    Button {
                        Task { await pickRandom() }
                    } label: {
                        RandomDiceIcon(face: randomDiceFace)
                            .frame(width: 28, height: 28)
                            .foregroundStyle(.white)
                            .randomDiceSpin(rolling: isRollingRandom)
                            .frame(width: 45, height: 45)
                            .contentShape(Circle())
                    }
                    .zelefinPosterButton()
                    .zelefinLiquidGlassCircle()
                    .disabled(isRollingRandom)
                    .accessibilityLabel(AppLanguage.string("library.random", default: "Random Title"))
                    Button {
                        showsOrganize = true
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 45, height: 45)
                            .contentShape(Circle())
                    }
                    .zelefinPosterButton()
                    .zelefinLiquidGlassCircle()
                    .accessibilityLabel(AppLanguage.string("library.arrange", default: "Arrange Library"))
                }
            }
        }
        #endif
        .sheet(isPresented: $showsOrganize) {
            NavigationStack {
                LibraryOrganizeView(
                    libraries: organizedCatalog,
                    orderRaw: $libraryOrderRaw,
                    hiddenRaw: $libraryHiddenRaw,
                    pageHiddenRaw: $pageHiddenRaw
                )
            }
            .presentationBackground(Color.black)
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
        .animation(ZelefinMotion.sidebarChrome, value: tabBarPlacement)
        .task {
            if page.isLoaded {
                await loadMissingDetails()
                return
            }
            if page.catalog.isEmpty, !session.libraries.isEmpty {
                applyCatalog(session.libraries)
            }
            refreshInBackground()
        }
        .onChange(of: session.libraries) { _, next in
            guard !next.isEmpty, next != page.catalog else { return }
            applyCatalog(next)
            errorMessage = nil
            Task { await loadMissingDetails() }
        }
        .onChange(of: libraryHiddenRaw) { _, _ in
            seedCovers(for: libraries)
            Task { await loadMissingDetails() }
        }
        .navigationDestination(item: $randomItem) { item in
            ItemDetailView(item: item)
        }
    }

    private func pickRandom() async {
        guard !isRollingRandom else { return }
        isRollingRandom = true
        let ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                randomDiceFace = RandomDiceIcon.nextFace(excluding: randomDiceFace)
            }
        }
        defer {
            ticker.cancel()
        }
        if let title = await session.library?.randomTitle() {
            randomItem = title
        } else {
            let pool = (session.cachedCatalog(kind: .movies) ?? []) + (session.cachedCatalog(kind: .shows) ?? [])
            randomItem = pool.randomElement()
        }
        ticker.cancel()
        try? await Task.sleep(for: .milliseconds(500))
        randomDiceFace = RandomDiceIcon.nextFace(excluding: randomDiceFace)
        isRollingRandom = false
    }

    #if !os(tvOS)
    @ViewBuilder
    private func rooms(pageWidth: CGFloat) -> some View {
        #if targetEnvironment(macCatalyst)
        roomsRow(cardWidth: LibraryRoomRow.cardWidth)
        #else
        if UIDevice.current.userInterfaceIdiom != .phone, pageWidth >= LibraryRoomRow.minimumPageWidth {
            roomsRow(cardWidth: LibraryRoomRow.width(pageWidth: pageWidth, count: libraries.count))
        } else {
            stackedRooms
        }
        #endif
    }

    /// On Mac and iPad the cards sit in a sideways row, like Apple TV, instead of one wide stacked list.
    private func roomsRow(cardWidth: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 16) {
                ForEach(libraries) { library in
                    NavigationLink {
                        LibraryRoomPage(library: library)
                    } label: {
                        LibraryRoomBand(
                            library: library,
                            covers: covers[library.id] ?? [],
                            showsArtwork: library.libraryKind != .liveTV,
                            countCaption: roomCounts[library.id]?.caption
                        )
                        .frame(width: cardWidth)
                    }
                    .zelefinPosterButton(cornerRadius: LibraryCardMetrics.cornerRadius)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollClipDisabled()
    }

    private var stackedRooms: some View {
        VStack(spacing: 12) {
            ForEach(libraries) { library in
                NavigationLink {
                    LibraryRoomPage(library: library)
                } label: {
                    LibraryRoomBand(
                        library: library,
                        covers: covers[library.id] ?? [],
                        showsArtwork: library.libraryKind != .liveTV,
                        countCaption: roomCounts[library.id]?.caption
                    )
                }
                .zelefinPosterButton(cornerRadius: LibraryCardMetrics.cornerRadius)
            }
        }
        .padding(.horizontal, 16)
    }
    #endif

    #if os(tvOS)
    /// Apple TV library, laid out like Home: a plain header, then sideways shelves on
    /// Home's margin instead of the phone's stacked bands and grids. No hero on this page.
    /// The page itself starts at the dock (see `TVDockLayout`), so the header and shelves
    /// land on the same margin as Home's instead of sitting an extra margin in.
    private func tvLibraryContent(pageWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 40) {
            tvHeader
            tvRoomsShelf
            if showsStats {
                LibraryStatsSection()
                    .padding(.horizontal, TVHomeLayout.margin)
            }
            if !collectionCovers.isEmpty {
                tvCollectionsShelf
            }
        }
        .frame(width: LibraryPageLayout.contentWidth(pageWidth: pageWidth), alignment: .leading)
        // With the dock along the top the page already starts below it; on the side it starts at the screen top.
        .padding(.top, TVDockPosition.resolve(tvDockPositionRaw) == .top ? 32 : 96)
        .padding(.bottom, 48)
    }

    /// Plain page header at Home's margin — no hero banner. Stats and browse shortcuts
    /// share one raised card; the random-title dice sits in the card's trailing cell.
    private var tvHeader: some View {
        VStack(alignment: .leading, spacing: 28) {
            // Title on the left, the library's size on the right, on one line.
            HStack(alignment: .lastTextBaseline, spacing: 32) {
                Text(AppLanguage.string("library.title", default: "Library"))
                    .font(.system(size: 48, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 24)
                if showsHeaderLine {
                    tvStats(headerStats)
                }
            }
            if showsOverviewStrip {
                tvShortcuts
            }
        }
        .padding(.horizontal, TVHomeLayout.margin)
    }

    /// The library's size as one quiet line beside the title. Not buttons, so no card or boxes.
    private func tvStats(_ counts: ServerCatalogCounts?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 36) {
            tvFact(counts?.movies, "Movies")
            tvFact(counts?.shows, "Shows")
            tvFact(counts?.episodes, "Episodes")
            if let videos = counts?.videos, videos > 0 {
                tvFact(videos, "Videos")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func tvFact(_ value: Int?, _ label: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            AnimatedCount(target: Double(value ?? 0), isLoading: value == nil, format: { Int($0.rounded()).formatted(.number.grouping(.automatic)) })
                .font(.system(size: 32, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(AccentPreferences.current)
            Text(label)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    /// Browse shortcuts and the random-title dice as one row of separate glass buttons.
    private var tvShortcuts: some View {
        TVGlassContainer(spacing: 28) {
            // Same 28 pt gap as the library cards, so the tiles line up with them.
            HStack(spacing: 28) {
                ForEach(visibleJumpBlocks) { block in
                    tvShortcut(block)
                }
                tvRandomButton
            }
        }
        .focusSection()
    }

    @ViewBuilder
    private func tvShortcut(_ block: LibraryPageBlock) -> some View {
        switch block {
        case .favorites:
            tvShortcutLink(block) {
                CatalogBrowseView(title: AppLanguage.string("library.favorites", default: "Favorites"), libraryKind: .favorites, showsBackButton: true)
            }
        case .watchlist:
            tvShortcutLink(block) {
                CatalogBrowseView(title: AppLanguage.string("library.watchlist", default: "Watchlist"), libraryKind: .watchlist, showsBackButton: true)
            }
        case .downloaded:
            tvShortcutLink(block) { DownloadedItemsView() }
        case .genres:
            tvShortcutLink(block) { LibraryGenresView() }
        case .collections:
            EmptyView()
        }
    }

    private func tvShortcutLink<Destination: View>(
        _ block: LibraryPageBlock,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            TVShortcutTile(title: block.title, systemImage: block.systemImage)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
    }

    /// The iOS randomizer: just the dice, rolling the same way it does on iOS while it picks.
    private var tvRandomButton: some View {
        Button {
            Task { await pickRandom() }
        } label: {
            TVRandomDiceLabel(face: randomDiceFace, rolling: isRollingRandom)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .disabled(isRollingRandom)
        .accessibilityLabel(AppLanguage.string("library.random", default: "Random Title"))
    }

    private var tvRoomsShelf: some View {
        // A row you swipe through, like the rows on Home. The cards are the same ones iOS and Mac use,
        // scaled up so they stand wider and taller, and a few run past the edge to invite scrolling.
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: DetailRowLayout.spacing) {
                ForEach(libraries) { library in
                    NavigationLink {
                        LibraryRoomPage(library: library)
                    } label: {
                        LibraryRoomBand(
                            library: library,
                            covers: covers[library.id] ?? [],
                            showsArtwork: library.libraryKind != .liveTV,
                            countCaption: roomCounts[library.id]?.caption
                        )
                        .environment(\.zelefinSidebarLayout, ZelefinSidebarLayout(scale: 2, contentWidth: 0, expandedWidth: 0))
                        .frame(width: 880)
                    }
                    .zelefinPosterButton(cornerRadius: LibraryCardMetrics.cornerRadius)
                }
            }
        }
        .contentMargins(.horizontal, TVHomeLayout.margin, for: .scrollContent)
        .scrollClipDisabled()
        .focusSection()
    }

    private var tvCollectionsShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: AppLanguage.string("library.collections", default: "Collections"), showsChevron: false)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: DetailRowLayout.spacing) {
                    ForEach(collectionCovers.prefix(12)) { item in
                        NavigationLink {
                            LibraryItemRoute(item: item)
                        } label: {
                            LabeledPortraitCard(
                                title: item.browsingCardTitle,
                                imageURL: session.library?.artworkURL(for: item, style: .labeledPortrait),
                                collection: item,
                                width: PosterMetrics.portraitSize.width,
                                height: PosterMetrics.portraitSize.height
                            )
                        }
                        .zelefinPosterButton()
                    }
                }
            }
            .contentMargins(.horizontal, TVHomeLayout.margin, for: .scrollContent)
            .scrollClipDisabled()
            .focusSection()
        }
    }
    #endif

    private var showsOverviewStrip: Bool {
        showsHeaderLine || !visibleJumpBlocks.isEmpty
    }

    /// The counts line is always there: ticking numbers while the totals load, then the real ones.
    private var showsHeaderLine: Bool {
        catalogCounts == nil || catalogCounts?.showsHeaderStats == true
    }

    private var headerStats: ServerCatalogCounts? {
        catalogCounts?.showsHeaderStats == true ? catalogCounts : nil
    }

    private var visibleJumpBlocks: [LibraryPageBlock] {
        [LibraryPageBlock.favorites, .watchlist, .downloaded, .genres].filter { block in
            // The Watchlist is a Jellyfin playlist, and Silo's Jellyfin-compatible API has none.
            !hiddenPageBlocks.contains(block) && !(block == .watchlist && session.isSiloServer)
        }
    }

    #if !os(tvOS)
    /// The library's size as one quiet line (plain numbers in the accent colour, no card), then a row of
    /// equal glass tiles for the shortcuts, as wide as the room cards below. The random-title dice stays in the top bar.
    private var overviewStrip: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsHeaderLine {
                libraryStatsLine(headerStats)
            }
            LibraryGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(visibleJumpBlocks) { block in
                        jumpStripCell(block)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func libraryStatsLine(_ counts: ServerCatalogCounts?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            libraryFact(counts?.movies, "Movies")
            libraryFact(counts?.shows, "Shows")
            libraryFact(counts?.episodes, "Episodes")
            if let videos = counts?.videos, videos > 0 {
                libraryFact(videos, "Videos")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func libraryFact(_ value: Int?, _ label: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
            AnimatedCount(target: Double(value ?? 0), isLoading: value == nil, format: { Int($0.rounded()).formatted(.number.grouping(.automatic)) })
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(AccentPreferences.current)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    @ViewBuilder
    private func jumpStripCell(_ block: LibraryPageBlock) -> some View {
        switch block {
        case .favorites:
            jumpStripLink(block) {
                CatalogBrowseView(title: AppLanguage.string("library.favorites", default: "Favorites"), libraryKind: .favorites, showsBackButton: true)
            }
        case .watchlist:
            jumpStripLink(block) {
                CatalogBrowseView(title: AppLanguage.string("library.watchlist", default: "Watchlist"), libraryKind: .watchlist, showsBackButton: true)
            }
        case .downloaded:
            jumpStripLink(block) {
                DownloadedItemsView()
            }
        case .genres:
            jumpStripLink(block) {
                LibraryGenresView()
            }
        case .collections:
            EmptyView()
        }
    }

    private func jumpStripLink<Destination: View>(
        _ block: LibraryPageBlock,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            LibraryShortcutTile(title: block.title) {
                Image(systemName: block.systemImage)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white)
                    .symbolRenderingMode(.hierarchical)
            }
        }
        .buttonStyle(.plain)
    }
    #endif

    private var collections: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: AppLanguage.string("library.collections", default: "Collections"), showsChevron: false)
            LazyVGrid(columns: PosterGridLayout.columns(for: sidebarLayout), spacing: 20) {
                ForEach(collectionCovers.prefix(12)) { item in
                    NavigationLink {
                        LibraryItemRoute(item: item)
                    } label: {
                        FillingPosterCell { size in
                            LabeledPortraitCard(
                                title: item.browsingCardTitle,
                                imageURL: session.library?.artworkURL(for: item, style: .labeledPortrait),
                                collection: item,
                                width: size.width,
                                height: size.height
                            )
                        }
                    }
                    .zelefinPosterButton()
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func eligibleLibraries(from source: [MediaLibrary]) -> [MediaLibrary] {
        var libraries = HomeLayoutPreferences.libraryTabLibraries(source)
        if session.hidesLiveTV {
            libraries.removeAll { $0.libraryKind == .liveTV }
        }
        return libraries
    }

    private func applyCatalog(_ source: [MediaLibrary]) {
        session.libraryPage.catalog = source
        seedCovers(for: libraries)
    }

    /// The cards on screen stay up while this runs. It isn't tied to the tab: on a slow connection,
    /// leaving the tab cancelled the fetch, and every visit started it over.
    private func refreshInBackground() {
        guard !session.isRefreshingLibraryPage else { return }
        session.isRefreshingLibraryPage = true
        Task {
            await load()
            session.isRefreshingLibraryPage = false
        }
    }

    /// Full fetch: cold start, or pull to refresh.
    private func load() async {
        guard let client = session.library else {
            errorMessage = "Not signed in."
            return
        }
        async let counts = client.serverCatalogCounts()
        do {
            let fetched = try await client.libraries()
            // A refresh that outlived an account switch belongs to the old account.
            guard session.library === client else {
                _ = await counts
                return
            }
            applyCatalog(fetched)
            errorMessage = nil
        } catch is CancellationError {
            _ = await counts
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        let fetchedCounts = await counts
        guard !Task.isCancelled, session.library === client else { return }
        // A cancelled or failed count fetch returns zeros. Keep the last good header
        // so pull-to-refresh does not blank Movies / Shows / Episodes.
        if fetchedCounts.showsHeaderStats || page.catalogCounts == nil {
            session.libraryPage.catalogCounts = fetchedCounts
        }
        await loadDetails(for: libraries)
        if errorMessage == nil, session.library === client {
            session.libraryPage.isLoaded = true
            session.saveLibraryPage()
        }
    }

    /// Fills in cards that have no covers or counts yet, such as a library the user just unhid.
    private func loadMissingDetails() async {
        let missing = libraries.filter { !page.detailedLibraryIDs.contains($0.id) }
        guard !missing.isEmpty else { return }
        await loadDetails(for: missing)
    }

    private func loadDetails(for rooms: [MediaLibrary]) async {
        async let covers: Void = loadCovers(for: rooms)
        async let counts: Void = loadRoomCounts(for: rooms)
        _ = await covers
        _ = await counts
        guard !Task.isCancelled else { return }
        session.libraryPage.detailedLibraryIDs.formUnion(rooms.map(\.id))
    }

    private func loadRoomCounts(for rooms: [MediaLibrary]) async {
        guard let client = session.library else { return }
        await withTaskGroup(of: (String, LibraryRoomCounts).self) { group in
            for library in rooms {
                group.addTask {
                    (library.id, await client.roomCounts(for: library))
                }
            }
            for await (id, counts) in group where session.library === client {
                guard !Task.isCancelled else { return }
                // Same as the header: do not replace a real caption with an empty
                // one from a cancelled refresh.
                if counts.caption != nil || page.roomCounts[id] == nil {
                    session.libraryPage.roomCounts[id] = counts
                }
            }
        }
    }

    private func seedCovers(for rooms: [MediaLibrary]) {
        for library in rooms where library.libraryKind != .liveTV {
            if let existing = covers[library.id], !existing.isEmpty { continue }
            if let items = previewFromHome(library), !items.isEmpty {
                session.libraryPage.covers[library.id] = Array(items.prefix(8))
            }
        }
    }

    private func previewFromHome(_ library: MediaLibrary) -> [MediaItem]? {
        let sections = session.homeLayout.sections
        if let match = sections.first(where: { $0.id == "library-\(library.id)" }) {
            return match.items
        }
        if library.libraryKind == .shows {
            return sections.first(where: { $0.id == "library-shows" })?.items
        }
        return nil
    }

    private func loadCovers(for rooms: [MediaLibrary]) async {
        guard let client = session.library else { return }
        seedCovers(for: rooms)
        await withTaskGroup(of: (String, [MediaItem]).self) { group in
            for library in rooms where library.libraryKind != .liveTV {
                group.addTask {
                    (library.id, await client.previewItems(in: library, limit: 8))
                }
            }
            for await (id, items) in group where !items.isEmpty && session.library === client {
                session.libraryPage.covers[id] = items
            }
        }
    }
}

#if !os(tvOS)
/// Several glass shapes sharing one layer on iOS 26; a plain container before that.
struct LibraryGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// A square glass tile: icon over a short label. Tiles in a row share its width equally.
struct LibraryShortcutTile<Icon: View>: View {
    var title: String
    @ViewBuilder var icon: Icon

    private let shape = PosterMetrics.shape

    var body: some View {
        VStack(spacing: 6) {
            icon
                .frame(height: 26)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: 76)
        .modifier(LibraryTileGlass(shape: shape))
        .contentShape(shape)
    }
}

private struct LibraryTileGlass: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.8) }
        }
    }
}
#endif

#if os(tvOS)
/// Dice in the stats card. Focus is read inside the button label, where tvOS sets it:
/// focused, the cell fills with the accent gradient in the card's own corners and the dice turns dark.
private struct TVRandomDiceLabel: View {
    let face: Int
    let rolling: Bool

    var body: some View {
        TVShortcutTileFace(title: AppLanguage.string("library.random_short", default: "Random")) {
            RandomDiceIcon(face: face)
                .frame(width: 44, height: 44)
                .foregroundStyle(.white)
                .randomDiceSpin(rolling: rolling)
        }
    }
}
#endif

/// Sizes for the sideways row of library cards on iPad and Mac.
enum LibraryRoomRow {
    static let cardWidth: CGFloat = 460
    /// A narrower page, such as a slim iPad window, keeps the stacked list.
    static let minimumPageWidth: CGFloat = 700

    /// Cards too few to run past the edge widen to fill the page, so no gap is left.
    static func width(pageWidth: CGFloat, count: Int) -> CGFloat {
        let count = CGFloat(max(count, 1))
        return max(cardWidth, (pageWidth - 32 - 16 * (count - 1)) / count)
    }
}

private struct LibraryRoomBand: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSurfaces) private var surfaces
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let library: MediaLibrary
    let covers: [MediaItem]
    var showsArtwork = true
    var countCaption: String?
    @AppStorage(LibraryLayoutPreferences.cardPictureKey) private var showsPicture = false
    /// Cinematic backdrop from a collection member when the box set itself has none.
    @State private var memberWashURL: URL?

    private var height: CGFloat {
        168 * sidebarLayout.scale
    }

    private var posterSize: CGSize {
        CGSize(width: 76, height: 114).scaled(by: sidebarLayout.scale)
    }

    private var overlap: CGFloat {
        -24 * sidebarLayout.scale
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(library.displayName)
                    #if os(tvOS)
                    // Smaller and kept on one line, so a long name shrinks instead of breaking mid-word.
                    .font(.system(size: 42, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    #else
                    // One line that shrinks to fit, so a long name never breaks mid-word ("Collec-tions").
                    .font(.title.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    #endif
                    .foregroundStyle(.white)
                if let caption {
                    Text(caption)
                        #if os(tvOS)
                        .font(.system(size: 27, weight: .medium))
                        .lineLimit(1)
                        #else
                        .font(.subheadline.weight(.medium))
                        #endif
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            // minWidth 0 lets a long name wrap inside the phone instead of widening the row.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            if showsArtwork {
                fan
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        .background {
            if showsPicture {
                ZStack {
                    wash
                    LinearGradient(
                        colors: [Color.black.opacity(0.82), Color.black.opacity(0.38), Color.black.opacity(0.12)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
            } else {
                frostedAccent
            }
        }
        .posterCard(cornerRadius: LibraryCardMetrics.cornerRadius)
        .contentShape(LibraryCardMetrics.shape)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(caption.map { "\(library.displayName), \($0)" } ?? library.displayName)
        .task(id: showsPicture ? washLead?.id : nil) {
            await resolveMemberWash()
        }
    }

    /// Same art the fan prefers, so the picture is not stuck on an untagged box set whose backdrop 404s.
    private var washLead: MediaItem? {
        fanArt.first ?? covers.first
    }

    @ViewBuilder
    private var wash: some View {
        if showsArtwork, let url = memberWashURL ?? washURL(for: washLead) {
            PosterImage(url: url, contentMode: .fill)
        } else {
            surfaces.raised
        }
    }

    /// Prefer an image the cover owns; a parent backdrop with no tag 404s for box sets.
    private func washURL(for lead: MediaItem?) -> URL? {
        guard let lead, let client = session.library else { return nil }
        if lead.backdropImageTag != nil || !lead.backdropImageTags.isEmpty {
            return client.backdropURL(for: lead)
        }
        return client.primaryURL(for: lead) ?? client.backdropURL(for: lead)
    }

    private func resolveMemberWash() async {
        memberWashURL = nil
        guard showsPicture, library.libraryKind == .collections || washLead?.kind == .collection,
              let lead = washLead
        else { return }
        let members = await Self.posterMembers(for: lead.id, library: session.library)
        guard !Task.isCancelled else { return }
        for member in members {
            if member.backdropImageTag != nil || !member.backdropImageTags.isEmpty,
               let url = session.library?.backdropURL(for: member)
            {
                memberWashURL = url
                return
            }
        }
        for member in members {
            if let url = session.library?.backdropURL(for: member) ?? session.library?.primaryURL(for: member) {
                memberWashURL = url
                return
            }
        }
    }

    private static func posterMembers(for parentID: String, library: (any LibraryServing)?) async -> [MediaItem] {
        switch library {
        case let client as JellyfinLibraryClient:
            return await client.collectionPosterMembers(parentID: parentID)
        case let client as EmbyLibraryClient:
            return await client.collectionPosterMembers(parentID: parentID)
        default:
            return []
        }
    }

    private var caption: String? {
        if let countCaption, !countCaption.isEmpty { return countCaption }
        switch library.libraryKind {
        case .other:
            return nil
        default:
            let label = library.libraryKind.browseLabel
            if library.displayName.caseInsensitiveCompare(label) == .orderedSame {
                return nil
            }
            return label
        }
    }

    /// Built like the Apple TV side dock: the flat accent canvas with a thin accent edge. No gradient,
    /// no artwork behind the text, so the mini posters carry the card.
    private var frostedAccent: some View {
        surfaces.canvas
            .overlay {
                LibraryCardMetrics.shape
                    .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1)
            }
    }

    private var fanArt: [MediaItem] {
        let usable = covers.filter { item in
            !item.usesGeneratedCollage && (item.primaryImageTag != nil || item.posterURL != nil)
        }
        return Array((usable.isEmpty ? covers : usable).prefix(4))
    }

    @ViewBuilder
    private var fan: some View {
        let art = fanArt
        if art.isEmpty {
            Image(systemName: library.libraryKind.systemImage)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.white.opacity(0.34))
                .frame(width: posterSize.width, height: posterSize.height)
        } else {
            // Fixed stack width so the posters stay inside the row instead of stretching it.
            let step = posterSize.width + overlap
            let width = posterSize.width + step * CGFloat(max(art.count - 1, 0))
            ZStack(alignment: .leading) {
                ForEach(Array(art.enumerated()), id: \.element.id) { index, item in
                    PosterImage(url: session.library?.primaryURL(for: item), contentMode: .fill)
                        .frame(width: posterSize.width, height: posterSize.height)
                        .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)
                        .shadow(color: .black.opacity(0.5), radius: 8, x: -3, y: 2)
                        .offset(x: step * CGFloat(index))
                        .zIndex(Double(index))
                }
            }
            .frame(width: width, height: posterSize.height, alignment: .leading)
        }
    }

}

/// One row of the Arrange list: a library card or the Stats section.
private enum LibraryArrangeItem: Identifiable, Equatable {
    case room(MediaLibrary)
    case stats

    var id: String {
        switch self {
        case let .room(library): library.id
        case .stats: LibraryLayoutPreferences.statsToken
        }
    }
}

/// The Library page's arrangement, as a native grouped list like Settings. Drag the handles to reorder; the eye
/// hides a row. Stats can sit above the library cards (drag it to the top) or below them.
private struct LibraryOrganizeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let libraries: [MediaLibrary]
    @Binding var orderRaw: String
    @Binding var hiddenRaw: String
    @Binding var pageHiddenRaw: String
    @AppStorage(LibraryLayoutPreferences.statsHiddenKey) private var statsHidden = false
    @AppStorage(LibraryLayoutPreferences.cardPictureKey) private var cardPicture = false
    @State private var items: [LibraryArrangeItem] = []

    var body: some View {
        List {
            Section {
                ForEach(items) { item in
                    row(item)
                }
                .onMove(perform: move)
            } header: {
                Text(AppLanguage.string("library.arrange_cards", default: "Library Page"))
            } footer: {
                Text(AppLanguage.string(
                    "library.arrange_footer",
                    default: "Drag the handles to reorder. Drag Stats to the top to show it above your library cards. The eye hides a row."
                ))
            }
            .zelefinRowBackground()

            Section {
                Toggle(AppLanguage.string("library.card_picture", default: "Picture on Library Cards"), isOn: $cardPicture)
            } footer: {
                Text(AppLanguage.string("library.card_picture_footer", default: "Shows each library's artwork behind its name on the cards, instead of the plain card."))
            }
            .zelefinRowBackground()

            Section {
                ForEach(LibraryPageBlock.allCases) { block in
                    Toggle(isOn: blockBinding(block)) {
                        Label(block.title, systemImage: block.systemImage)
                    }
                }
            } header: {
                Text(AppLanguage.string("library.also_on_library", default: "Also on Library"))
            } footer: {
                Text(AppLanguage.string("library.also_on_library_footer", default: "These stay under your rooms. Hide any you don’t need."))
            }
            .zelefinRowBackground()

            Section {
                Button(AppLanguage.string("library.reset_arrangement", default: "Reset arrangement")) {
                    orderRaw = ""
                    hiddenRaw = ""
                    pageHiddenRaw = ""
                    statsHidden = false
                    cardPicture = false
                    items = Self.items(libraries: libraries, orderRaw: "")
                }
            }
            .zelefinRowBackground()
        }
        .zelefinSettingsChrome(title: AppLanguage.string("library.arrange_title", default: "Arrange"), systemImage: "rectangle.3.group.fill")
        #if !os(tvOS)
        .environment(\.editMode, .constant(.active))
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                CloseButton { dismiss() }
            }
        }
        .onAppear {
            if items.isEmpty { items = Self.items(libraries: libraries, orderRaw: orderRaw) }
        }
        .onChange(of: libraries.map(\.id).joined(separator: ",")) {
            items = Self.items(libraries: libraries, orderRaw: orderRaw)
        }
        .onChange(of: orderRaw) { Task { await session.pushDisplayPreferences() } }
        .onChange(of: hiddenRaw) { Task { await session.pushDisplayPreferences() } }
        .onChange(of: pageHiddenRaw) { Task { await session.pushDisplayPreferences() } }
        .task { await session.pullDisplayPreferences() }
    }

    /// The saved order, with Stats first when the saved order says so and last otherwise.
    private static func items(libraries: [MediaLibrary], orderRaw: String) -> [LibraryArrangeItem] {
        let rooms = LibraryLayoutPreferences.arranged(libraries, orderRaw: orderRaw).map(LibraryArrangeItem.room)
        return LibraryLayoutPreferences.statsAbove(orderRaw: orderRaw) ? [.stats] + rooms : rooms + [.stats]
    }

    @ViewBuilder
    private func row(_ item: LibraryArrangeItem) -> some View {
        switch item {
        case let .room(library):
            let shown = !LibraryLayoutPreferences.resolvedHidden(from: hiddenRaw, libraries: libraries).contains(library.id)
            arrangeRow(title: library.name, systemImage: Self.symbol(for: library), shown: shown) {
                setShown(!shown, id: library.id)
            }
        case .stats:
            arrangeRow(
                title: AppLanguage.string("stats.title", default: "Stats"),
                systemImage: "chart.bar.fill",
                shown: !statsHidden
            ) {
                statsHidden.toggle()
            }
        }
    }

    private static func symbol(for library: MediaLibrary) -> String {
        switch library.libraryKind {
        case .movies: "film.fill"
        case .shows: "tv.fill"
        case .liveTV: "antenna.radiowaves.left.and.right"
        case .youTube: "play.rectangle.fill"
        default: "square.stack.fill"
        }
    }

    private func arrangeRow(title: String, systemImage: String, shown: Bool, toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(AccentPreferences.current)
                .frame(width: 28)
            Text(title)
                .foregroundStyle(shown ? .primary : .secondary)
            Spacer(minLength: 8)
            Button(action: toggle) {
                Image(systemName: shown ? "eye" : "eye.slash")
                    .foregroundStyle(shown ? AccentPreferences.current : Color.secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shown ? AppLanguage.string("ui.hide", default: "Hide") : "Show")
        }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var next = items
        next.move(fromOffsets: offsets, toOffset: destination)
        // Stats only has two places, so it snaps to whichever end it was dropped nearer: top or bottom.
        if let index = next.firstIndex(of: .stats), index != 0, index != next.count - 1 {
            next.remove(at: index)
            if index * 2 < next.count {
                next.insert(.stats, at: 0)
            } else {
                next.append(.stats)
            }
        }
        withAnimation(.smooth(duration: 0.22)) { items = next }
        let rooms = next.compactMap { item -> MediaLibrary? in
            if case let .room(library) = item { library } else { nil }
        }
        orderRaw = LibraryLayoutPreferences.orderRaw(from: rooms, statsAbove: next.first == .stats)
    }

    private func setShown(_ shown: Bool, id: String) {
        var hidden = LibraryLayoutPreferences.resolvedHidden(from: hiddenRaw, libraries: libraries)
        if shown {
            hidden.remove(id)
        } else {
            hidden.insert(id)
        }
        hiddenRaw = LibraryLayoutPreferences.hiddenRaw(from: hidden)
    }

    private func blockBinding(_ block: LibraryPageBlock) -> Binding<Bool> {
        Binding(
            get: { !LibraryLayoutPreferences.hiddenBlocks(from: pageHiddenRaw).contains(block) },
            set: { isOn in
                var hidden = LibraryLayoutPreferences.hiddenBlocks(from: pageHiddenRaw)
                if isOn {
                    hidden.remove(block)
                } else {
                    hidden.insert(block)
                }
                pageHiddenRaw = LibraryLayoutPreferences.pageHiddenRaw(from: hidden)
            }
        )
    }
}

struct LibraryGenresView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @State private var genres: [MediaItem] = []
    @State private var isLoading = true

    private var columns: [GridItem] {
        PosterGridLayout.columns(for: sidebarLayout)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView(showsIndicators: true) {
                    if isLoading {
                        PageLoadingIndicator()
                    } else if genres.isEmpty {
                        ContentUnavailableView(
                            AppLanguage.string("library.no_genres", default: "No Genres"),
                            systemImage: "square.grid.2x2",
                            description: Text(AppLanguage.string("library.no_genres_body", default: "Genres from your libraries will show up here."))
                        )
                        .padding(.top, 40)
                    } else {
                        LazyVGrid(columns: columns, spacing: PosterGridLayout.gridRowSpacing) {
                            ForEach(GenreOrder.shuffled(genres, name: \.name)) { genre in
                                NavigationLink {
                                    CatalogGridView(title: genre.name, query: .genre(genre.id))
                                } label: {
                                    FillingPosterCell { size in
                                        GenrePosterCard(
                                            title: genre.name,
                                            imageURL: session.library?.artworkURL(for: genre, style: .labeledPortrait),
                                            width: size.width,
                                            height: size.height
                                        )
                                    }
                                }
                                .zelefinPosterButton()
                                .id(genre.id)
                            }
                        }
                        .padding(PosterGridLayout.pushedGridInsets)
                        #if !os(tvOS)
                        .padding(.trailing, 14)
                        #endif
                    }
                }
                if !genres.isEmpty {
                    CatalogAlphabetRail(items: genres) { id in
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
        #endif
        .zelefinPageBackground()
        .zelefinScrollEdgeBlur()
        .zelefinPinnedBottomEdge()
        .catalogPushedChrome(title: AppLanguage.string("library.genres", default: "Genres")) { EmptyView() }
        .task { await load() }
    }

    private func load() async {
        if let cached = session.homeLayout.sections.first(where: { $0.id == "genres" })?.items, !cached.isEmpty {
            genres = cached
            isLoading = false
            return
        }
        genres = await session.library?.genresSectionIgnoringErrors()?.items ?? []
        isLoading = false
    }
}

struct LibraryItemsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let library: MediaLibrary
    @State private var items: [MediaItem] = []
    @State private var isLoading = true
    @State private var query = CatalogBrowseQuery.default
    @State private var options = CatalogFilterOptions()
    @State private var showFilters = false
    @State private var showSort = false
    @State private var indexProgress: CatalogIndexProgress?
    @State private var searchTerm = ""
    @FocusState private var searchFocused: Bool

    private var columns: [GridItem] {
        PosterGridLayout.columns(for: sidebarLayout)
    }

    /// Padding around the poster grid. Apple TV aligns pushed grids on Home's margin,
    /// since these pages run from the dock to the screen's right edge.
    private var gridInsets: EdgeInsets {
        #if os(tvOS)
        EdgeInsets(top: 24, leading: TVHomeLayout.margin, bottom: 48, trailing: TVHomeLayout.margin)
        #else
        EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 30)
        #endif
    }

    private var trimmedSearch: String {
        searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The library's titles, narrowed to the search. The whole library is already loaded, so this
    /// never reaches outside it.
    private var shownItems: [MediaItem] {
        guard !trimmedSearch.isEmpty else { return items }
        return items.filter { $0.name.localizedStandardContains(trimmedSearch) }
    }

    var body: some View {
        if library.libraryKind == .liveTV, !session.isSiloServer {
            LiveTVView(showsBackButton: true)
        } else {
            catalogBody
        }
    }

    private var catalogBody: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView(showsIndicators: true) {
                    if isLoading && items.isEmpty {
                        PageLoadingIndicator()
                    } else if !items.isEmpty, shownItems.isEmpty {
                        ContentUnavailableView(
                            AppLanguage.string("library.no_results", default: "No Results"),
                            systemImage: "magnifyingglass",
                            description: Text(String(format: AppLanguage.string("library.search_no_match", default: "Nothing in %@ matches “%@”."), library.name, trimmedSearch))
                        )
                        .padding(.top, 40)
                    } else if items.isEmpty {
                        ContentUnavailableView(
                            query.isDefault ? AppLanguage.string("library.no_titles", default: "No Titles Yet") : "No Matches",
                            systemImage: "rectangle.stack",
                            description: Text(query.isDefault ? AppLanguage.string("library.no_titles_body", default: "Titles from this library will show up here.") : AppLanguage.string("library.no_matches_body", default: "No titles match these filters."))
                        )
                        .padding(.top, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            CatalogIndexBar(progress: indexProgress)
                            LazyVGrid(columns: columns, spacing: PosterGridLayout.gridRowSpacing) {
                                LetterSectionedItems(items: shownItems, sectioned: query.sort == .name && trimmedSearch.isEmpty) { item in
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
                            .padding(gridInsets)
                        }
                    }
                }
                if !shownItems.isEmpty {
                    CatalogAlphabetRail(items: shownItems, sectioned: query.sort == .name && trimmedSearch.isEmpty) { id in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                }
            }
        }
        .zelefinPageBackground()
        .zelefinScrollEdgeBlur()
        .zelefinPinnedBottomEdge()
        .catalogPushedChrome(title: library.displayName) {
            HStack(spacing: 8) {
                CatalogFilterSortButtons(
                    filterCount: query.activeFilterCount,
                    sortTitle: query.sort.title,
                    onSort: { showSort = true },
                    onFilter: { showFilters = true }
                )
                #if targetEnvironment(macCatalyst)
                MacSearchPill(term: $searchTerm, prompt: "Search \(library.name)", focused: $searchFocused, width: 240)
                #endif
            }
        }
        .catalogFilterSheets(
            query: $query,
            options: options,
            showFilters: $showFilters,
            showSort: $showSort
        )
        .task { await loadOptions() }
        .task(id: library.id) {
            let stored = CatalogQueryStore.load(key: CatalogQueryStore.key(kind: library.libraryKind, libraryID: library.id, userID: session.session?.userID))
            if query != stored {
                query = stored
            }
            await load()
        }
        .onChange(of: query) { _, next in
            CatalogQueryStore.save(key: CatalogQueryStore.key(kind: library.libraryKind, libraryID: library.id, userID: session.session?.userID), query: next)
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
        guard let client = session.library else { return }
        options = await client.catalogFilterOptions(for: library)
    }

    private func load() async {
        guard let client = session.library else {
            if items.isEmpty {
                items = []
                isLoading = false
            }
            indexProgress = nil
            return
        }
        if items.isEmpty, query.isDefault,
           let remembered = session.rememberedLibraryItems(libraryID: library.id), !remembered.isEmpty {
            items = remembered
            isLoading = false
        }
        let protectingCached = !items.isEmpty
        if !protectingCached {
            isLoading = true
        }
        do {
            let fresh = try await client.items(in: library, query: query) { update in
                if !protectingCached {
                    indexProgress = .listing(loaded: update.items.count, total: update.totalCount)
                    CatalogIndexLiveActivity.sync(indexProgress)
                }
                guard !update.items.isEmpty else { return }
                if protectingCached, update.items.count < items.count { return }
                items = update.items
                isLoading = false
            }
            if !fresh.isEmpty || !query.isDefault {
                items = fresh
                if query.isDefault {
                    session.rememberLibraryItems(fresh, libraryID: library.id)
                }
            }
        } catch is CancellationError {
            // Keep the grid when a push cancels this task.
            return
        } catch {
            if items.isEmpty {
                items = []
            }
        }
        isLoading = false
        await finishArtwork(for: items, client: client)
    }

    private func finishArtwork(for items: [MediaItem], client: any LibraryServing) async {
        guard PosterPrefetcher.prefetchesPosters(for: library.libraryKind), !items.isEmpty else {
            indexProgress = nil
            CatalogIndexLiveActivity.sync(nil)
            return
        }
        let urls = PosterPrefetcher.posterURLs(for: items, library: client)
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


/// A library's page. Apple TV opens the same page the dock shows, so Movies and Shows look and behave
/// the same wherever you reach them from.
struct LibraryRoomPage: View {
    let library: MediaLibrary

    var body: some View {
        #if os(tvOS)
        CatalogBrowseView(
            title: library.name,
            libraryKind: library.libraryKind,
            libraryID: library.id,
            showsBackButton: true
        )
        #else
        LibraryItemsView(library: library)
        #endif
    }
}
