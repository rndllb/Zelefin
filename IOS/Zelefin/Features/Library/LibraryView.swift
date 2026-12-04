import SwiftUI

/// Library rows take the width of the page they are on. Backdrop art has its own ideal
/// width; that must not become the row width on iPhone.
enum LibraryPageLayout {
    static func contentWidth(pageWidth: CGFloat) -> CGFloat? {
        guard pageWidth.isFinite, pageWidth > 1 else { return nil }
        return pageWidth
    }
}

struct LibraryView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @AppStorage(LibraryLayoutPreferences.orderKey) private var libraryOrderRaw = ""
    @AppStorage(LibraryLayoutPreferences.hiddenKey) private var libraryHiddenRaw = ""
    @AppStorage(LibraryLayoutPreferences.pageHiddenKey) private var pageHiddenRaw = ""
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
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                            VStack(alignment: .leading, spacing: 16) {
                                if let catalogCounts, catalogCounts.showsHeaderStats {
                                    LibraryServerStats(counts: catalogCounts)
                                }
                                rooms
                            }
                            if showsJumpRow {
                                jumpRow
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
                .ignoresSafeArea(.container, edges: [.horizontal, .top])
                #endif
            }
        }
        .background(Color.zelefinPage.ignoresSafeArea())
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

    private var rooms: some View {
        VStack(spacing: 12) {
            ForEach(libraries) { library in
                NavigationLink {
                    LibraryItemsView(library: library)
                } label: {
                    LibraryRoomBand(
                        library: library,
                        covers: covers[library.id] ?? [],
                        showsArtwork: library.libraryKind != .liveTV,
                        countCaption: roomCounts[library.id]?.caption
                    )
                }
                .zelefinPosterButton()
            }
        }
        .padding(.horizontal, 16)
    }

    #if os(tvOS)
    /// Apple TV library, laid out like Home: a plain header, then sideways shelves on
    /// Home's margin instead of the phone's stacked bands and grids. No hero on this page.
    /// The page itself starts at the dock (see `TVDockLayout`), so the header and shelves
    /// land on the same margin as Home's instead of sitting an extra margin in.
    private func tvLibraryContent(pageWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 40) {
            tvHeader
            tvRoomsShelf
            if showsJumpRow {
                tvJumpShelf(pageWidth: pageWidth)
            }
            if !collectionCovers.isEmpty {
                tvCollectionsShelf
            }
        }
        .frame(width: LibraryPageLayout.contentWidth(pageWidth: pageWidth), alignment: .leading)
        .padding(.top, 96)
        .padding(.bottom, 48)
    }

    /// Plain page header at Home's margin — no hero banner on this page. The server stats
    /// get the same card they have on iOS, under the title, with the random-title button
    /// from iOS at the card's right end.
    private var tvHeader: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(AppLanguage.string("library.title", default: "Library"))
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(.white)
            if let catalogCounts, catalogCounts.showsHeaderStats {
                ZStack(alignment: .trailing) {
                    LibraryServerStats(counts: catalogCounts, trailingContentInset: 129)
                    // The dice is the card's right-most cell: same hairline divider as
                    // between the stats, and no fill of its own until it is focused.
                    HStack(spacing: 20) {
                        Rectangle()
                            .fill(Color.white.opacity(0.16))
                            .frame(width: 1, height: 44)
                        tvRandomButton
                    }
                    .padding(.trailing, 28)
                }
            }
        }
        .padding(.horizontal, TVHomeLayout.margin)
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
        // Two wide on Apple TV, with the same card iOS and Mac use, scaled up so the
        // cards stand taller. The TV-only card this replaces lost its title on the
        // Collections card once artwork loaded.
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible(), spacing: 28)],
            spacing: 28
        ) {
            ForEach(libraries) { library in
                NavigationLink {
                    LibraryItemsView(library: library)
                } label: {
                    LibraryRoomBand(
                        library: library,
                        covers: covers[library.id] ?? [],
                        showsArtwork: library.libraryKind != .liveTV,
                        countCaption: roomCounts[library.id]?.caption
                    )
                    .environment(\.zelefinSidebarLayout, ZelefinSidebarLayout(scale: 1.5, contentWidth: 0, expandedWidth: 0))
                }
                .zelefinPosterButton()
            }
        }
        .padding(.horizontal, TVHomeLayout.margin)
        .focusSection()
    }

    /// Browse tiles spread across the same width as the stats card above them.
    private func tvJumpShelf(pageWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: AppLanguage.string("library.browse", default: "Browse"), showsChevron: false)
            HStack(spacing: DetailRowLayout.spacing) {
                ForEach(visibleJumpBlocks) { block in
                    jumpTile(block)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, TVHomeLayout.margin)
            .focusSection()
        }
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

    private var showsJumpRow: Bool {
        visibleJumpBlocks.isEmpty == false
    }

    private var visibleJumpBlocks: [LibraryPageBlock] {
        [LibraryPageBlock.favorites, .watchlist, .downloaded, .genres].filter { block in
            // The Watchlist is a Jellyfin playlist, and Silo's Jellyfin-compatible API has none.
            !hiddenPageBlocks.contains(block) && !(block == .watchlist && session.isSiloServer)
        }
    }

    private var jumpRow: some View {
        HStack(spacing: 10) {
            ForEach(visibleJumpBlocks) { block in
                jumpTile(block)
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func jumpTile(_ block: LibraryPageBlock) -> some View {
        switch block {
        case .favorites:
            jumpLink(block.title, systemImage: block.systemImage) {
                CatalogBrowseView(title: AppLanguage.string("library.favorites", default: "Favorites"), libraryKind: .favorites, showsBackButton: true)
            }
        case .watchlist:
            jumpLink(block.title, systemImage: block.systemImage) {
                CatalogBrowseView(title: AppLanguage.string("library.watchlist", default: "Watchlist"), libraryKind: .watchlist, showsBackButton: true)
            }
        case .downloaded:
            jumpLink(block.title, systemImage: block.systemImage) {
                DownloadedItemsView()
            }
        case .genres:
            jumpLink(block.title, systemImage: block.systemImage) {
                LibraryGenresView()
            }
        case .collections:
            EmptyView()
        }
    }

    private func jumpLink<Destination: View>(
        _ title: String,
        systemImage: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            LibraryJumpTile(title: title, systemImage: systemImage)
        }
        .zelefinPosterButton()
    }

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

private struct LibraryServerStats: View {
    @Environment(\.zelefinSurfaces) private var surfaces
    let counts: ServerCatalogCounts
    /// Width kept clear at the card's trailing end (the TV dice cell sits there), so the
    /// four stats divide the remaining width equally and each stays centred in its segment.
    var trailingContentInset: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            fact(counts.movies, label: "Movies")
            divider
            fact(counts.shows, label: "Shows")
            divider
            fact(counts.episodes, label: "Episodes")
            if counts.videos > 0 {
                divider
                fact(counts.videos, label: "Videos")
            }
        }
        .padding(.trailing, trailingContentInset)
        .frame(height: cardHeight)
        .background(surfaces.raised)
        .posterCard(cornerRadius: 16)
        #if os(tvOS)
        // The TV header already sits on Home's margin, so the card spans that full width.
        .padding(.horizontal, 0)
        #else
        .padding(.horizontal, 16)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    private var cardHeight: CGFloat {
        #if os(tvOS)
        96
        #else
        64
        #endif
    }

    private var summary: String {
        var parts = [
            "\(formatted(counts.movies)) movies",
            "\(formatted(counts.shows)) shows",
            "\(formatted(counts.episodes)) episodes"
        ]
        if counts.videos > 0 {
            parts.append("\(formatted(counts.videos)) videos")
        }
        return parts.joined(separator: ", ")
    }

    private func fact(_ value: Int, label: String) -> some View {
        VStack(spacing: factSpacing) {
            Text(formatted(value))
                .font(valueFont)
                .foregroundStyle(.white)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(labelFont)
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var factSpacing: CGFloat {
        #if os(tvOS)
        4
        #else
        2
        #endif
    }

    private var valueFont: Font {
        #if os(tvOS)
        .system(size: 34, weight: .semibold)
        #else
        .title3.weight(.semibold)
        #endif
    }

    private var labelFont: Font {
        #if os(tvOS)
        .system(size: 20, weight: .medium)
        #else
        .caption.weight(.medium)
        #endif
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: dividerHeight)
    }

    private var dividerHeight: CGFloat {
        #if os(tvOS)
        44
        #else
        28
        #endif
    }

    private func formatted(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic))
    }
}

#if os(tvOS)
/// Dice in the stats card. Focus is read inside the button label, where tvOS sets it:
/// focused, the cell fills with the accent gradient in the card's own corners and the dice turns dark.
private struct TVRandomDiceLabel: View {
    @Environment(\.isFocused) private var isFocused
    let face: Int
    let rolling: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    var body: some View {
        RandomDiceIcon(face: face)
            .frame(width: 52, height: 52)
            .foregroundStyle(isFocused ? .black : .white)
            .randomDiceSpin(rolling: rolling)
            .frame(width: 80, height: 80)
            .background {
                if isFocused {
                    shape.fill(LinearGradient.zelefinAccentFocus)
                }
            }
            .contentShape(shape)
            .scaleEffect(isFocused ? 1.08 : 1)
            .animation(.easeOut(duration: 0.16), value: isFocused)
    }
}
#endif

private struct LibraryRoomBand: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSurfaces) private var surfaces
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let library: MediaLibrary
    let covers: [MediaItem]
    var showsArtwork = true
    var countCaption: String?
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

    /// Same art the fan prefers — tagged posters — so the wash is not stuck on an
    /// untagged box set whose parent-backdrop URL 404s into the raised fill.
    private var washLead: MediaItem? {
        fanArt.first ?? covers.first
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(library.displayName)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                if let caption {
                    Text(caption)
                        .font(.subheadline.weight(.medium))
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
            ZStack {
                wash
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.82),
                        Color.black.opacity(0.38),
                        Color.black.opacity(0.12)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
        .posterCard(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(caption.map { "\(library.displayName), \($0)" } ?? library.displayName)
        .task(id: washLead?.id) {
            await resolveMemberWash()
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

    @ViewBuilder
    private var wash: some View {
        if showsArtwork, let url = memberWashURL ?? washURL(for: washLead) {
            PosterImage(url: url, contentMode: .fill)
        } else {
            surfaces.raised
        }
    }

    /// Prefer an image the cover owns. `backdropURL` can return a parent Backdrop
    /// with no tag that 404s for box sets, which left Collections on a blank fill
    /// even though the fan posters on the right loaded fine.
    private func washURL(for lead: MediaItem?) -> URL? {
        guard let lead, let client = session.library else { return nil }
        if lead.backdropImageTag != nil || !lead.backdropImageTags.isEmpty {
            return client.backdropURL(for: lead)
        }
        return client.primaryURL(for: lead) ?? client.backdropURL(for: lead)
    }

    private func resolveMemberWash() async {
        memberWashURL = nil
        guard library.libraryKind == .collections || washLead?.kind == .collection,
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
            if let url = session.library?.backdropURL(for: member)
                ?? session.library?.primaryURL(for: member)
            {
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
                        .posterCard(cornerRadius: 8)
                        .shadow(color: .black.opacity(0.5), radius: 8, x: -3, y: 2)
                        .offset(x: step * CGFloat(index))
                        .zIndex(Double(index))
                }
            }
            .frame(width: width, height: posterSize.height, alignment: .leading)
        }
    }

}

private struct LibraryJumpTile: View {
    @Environment(\.zelefinSurfaces) private var surfaces
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: tileSpacing) {
            Image(systemName: systemImage)
                .font(iconFont)
                .foregroundStyle(.white)
                .symbolRenderingMode(.hierarchical)
            Text(title)
                .font(titleFont)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .frame(height: tileHeight)
        .background(surfaces.raised)
        .posterCard(cornerRadius: 14)
        .accessibilityLabel(title)
    }

    private var tileSpacing: CGFloat {
        #if os(tvOS)
        12
        #else
        8
        #endif
    }

    private var tileHeight: CGFloat {
        #if os(tvOS)
        150
        #else
        88
        #endif
    }

    private var iconFont: Font {
        #if os(tvOS)
        .system(size: 36, weight: .medium)
        #else
        .title2.weight(.medium)
        #endif
    }

    private var titleFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .semibold)
        #else
        .subheadline.weight(.semibold)
        #endif
    }
}

private struct LibraryOrganizeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let libraries: [MediaLibrary]
    @Binding var orderRaw: String
    @Binding var hiddenRaw: String
    @Binding var pageHiddenRaw: String
    @State private var rows: [MediaLibrary] = []
    @State private var draggingID: String?
    @State private var dragTranslation: CGFloat = 0

    private let rowStride: CGFloat = 84

    var body: some View {
        ScrollView(showsIndicators: true) {
            VStack(alignment: .leading, spacing: 28) {
                Text(AppLanguage.string("library.arrange_footer", default: "Hold a room and drag it up or down. The eye hides it from Library."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 10) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, library in
                        roomRow(library, index: index)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text(AppLanguage.string("library.also_on_library", default: "Also on Library"))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(AppLanguage.string("library.also_on_library_footer", default: "These stay under your rooms. Hide any you don’t need."))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 10) {
                        ForEach(LibraryPageBlock.allCases) { block in
                            shortcutRow(block)
                        }
                    }
                    .padding(.top, 4)
                }

                Button(AppLanguage.string("library.reset_arrangement", default: "Reset arrangement")) {
                    orderRaw = ""
                    hiddenRaw = ""
                    pageHiddenRaw = ""
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.white.opacity(0.72))
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .navigationTitle(AppLanguage.string("library.arrange_title", default: "Arrange"))
        .navigationBarTitleDisplayMode(.inline)
        #if !os(tvOS)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(AppLanguage.string("common.done", default: "Done")) { dismiss() }
                    .fontWeight(.semibold)
            }
        }
        .onAppear {
            if rows.isEmpty { rows = libraries }
        }
        .onChange(of: libraries.map(\.id).joined(separator: ",")) { _, _ in
            guard draggingID == nil else { return }
            rows = libraries
        }
        .onChange(of: orderRaw) { _, _ in
            Task { await session.pushDisplayPreferences() }
        }
        .onChange(of: hiddenRaw) { _, _ in
            Task { await session.pushDisplayPreferences() }
        }
        .onChange(of: pageHiddenRaw) { _, _ in
            Task { await session.pushDisplayPreferences() }
        }
        .task {
            await session.pullDisplayPreferences()
        }
    }

    private func roomRow(_ library: MediaLibrary, index: Int) -> some View {
        let shown = isShown(library.id)
        let isDragging = draggingID == library.id
        return HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .gesture(dragGesture(for: library.id))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(library.name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !shown {
                    Text(AppLanguage.string("library.hidden", default: "Hidden"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(dragGesture(for: library.id))

            Button {
                setShown(!shown, id: library.id)
            } label: {
                Image(systemName: shown ? "eye" : "eye.slash")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .zelefinPosterButton()
            .accessibilityHidden(true)
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .frame(minHeight: 74)
        .background(Color.white.opacity(shown ? 0.08 : 0.04))
        .posterCard(cornerRadius: 18)
        .scaleEffect(isDragging ? 1.03 : 1)
        .shadow(color: .black.opacity(isDragging ? 0.45 : 0), radius: 16, y: 8)
        .offset(y: rowOffset(for: library.id, index: index))
        .zIndex(isDragging ? 1 : 0)
        .animation(isDragging ? nil : .smooth(duration: 0.22), value: neighborOffset(for: index))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown ? library.name : "\(library.name), hidden")
        .accessibilityHint(AppLanguage.string("ui.drag_to_change_order", default: "Drag to change order"))
        .accessibilityAction(named: Text(AppLanguage.string("library.move_up", default: "Move up"))) { move(library.id, by: -1) }
        .accessibilityAction(named: Text(AppLanguage.string("library.move_down", default: "Move down"))) { move(library.id, by: 1) }
        .accessibilityAction(named: Text(shown ? AppLanguage.string("ui.hide", default: "Hide") : "Show")) { setShown(!shown, id: library.id) }
    }

    private func shortcutRow(_ block: LibraryPageBlock) -> some View {
        let shown = isBlockShown(block)
        return HStack(spacing: 12) {
            Image(systemName: block.systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 28)
            Text(block.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Button {
                setBlockShown(!shown, block)
            } label: {
                Image(systemName: shown ? "eye" : "eye.slash")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .zelefinPosterButton()
            .accessibilityHidden(true)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(minHeight: 64)
        .background(Color.white.opacity(shown ? 0.08 : 0.04))
        .posterCard(cornerRadius: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown ? block.title : "\(block.title), hidden")
        .accessibilityAction(named: Text(shown ? AppLanguage.string("ui.hide", default: "Hide") : "Show")) { setBlockShown(!shown, block) }
    }

    private func dragGesture(for id: String) -> some Gesture {
        #if os(tvOS)
        TapGesture()
        #else
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if draggingID != id {
                    draggingID = id
                    dragTranslation = 0
                }
                dragTranslation = value.translation.height
            }
            .onEnded { _ in
                guard let from = rows.firstIndex(where: { $0.id == id }) else {
                    draggingID = nil
                    dragTranslation = 0
                    return
                }
                let target = targetIndex(from: from)
                if target != from {
                    rows.move(fromOffsets: IndexSet(integer: from), toOffset: target > from ? target + 1 : target)
                    orderRaw = LibraryLayoutPreferences.orderRaw(from: rows)
                }
                dragTranslation = 0
                draggingID = nil
            }
        #endif
    }

    private func targetIndex(from index: Int) -> Int {
        let shift = Int((dragTranslation / rowStride).rounded())
        return min(max(0, index + shift), max(rows.count - 1, 0))
    }

    private func rowOffset(for id: String, index: Int) -> CGFloat {
        if draggingID == id { return dragTranslation }
        return neighborOffset(for: index)
    }

    private func neighborOffset(for index: Int) -> CGFloat {
        guard let draggingID, let from = rows.firstIndex(where: { $0.id == draggingID }) else { return 0 }
        let target = targetIndex(from: from)
        if from < target, index > from, index <= target { return -rowStride }
        if from > target, index < from, index >= target { return rowStride }
        return 0
    }

    private func move(_ id: String, by delta: Int) {
        guard let from = rows.firstIndex(where: { $0.id == id }) else { return }
        let target = from + delta
        guard rows.indices.contains(target) else { return }
        withAnimation(.smooth(duration: 0.22)) {
            rows.move(fromOffsets: IndexSet(integer: from), toOffset: delta > 0 ? target + 1 : target)
        }
        orderRaw = LibraryLayoutPreferences.orderRaw(from: rows)
    }

    private func isShown(_ id: String) -> Bool {
        !LibraryLayoutPreferences.resolvedHidden(from: hiddenRaw, libraries: rows).contains(id)
    }

    private func setShown(_ shown: Bool, id: String) {
        var hidden = LibraryLayoutPreferences.resolvedHidden(from: hiddenRaw, libraries: rows)
        if shown {
            hidden.remove(id)
        } else {
            hidden.insert(id)
        }
        hiddenRaw = LibraryLayoutPreferences.hiddenRaw(from: hidden)
    }

    private func isBlockShown(_ block: LibraryPageBlock) -> Bool {
        !LibraryLayoutPreferences.hiddenBlocks(from: pageHiddenRaw).contains(block)
    }

    private func setBlockShown(_ shown: Bool, _ block: LibraryPageBlock) {
        var hidden = LibraryLayoutPreferences.hiddenBlocks(from: pageHiddenRaw)
        if shown {
            hidden.remove(block)
        } else {
            hidden.insert(block)
        }
        pageHiddenRaw = LibraryLayoutPreferences.pageHiddenRaw(from: hidden)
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
        .background(Color.zelefinPage.ignoresSafeArea())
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
                                ForEach(shownItems) { item in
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
                    CatalogAlphabetRail(items: shownItems) { id in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                }
            }
        }
        .background(Color.zelefinPage.ignoresSafeArea())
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
            let stored = CatalogQueryStore.load(key: CatalogQueryStore.key(kind: library.libraryKind, libraryID: library.id))
            if query != stored {
                query = stored
            }
            await load()
        }
        .onChange(of: query) { _, next in
            CatalogQueryStore.save(key: CatalogQueryStore.key(kind: library.libraryKind, libraryID: library.id), query: next)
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
