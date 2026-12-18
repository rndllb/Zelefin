import SwiftUI

struct CatalogBrowseView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let title: String
    let libraryKind: LibraryKind
    var catalogKinds: [LibraryKind]? = nil
    var libraryID: String? = nil
    var showsBackButton = false
    var queryStorageKey: String? = nil
    var seededQuery: CatalogBrowseQuery? = nil

    @State private var items: [MediaItem] = []
    @State private var isLoading = true
    @State private var query = CatalogBrowseQuery.default
    @State private var options = CatalogFilterOptions()
    @State private var showFilters = false
    @State private var showSort = false
    @State private var indexProgress: CatalogIndexProgress?
    @State private var headerVisible = true

    private var columns: [GridItem] {
        PosterGridLayout.columns(for: sidebarLayout)
    }

    private var effectiveKinds: [LibraryKind] {
        catalogKinds ?? [libraryKind]
    }

    private var storedQueryKey: String {
        queryStorageKey ?? CatalogQueryStore.key(kind: libraryKind, libraryID: libraryID, userID: session.session?.userID)
    }

    private var emptyMessage: String {
        if !query.isDefault {
            return "No titles match these filters."
        }
        switch libraryKind {
        case .movies: return "Movies from this server will show up here."
        case .shows: return "Shows from this server will show up here."
        case .youTube: return "Channels from TubeArchivist will show up here."
        case .collections: return "Collections from this server will show up here."
        case .favorites: return "Movies and shows you mark as favorites will show up here."
        case .watchlist: return "Titles you add to Watchlist will show up here."
        default: return "Titles from this server will show up here."
        }
    }

    private var emptySymbol: String {
        switch libraryKind {
        case .shows: "tv"
        case .youTube: "play.rectangle.fill"
        case .collections: "square.grid.2x2.fill"
        case .favorites: "heart.fill"
        case .watchlist: "text.badge.plus"
        default: "film"
        }
    }

    /// Apple TV has one catalog page: the one the dock shows. Reaching it from Library or Home pushes that same
    /// page, so it never swaps to a separate "pushed" header.
    private var usesPushedChrome: Bool {
        #if os(tvOS)
        false
        #else
        showsBackButton
        #endif
    }

    private var gridTopPadding: CGFloat {
        if usesPushedChrome { return 0 }
        if RootPageChrome.showsTitle { return RootPageChrome.headerRowHeight }
        if tabBarPlacement == .sidebar { return RootPageChrome.headerRowHeight }
        return 0
    }

    /// Padding around the poster grid. Apple TV pages are full-bleed past the dock, so the
    /// grid always carries the Home margin itself — including root Movies/Shows.
    private var gridInsets: EdgeInsets {
        #if os(tvOS)
        EdgeInsets(
            top: 28,
            leading: TVHomeLayout.margin,
            bottom: 48,
            trailing: TVHomeLayout.margin
        )
        #else
        EdgeInsets(
            top: PosterGridLayout.horizontalInset,
            leading: PosterGridLayout.horizontalInset,
            bottom: PosterGridLayout.horizontalInset + 32,
            trailing: PosterGridLayout.horizontalInset + 14
        )
        #endif
    }

    #if os(tvOS)
    @AppStorage(TVDockPosition.storageKey) private var dockPositionRaw = TVDockPosition.side.rawValue
    private var dockIsOnTop: Bool { TVDockPosition.resolve(dockPositionRaw) == .top }

    /// Root catalog header in the Library page's style: a large title with sort and filter
    /// at its right end, instead of the phone's floating pill over the posters.
    private var tvHeader: some View {
        // Drawn to read as part of the top dock's row: the title sits left of the capsule and the sort/filter pill
        // between the capsule and the profile button, all on the capsule's centre line.
        HStack(alignment: .center, spacing: 24) {
            Text(title)
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 330, alignment: .leading)
            Spacer(minLength: 24)
            // With the top dock the control lives in the dock's own row (see `tvDockAccessory`), so focus runs
            // Search, Sort & Filter, profile without leaving the row.
            if !dockIsOnTop {
                CatalogFilterSortButtons(
                    filterCount: query.activeFilterCount,
                    sortTitle: query.sort.title,
                    onSort: { showSort = true },
                    onFilter: { showFilters = true },
                    compact: true
                )
            }
        }
        .frame(height: 80)
        .frame(maxWidth: .infinity)
        .padding(.leading, 84)
        .padding(.trailing, TVHomeLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 28)
    }
    #endif

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView(showsIndicators: true) {
                    #if os(tvOS)
                    if !usesPushedChrome {
                        tvHeader
                    }
                    #endif
                    if isLoading && items.isEmpty {
                        PageLoadingIndicator()
                    } else if items.isEmpty {
                        ContentUnavailableView(
                            query.isDefault ? "No Titles Yet" : "No Matches",
                            systemImage: emptySymbol,
                            description: Text(emptyMessage)
                        )
                        .padding(.top, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            CatalogIndexBar(progress: indexProgress)
                            LazyVGrid(columns: columns, spacing: PosterGridLayout.gridRowSpacing) {
                                LetterSectionedItems(items: items, sectioned: query.sort == .name) { item in
                                    NavigationLink {
                                        LibraryItemRoute(item: item)
                                    } label: {
                                        if item.kind == .collection || libraryKind == .collections {
                                            FillingPosterCell { size in
                                                LabeledPortraitCard(
                                                    title: item.browsingCardTitle,
                                                    imageURL: session.library?.artworkURL(for: item, style: .labeledPortrait),
                                                    collection: item,
                                                    width: size.width,
                                                    height: size.height
                                                )
                                            }
                                        } else {
                                            FillingPortraitPoster(
                                                item: item,
                                                imageURL: session.library?.primaryURL(for: item)
                                            )
                                        }
                                    }
                                    .zelefinPosterButton()
                                    .id(item.id)
                                }
                            }
                            .padding(gridInsets)
                        }
                        .padding(.top, gridTopPadding)
                    }
                }
                if !items.isEmpty {
                    CatalogAlphabetRail(items: items, sectioned: query.sort == .name) { id in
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
        #else
        .zelefinScrollEdgeBlur()
        .zelefinPinnedBottomEdge()
        .zelefinHeaderScrollVisibility($headerVisible)
        #endif
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .zelefinPageBackground("catalog:\(libraryID ?? title)")
        .catalogBrowsePageChrome(
            isPushed: usesPushedChrome,
            title: title,
            headerVisible: headerVisible,
            filterCount: query.activeFilterCount,
            sortTitle: query.sort.title,
            showFilters: $showFilters,
            showSort: $showSort
        )
        .animation(ZelefinMotion.sidebarChrome, value: tabBarPlacement)
        .catalogFilterSheets(
            query: $query,
            options: options,
            showFilters: $showFilters,
            showSort: $showSort
        )
        .task { await loadOptions() }
        .task {
            query = seededQuery ?? CatalogQueryStore.load(key: storedQueryKey)
            await load()
        }
        .onChange(of: query) { _, next in
            CatalogQueryStore.save(key: storedQueryKey, query: next)
            guard !showFilters, !showSort else { return }
            Task { await load() }
        }
        .onChange(of: showFilters) { _, open in
            if !open { Task { await load() } }
        }
        .onChange(of: showSort) { _, open in
            if !open { Task { await load() } }
        }
        .onChange(of: session.libraries) { _, _ in
            Task { await load() }
        }
    }

    private func loadOptions() async {
        guard let library = session.library else { return }
        if let libraryID, let match = session.libraries.first(where: { $0.id == libraryID }) {
            options = await library.catalogFilterOptions(for: match)
        } else if effectiveKinds.count == 1 {
            options = await library.catalogFilterOptions(for: effectiveKinds[0])
        } else {
            options = await library.mixedCatalogFilterOptions()
        }
    }

    /// The page shows the same titles as the dock's page for this kind, so it shares that page's saved catalog and
    /// opens as fast. A library opened from Library is the same list whenever it is the only one of its kind.
    private var isRootDefaultCatalog: Bool {
        guard queryStorageKey == nil, query.isDefault, effectiveKinds.count == 1 else { return false }
        guard let libraryID else { return true }
        let sameKind = session.libraries.filter { $0.libraryKind == libraryKind }
        return sameKind.count == 1 && sameKind[0].id == libraryID
    }

    private func load() async {
        // Paint from the warm/disk catalog so dock switches do not flash empty.
        if isRootDefaultCatalog, items.isEmpty,
           let cached = session.cachedCatalog(kind: libraryKind), !cached.isEmpty {
            items = Self.unique(cached)
            isLoading = false
        }
        guard let library = session.library else {
            isLoading = false
            indexProgress = nil
            return
        }
        var catalog = session.libraries
        if catalog.isEmpty {
            catalog = (try? await library.libraries()) ?? []
        }
        if let libraryID {
            catalog = catalog.filter { $0.id == libraryID }
        }
        let showingCachedDefault = query.isDefault && !items.isEmpty
        // Index UI only on first open / cold start — not every Movies↔Shows dock visit.
        let showIndex = !(isRootDefaultCatalog && session.hasFinishedCatalogIndex(kind: libraryKind))
        let fresh: [MediaItem]
        if effectiveKinds.count == 1 {
            fresh = await library.browseCatalog(
                kind: effectiveKinds[0],
                libraries: catalog,
                query: query
            ) { update in
                applyListing(update, protectingCachedDefault: showingCachedDefault, showIndex: showIndex)
            }
        } else {
            fresh = await library.browseCatalogKinds(
                kinds: effectiveKinds,
                libraries: catalog,
                query: query
            ) { update in
                applyListing(update, protectingCachedDefault: showingCachedDefault, showIndex: showIndex)
            }
        }
        if !fresh.isEmpty || !query.isDefault {
            items = Self.unique(fresh)
            if isRootDefaultCatalog {
                session.saveCatalog(fresh, kind: effectiveKinds[0])
            }
        }
        isLoading = false
        await finishArtwork(
            for: fresh.isEmpty ? items : fresh,
            library: library,
            showIndex: showIndex
        )
        if isRootDefaultCatalog, showIndex {
            session.markCatalogIndexFinished(kind: libraryKind)
        }
    }

    /// A server can list the same title twice (the same movie in two libraries, or a page boundary that overlaps).
    /// The grid needs one entry per id or it lays out wrongly and slowly.
    private static func unique(_ list: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    private func applyListing(
        _ update: CatalogPageUpdate,
        protectingCachedDefault: Bool,
        showIndex: Bool
    ) {
        if showIndex {
            indexProgress = .listing(loaded: update.items.count, total: update.totalCount)
            CatalogIndexLiveActivity.sync(indexProgress)
        }
        guard !update.items.isEmpty else { return }
        if protectingCachedDefault, update.items.count < items.count { return }
        items = Self.unique(update.items)
        isLoading = false
    }

    private func finishArtwork(
        for items: [MediaItem],
        library: any LibraryServing,
        showIndex: Bool
    ) async {
        guard PosterPrefetcher.prefetchesPosters(for: libraryKind), !items.isEmpty else {
            indexProgress = nil
            CatalogIndexLiveActivity.sync(nil)
            return
        }
        let urls = PosterPrefetcher.posterURLs(for: items, library: library)
        if showIndex {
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
        } else {
            // Quiet warm for missing posters after the first index this session.
            indexProgress = nil
            CatalogIndexLiveActivity.sync(nil)
            await PosterPrefetcher.download(urls)
        }
    }
}

private extension View {
    @ViewBuilder
    func catalogBrowsePageChrome(
        isPushed: Bool,
        title: String,
        headerVisible: Bool,
        filterCount: Int,
        sortTitle: String,
        showFilters: Binding<Bool>,
        showSort: Binding<Bool>
    ) -> some View {
        if isPushed {
            #if os(tvOS)
            catalogPushedChrome(
                title: title,
                filterCount: filterCount,
                sortTitle: sortTitle,
                showFilters: showFilters,
                showSort: showSort
            )
            #else
            self
                .zelefinPushedChrome(title: title, hidesToolbarBackground: false) {
                    CatalogFilterSortButtons(
                        filterCount: filterCount,
                        sortTitle: sortTitle,
                        onSort: { showSort.wrappedValue = true },
                        onFilter: { showFilters.wrappedValue = true }
                    )
                }
                .zelefinScrollEdgeBlur()
            #endif
        } else {
            #if os(tvOS)
            // Apple TV root pages carry their title and sort/filter in the scroll content, drawn to line up with the
            // dock row, so the dock floats over this page wherever it was opened from.
            self.tvDockFloatsOverPage()
                .tvDockAccessory(filterCount: filterCount, sortTitle: sortTitle) {
                    showFilters.wrappedValue = true
                }
            #else
            self
                .toolbar(.hidden, for: .navigationBar)
                .overlay(alignment: .top) {
                    FloatingPageHeader(
                        title: title,
                        isVisible: RootPageChrome.showsTitle ? headerVisible : true,
                        liftsIntoPadTabBar: true
                    ) {
                        CatalogFilterSortButtons(
                            filterCount: filterCount,
                            sortTitle: sortTitle,
                            onSort: { showSort.wrappedValue = true },
                            onFilter: { showFilters.wrappedValue = true }
                        )
                    }
                }
            #endif
        }
    }
}
