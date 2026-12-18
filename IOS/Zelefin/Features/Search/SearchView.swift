import SwiftUI
import UIKit

struct SearchView: View {
    @State private var term = ""
    @State private var scope: SearchScope
    @FocusState private var searchFieldFocused: Bool
    @State private var searchChromeHeight: CGFloat = 68
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @State private var headerVisible = true
    #if os(tvOS)
    @FocusState private var tvFocus: TVSearchFocus?
    #endif

    private var usesPadTopChrome: Bool {
        UIDevice.current.userInterfaceIdiom.isLargeScreen
    }

    private var isSearchSessionActive: Bool {
        searchFieldFocused
            || !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isSidebarVisible: Bool {
        tabBarPlacement == .sidebar
    }

    private var searchChromeTopInset: CGFloat {
        SearchChromeMetrics.topInset(
            statusBarHeight: ScreenInsets.top,
            usesPadTopChrome: usesPadTopChrome,
            isSidebarVisible: isSidebarVisible
        )
    }

    private var reservedHeaderHeight: CGFloat {
        searchChromeTopInset + searchChromeHeight
    }

    init(scope: SearchScope = .library) {
        _scope = State(initialValue: scope)
    }

    var body: some View {
        #if targetEnvironment(macCatalyst)
        macBody
        #elseif os(tvOS)
        tvBody
        #else
        phoneAndPadBody
        #endif
    }

    #if os(tvOS)
    /// Focus-first living-room search: scope pills, then field, then results — no overlay chrome.
    private var tvBody: some View {
        VStack(alignment: .leading, spacing: 28) {
            // One row: Library / Discover on the left, the search field taking the rest.
            HStack(spacing: 20) {
                TVSearchScopePills(scope: $scope, focus: $tvFocus)
                TVSearchField(
                    term: $term,
                    prompt: scope.searchPrompt,
                    focus: $tvFocus
                )
            }
            .padding(.horizontal, TVHomeLayout.margin)
            .focusSection()

            SearchPage(
                term: $term,
                isSearchPresented: isSearchSessionActive,
                scope: scope,
                reservedHeaderHeight: 0
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focusSection()
        }
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .zelefinPageBackground()
        .onAppear {
            tvFocus = scope == .library ? .scopeLibrary : .scopeDiscover
        }
        .onChange(of: scope) { _, new in
            guard tvFocus == .scopeLibrary || tvFocus == .scopeDiscover else { return }
            tvFocus = new == .library ? .scopeLibrary : .scopeDiscover
        }
        // One focus source: tvFocus owns the field, and the page just mirrors it.
        .onChange(of: tvFocus) { _, new in
            searchFieldFocused = (new == .field)
        }
    }
    #endif

    #if targetEnvironment(macCatalyst)
    /// The TV app's search on the Mac: one centered pill over the results. Library and Discover are
    /// separate sidebar rows there, so there's no switch between them.
    private var macBody: some View {
        ZStack(alignment: .top) {
            SearchPage(
                term: $term,
                isSearchPresented: isSearchSessionActive,
                scope: scope,
                reservedHeaderHeight: MacSearchPill.rowHeight,
                headerVisible: $headerVisible,
                onDismissKeyboard: {
                    guard searchFieldFocused else { return }
                    dismissSearchKeyboard()
                }
            )

            // In the window's top row, level with the close, minimize and zoom buttons.
            MacSearchPill(term: $term, prompt: scope.searchPrompt, focused: $searchFieldFocused)
                .padding(.top, MacSearchPill.topInset)
                .frame(maxWidth: .infinity)
        }
        .zelefinPageBackground()
        .toolbar(.hidden, for: .navigationBar)
        .ignoresSafeArea(edges: .top)
    }
    #endif

    private var phoneAndPadBody: some View {
        ZStack(alignment: .top) {
            SearchPage(
                term: $term,
                isSearchPresented: isSearchSessionActive,
                scope: scope,
                reservedHeaderHeight: reservedHeaderHeight,
                headerVisible: $headerVisible,
                onDismissKeyboard: {
                    guard searchFieldFocused else { return }
                    dismissSearchKeyboard()
                }
            )

            SearchTabChrome(
                term: $term,
                scope: $scope,
                searchFieldFocused: $searchFieldFocused,
                isSearchSessionActive: isSearchSessionActive,
                showsProfile: RootPageChrome.showsTitle && !isSidebarVisible && PageProfileButton.shows(tabBarPlacement: tabBarPlacement),
                headerVisible: headerVisible,
                fieldHeight: $searchChromeHeight,
                onCancel: endSearch
            )
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.top, searchChromeTopInset)

            if !RootPageChrome.showsTitle {
                FloatingPageHeader()
                    .padding(.top, ScreenInsets.top)
                    .transition(.opacity)
            }
        }
        .zelefinPageBackground()
        #if !os(tvOS)
        .toolbar(.hidden, for: .navigationBar)
        .ignoresSafeArea(edges: .top)
        #endif
        .animation(ZelefinMotion.sidebarChrome, value: searchChromeTopInset)
        .animation(ZelefinMotion.sidebarChrome, value: isSidebarVisible)
        .onChange(of: searchFieldFocused) { _, focused in
            if !focused, term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                dismissSearchKeyboard()
            }
        }
    }

    private func endSearch() {
        term = ""
        headerVisible = true
        dismissSearchKeyboard()
    }

    private func dismissSearchKeyboard() {
        searchFieldFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

#if os(tvOS)
/// One height for the scope pills and the search field so the row lines up.
private enum TVSearchMetrics {
    static let rowHeight: CGFloat = 72
}

private enum TVSearchFocus: Hashable {
    case scopeLibrary
    case scopeDiscover
    case field
}

/// Large Library / Discover pills — default landing focus so Discover is one click away.
private struct TVSearchScopePills: View {
    @Binding var scope: SearchScope
    @FocusState.Binding var focus: TVSearchFocus?

    var body: some View {
        HStack(spacing: 20) {
            scopePill(.library, focusTarget: .scopeLibrary)
            scopePill(.discover, focusTarget: .scopeDiscover)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AppLanguage.string("search.source", default: "Search source"))
    }

    private func scopePill(_ option: SearchScope, focusTarget: TVSearchFocus) -> some View {
        let selected = scope == option
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { scope = option }
            focus = focusTarget
        } label: {
            Text(option.title)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(selected ? Color.black : Color.white)
                .padding(.horizontal, 36)
                .frame(height: TVSearchMetrics.rowHeight)
                .background {
                    Capsule(style: .continuous)
                        .fill(selected ? Color.white : Color.white.opacity(0.14))
                }
                .modifier(TVLoginFocus(cornerRadius: 50))
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focus, equals: focusTarget)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(option.title)
    }
}

/// Wide TV search field. Select opens the system keyboard; the capsule is the only focus chrome.
private struct TVSearchField: View {
    @Binding var term: String
    var prompt: String
    @FocusState.Binding var focus: TVSearchFocus?

    private var isFocused: Bool { focus == .field }

    var body: some View {
        // The system draws a light platter inside a focused field and ignores prompt colours, so the
        // look is drawn above it: the field still takes focus and the keyboard, we just cover its paint.
        TextField("", text: $term)
            .textFieldStyle(.plain)
            .focusEffectDisabled()
            .font(.system(size: 28, weight: .semibold))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .field)
            .padding(.horizontal, 28)
            // Same height as the Library / Discover pills. The system field is taller than that,
            // so clip it to the pill and cover its platter.
            .frame(height: TVSearchMetrics.rowHeight)
            .overlay {
                ZStack(alignment: .leading) {
                    // Always on: the two fills together are the unselected Discover pill's colour.
                    Rectangle().fill(Color.zelefinPage)
                    Rectangle().fill(Color.white.opacity(0.14))
                    if true {
                        Text(term.isEmpty ? prompt : term)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(term.isEmpty ? Color.white.opacity(0.55) : .white)
                            .lineLimit(1)
                            .padding(.horizontal, 28)
                    }
                }
                .allowsHitTesting(false)
            }
            .clipShape(Capsule(style: .continuous))
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(Color.white, lineWidth: isFocused ? 3 : 0)
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.16), value: isFocused)
            .accessibilityLabel(AppLanguage.string("search.title", default: "Search"))
    }
}
#endif

#if targetEnvironment(macCatalyst)
struct MacSearchPill: View {
    static var height: CGFloat { ZelefinPillMetrics.height }
    static var topInset: CGFloat { MacChromeMetrics.topInset }
    static var rowHeight: CGFloat { MacChromeMetrics.rowHeight }

    @Binding var term: String
    var prompt: String
    @FocusState.Binding var focused: Bool
    var width: CGFloat = 360

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .allowsHitTesting(false)
            TextField("", text: $term, prompt: Text(prompt).foregroundStyle(.white.opacity(0.45)))
                .font(.system(size: 13))
                // The pill's full height, so a click above or below the text still lands in the field.
                .frame(maxHeight: .infinity)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(.white)
            if !term.isEmpty {
                Button {
                    term = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .zelefinPosterButton()
                .accessibilityLabel(AppLanguage.string("common.clear", default: "Clear"))
            }
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: Self.height)
        // The tap that focuses the field lives on the background only. Over the whole pill it raced
        // the text field for the click, and the field then sometimes never took the keyboard.
        .background {
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.06))
                .contentShape(Capsule(style: .continuous))
                .onTapGesture { focused = true }
        }
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(focused ? 0.45 : 0.28), lineWidth: 1.5)
                .allowsHitTesting(false)
        }
        .macTitlebarControl()
    }
}
#endif

private struct SearchTabChrome: View {
    @Binding var term: String
    @Binding var scope: SearchScope
    @FocusState.Binding var searchFieldFocused: Bool
    var isSearchSessionActive: Bool
    var showsProfile: Bool
    var headerVisible: Bool
    @Binding var fieldHeight: CGFloat
    var onCancel: () -> Void

    private var showsScopeBar: Bool {
        UIDevice.current.userInterfaceIdiom.isLargeScreen || searchFieldFocused
    }

    private var showsTitleRow: Bool {
        RootPageChrome.showsTitle && !isSearchSessionActive
    }

    private var showsFieldProfile: Bool {
        guard showsProfile else { return false }
        if !RootPageChrome.showsTitle { return true }
        return isSearchSessionActive
    }

    private var chromeVisible: Bool {
        headerVisible || isSearchSessionActive
    }

    var body: some View {
        VStack(spacing: 10) {
            if showsTitleRow {
                HStack(spacing: 12) {
                    Text(AppLanguage.string("search.title", default: "Search"))
                        #if os(tvOS)
                        .font(.system(size: 40, weight: .bold))
                        #else
                        .font(.largeTitle.weight(.bold))
                        #endif
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if showsProfile {
                        ProfileMenu(diameter: 45)
                    }
                }
                .opacity(headerVisible ? 1 : 0)
                .offset(y: headerVisible ? 0 : -10)
                .allowsHitTesting(headerVisible)
                .accessibilityHidden(!headerVisible)
            }

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                    TextField(
                        "",
                        text: $term,
                        prompt: Text(scope.searchPrompt).foregroundStyle(.white.opacity(0.45))
                    )
                    .focused($searchFieldFocused)
                    #if os(tvOS)
                    .font(.system(size: 24, weight: .semibold))
                    #endif
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.webSearch)
                    .submitLabel(.search)
                    .background(SearchFieldInputConfigurator())
                    .foregroundStyle(.white)
                    if !term.isEmpty {
                        Button {
                            term = ""
                            // A field that ends editing while it clears writes its old text back.
                            searchFieldFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.45))
                                .contentShape(Rectangle().inset(by: -10))
                        }
                        .zelefinPosterButton()
                        .accessibilityLabel(AppLanguage.string("common.clear", default: "Clear"))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .zelefinLiquidGlassCapsule(interactive: false)

                if isSearchSessionActive {
                    Button {
                        term = ""
                        searchFieldFocused = false
                        onCancel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 46, height: 46)
                            .contentShape(Circle())
                    }
                    .zelefinPosterButton()
                    .zelefinLiquidGlassCircle()
                    .zIndex(1)
                    .accessibilityLabel(AppLanguage.string("search.cancel_search", default: "Cancel search"))
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }

                if showsFieldProfile {
                    ProfileMenu(diameter: 45)
                        .transition(.opacity.combined(with: .scale(scale: 0.86)))
                }
            }
            .opacity(chromeVisible ? 1 : 0)
            .offset(y: chromeVisible ? 0 : -10)
            .allowsHitTesting(chromeVisible)
            .accessibilityHidden(!chromeVisible)

            if showsScopeBar {
                SearchScopeBar(scope: $scope)
                    .opacity(chromeVisible ? 1 : 0)
                    .offset(y: chromeVisible ? 0 : -10)
                    .allowsHitTesting(chromeVisible)
                    .accessibilityHidden(!chromeVisible)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, isSearchSessionActive ? 8 : 0)
        .padding(.bottom, showsScopeBar ? 4 : 12)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            guard abs(fieldHeight - height) > 0.5 else { return }
            fieldHeight = height
        }
        .animation(.smooth(duration: 0.25), value: isSearchSessionActive)
        .animation(.smooth(duration: 0.22), value: headerVisible)
        .animation(.smooth(duration: 0.22), value: chromeVisible)
        .animation(.easeInOut(duration: 0.22), value: searchFieldFocused)
        .animation(ZelefinMotion.sidebarChrome, value: showsProfile)
    }
}

private struct SearchScopeBar: View {
    @Binding var scope: SearchScope
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SearchScope.allCases) { option in
                Button {
                    withAnimation(.smooth(duration: 0.22)) { scope = option }
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(scope == option ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.55)))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if scope == option {
                                Capsule(style: .continuous)
                                    .fill(Color.black.opacity(0.32))
                                    .matchedGeometryEffect(id: "scope", in: selection)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .zelefinPosterButton()
                .accessibilityAddTraits(scope == option ? .isSelected : [])
            }
        }
        .padding(3)
        .zelefinLiquidGlassCapsule(interactive: false)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AppLanguage.string("search.source", default: "Search source"))
    }
}

/// Keeps the keyboard candidate bar from laying out at zero width the first time Search appears.
private struct SearchFieldInputConfigurator: UIViewRepresentable {
    func makeUIView(context: Context) -> ConfigView { ConfigView() }
    func updateUIView(_ uiView: ConfigView, context: Context) { uiView.configure() }

    final class ConfigView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            backgroundColor = .clear
            configure()
        }

        func configure() {
            DispatchQueue.main.async { [weak self] in
                guard let field = self?.nearestTextField() else { return }
                field.autocorrectionType = .no
                field.spellCheckingType = .no
                field.smartQuotesType = .no
                field.smartDashesType = .no
                field.smartInsertDeleteType = .no
                if #available(iOS 17.0, *) {
                    field.inlinePredictionType = .no
                }
            }
        }

        private func nearestTextField() -> UITextField? {
            var view: UIView? = superview
            while let current = view {
                if let field = current.firstDescendantTextField() { return field }
                view = current.superview
            }
            return nil
        }
    }
}

private extension UIView {
    func firstDescendantTextField() -> UITextField? {
        if let field = self as? UITextField { return field }
        for child in subviews {
            if let field = child.firstDescendantTextField() { return field }
        }
        return nil
    }
}

@MainActor
enum SearchFieldWarmup {
    private static var didWarm = false

    static func perform() {
        guard !didWarm else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first else { return }
        didWarm = true
        let field = UITextField(frame: .zero)
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        if #available(iOS 17.0, *) {
            field.inlinePredictionType = .no
        }
        field.inputView = UIView(frame: .zero)
        field.isHidden = true
        window.addSubview(field)
        field.becomeFirstResponder()
        field.resignFirstResponder()
        field.removeFromSuperview()
    }
}

enum SearchChromeMetrics {
    /// Space the iPad floating top tab bar occupies below the status bar.
    static var topTabBarClearance: CGFloat { RootPageChrome.padTopTabBarClearance }

    static func topInset(
        statusBarHeight: CGFloat,
        usesPadTopChrome: Bool,
        isSidebarVisible: Bool
    ) -> CGFloat {
        guard usesPadTopChrome, !isSidebarVisible else {
            return statusBarHeight
        }
        return statusBarHeight + topTabBarClearance
    }
}

enum SearchScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case library
    case discover

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: AppLanguage.string("library.title", default: "Library")
        case .discover: "Discover"
        }
    }

    var searchPrompt: String {
        switch self {
        case .library: "Shows, Movies, and More"
        case .discover: "Request movies and shows"
        }
    }
}

enum SearchGenreGrid {
    static let spacing: CGFloat = 12
    static var horizontalInset: CGFloat {
        #if os(tvOS)
        48
        #else
        36
        #endif
    }

    static func columnCount(gridWidth _: CGFloat, isRegularWidth: Bool, isPortrait: Bool) -> Int {
        if !isRegularWidth { return 3 }
        if isPortrait { return 5 }
        return 7
    }

    /// Window orientation, not content width — opening the sidebar must not flip 7 columns to 5.
    @MainActor
    static func isWindowPortrait() -> Bool? {
        #if os(tvOS)
        return false
        #else
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        switch scene?.interfaceOrientation {
        case .portrait, .portraitUpsideDown:
            return true
        case .landscapeLeft, .landscapeRight:
            return false
        default:
            return nil
        }
        #endif
    }
}

private struct SearchGenreTile: View {
    let genre: MediaItem
    var compact = false

    var body: some View {
        Color.clear
            .aspectRatio(1 / 1.52, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    GenrePosterCard(
                        title: genre.name,
                        width: geo.size.width,
                        height: geo.size.height
                    )
                }
            }
    }
}

/// Result-row sizes: phone-sized rows are unreadable from the couch, so Apple TV gets larger art and margins.
enum SearchRowMetrics {
    static var inset: CGFloat {
        #if os(tvOS)
        TVHomeLayout.margin
        #else
        16
        #endif
    }

    static var poster: CGSize {
        #if os(tvOS)
        CGSize(width: 100, height: 150)
        #else
        CGSize(width: 52, height: 78)
        #endif
    }

    static var dividerLeading: CGFloat { inset + poster.width + 14 }

    static var menuWidth: CGFloat {
        #if os(tvOS)
        72
        #else
        32
        #endif
    }

    static var menuHeight: CGFloat {
        #if os(tvOS)
        72
        #else
        44
        #endif
    }

    static var pillHeight: CGFloat {
        #if os(tvOS)
        48
        #else
        28
        #endif
    }

    static var rowPadding: CGFloat {
        #if os(tvOS)
        14
        #else
        10
        #endif
    }
}

/// The headings library search results are grouped under, in display order.
enum SearchHitSection: CaseIterable {
    case movies, series, episodes, collections, liveTV, directors, actors, genres, studios

    init(hit: LibrarySearchHit) {
        switch hit.kind {
        case let .title(kind):
            switch kind {
            case .movie: self = .movies
            case .series: self = .series
            case .episode: self = .episodes
            case .liveTV: self = .liveTV
            default: self = .collections
            }
        case .person: self = hit.personRole == .director ? .directors : .actors
        case .genre: self = .genres
        case .studio: self = .studios
        }
    }

    var title: String {
        switch self {
        case .movies: AppLanguage.string("search.section.movies", default: "Movies")
        case .series: AppLanguage.string("search.section.series", default: "Series")
        case .episodes: AppLanguage.string("search.section.episodes", default: "Episodes")
        case .collections: AppLanguage.string("search.section.collections", default: "Collections")
        case .liveTV: AppLanguage.string("search.section.live_tv", default: "Live TV")
        case .directors: AppLanguage.string("search.section.directors", default: "Directors")
        case .actors: AppLanguage.string("search.section.actors", default: "Actors")
        case .genres: AppLanguage.string("search.section.genres", default: "Genres")
        case .studios: AppLanguage.string("search.section.studios", default: "Studios")
        }
    }
}

private struct SearchPage: View {
    @Environment(SessionStore.self) private var session
    @Binding var term: String
    var isSearchPresented: Bool
    var scope: SearchScope
    var reservedHeaderHeight: CGFloat
    var headerVisible: Binding<Bool>? = nil
    var onDismissKeyboard: (() -> Void)? = nil

    @State private var hits: [LibrarySearchHit] = []
    @State private var seerrResults: [SeerrTitle] = []
    @State private var recents: [MediaItem] = SearchHistoryStore.load()
    @State private var genres: [MediaItem] = []
    @State private var isLoadingResults = false
    @State private var requestTitle: SeerrTitle?
    @State private var discoverHome = SeerrDiscoverHome()
    @State private var isLoadingDiscover = false
    @State private var discoverError: String?
    /// Counts sign-ins made on this page. The saved sign-in isn't observable, so this redraws it.
    @State private var requestSignIns = 0
    @State private var playingItem: MediaItem?
    @State private var playbackError: String?
    @State private var subtitleSearchItem: MediaItem?
    @State private var scrollDistance: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var trimmedTerm: String {
        term.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearchActive: Bool {
        isSearchPresented || !trimmedTerm.isEmpty
    }

    private var genreColumnCount: Int {
        SearchGenreGrid.columnCount(
            gridWidth: 0,
            isRegularWidth: sizeClass == .regular,
            isPortrait: SearchGenreGrid.isWindowPortrait() ?? (sizeClass != .regular)
        )
    }

    private var genreColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: SearchGenreGrid.spacing), count: genreColumnCount)
    }

    var body: some View {
        ScrollView(showsIndicators: true) {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: reservedHeaderHeight)
                    .accessibilityHidden(true)
                    .animation(ZelefinMotion.sidebarChrome, value: reservedHeaderHeight)
                Group {
                    if scope == .discover {
                        if session.isDiscoverAvailable, requestSignIns >= 0 {
                            discoverContent
                        } else {
                            RequestSignInCard {
                                requestSignIns += 1
                                Task {
                                    await loadDiscover()
                                    await search(term)
                                }
                            }
                        }
                    } else if isSearchActive {
                        libraryContent
                    } else {
                        genreGrid
                    }
                }
                .padding(.bottom, 32)
            }
        }
        #if !os(tvOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        // Apple TV has no hide-on-scroll header, and tracking scroll there fed back into layout and trapped
        // ("OnScrollGeometryChange tried to update multiple times per frame").
        #if !os(tvOS)
        .onScrollGeometryChange(for: ScrollSample.self, of: { geometry in
            ScrollSample(
                offset: geometry.contentOffset.y,
                distanceFromBottom: RootPageChrome.distanceFromBottom(geometry)
            )
        }) { oldSample, sample in
            let next = max(0, sample.offset)
            if abs(next - scrollDistance) > 0.5 {
                scrollDistance = next
            }
            if let headerVisible {
                let visible = RootPageChrome.headerVisible(
                    offset: next,
                    previousOffset: max(0, oldSample.offset),
                    wasVisible: headerVisible.wrappedValue,
                    distanceFromBottom: sample.distanceFromBottom
                )
                if visible != headerVisible.wrappedValue, sample.distanceFromBottom > 80 {
                    withAnimation(.smooth(duration: 0.22)) {
                        headerVisible.wrappedValue = visible
                    }
                }
            }
            #if !os(tvOS)
            if sample.offset - oldSample.offset > 24 {
                onDismissKeyboard?()
            }
            #endif
        }
        #endif
        #if !os(tvOS)
        .simultaneousGesture(
            TapGesture().onEnded { onDismissKeyboard?() }
        )
        #endif
        .task {
            await loadGenres()
        }
        .task(id: session.homeLayout.sections.first(where: { $0.id == "genres" })?.items.map(\.id)) {
            await loadGenres()
        }
        .task(id: "\(scope.rawValue)|\(term)") {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            await search(term)
        }
        .task(id: scope) {
            if scope == .discover {
                await loadDiscover()
            }
        }
        .sheet(item: $requestTitle) { title in
            NavigationStack {
                SeerrRequestView(title: title) {
                    markRequested(title)
                }
            }
        }
        .presentsPlayerFromRoot($playingItem)
        .openSubtitlesSearch(item: $subtitleSearchItem)
        .alert(AppLanguage.string("settings.playback", default: "Playback"), isPresented: Binding(
            get: { playbackError != nil },
            set: { if !$0 { playbackError = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
    }

    @ViewBuilder
    private var libraryContent: some View {
        if trimmedTerm.isEmpty {
            recentsSection
        } else if isLoadingResults && hits.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else if hits.isEmpty {
            ContentUnavailableView.search(text: trimmedTerm)
                .padding(.top, 24)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(hitSections, id: \.section) { group in
                    Text(group.section.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, SearchRowMetrics.inset)
                        .padding(.top, 20)
                        .padding(.bottom, 6)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.hits) { hit in
                        searchHitRow(hit)
                    }
                }
            }
        }
    }

    /// The results for this search, split into Movies, Series, Episodes, Directors, Actors and the rest.
    private var hitSections: [(section: SearchHitSection, hits: [LibrarySearchHit])] {
        SearchHitSection.allCases.compactMap { section in
            let matching = hits.filter { SearchHitSection(hit: $0) == section }
            return matching.isEmpty ? nil : (section, matching)
        }
    }

    @ViewBuilder
    private var discoverContent: some View {
        if trimmedTerm.isEmpty, PluginSettings.requestService == .evey, discoverHome.isEmpty, !isLoadingDiscover {
            ContentUnavailableView(
                "Request from Evey",
                systemImage: "plus.rectangle.on.rectangle",
                description: Text("Search for a movie or show to request it. Your requests appear here.")
            )
            .padding(.top, 24)
        } else if trimmedTerm.isEmpty {
            SeerrDiscoverHomeView(home: $discoverHome, isLoading: isLoadingDiscover) { title in
                markRequested(title)
            }
        } else if isLoadingResults && seerrResults.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else if let discoverError {
            ContentUnavailableView(
                AppLanguage.string("search.couldnt_search", default: "Couldn’t Search"),
                systemImage: "exclamationmark.triangle",
                description: Text(discoverError)
            )
            .padding(.top, 24)
        } else if seerrResults.isEmpty {
            ContentUnavailableView.search(text: trimmedTerm)
                .padding(.top, 24)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(seerrResults) { title in
                    SeerrRequestRow(title: title, onRequested: markRequested) {
                        handleRequest(title)
                    }
                }
            }
        }
    }

    private var recentsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(AppLanguage.string("search.recently_searched", default: "Recently Searched"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                if !recents.isEmpty {
                    Button(AppLanguage.string("common.clear", default: "Clear")) {
                        SearchHistoryStore.clear()
                        recents = []
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.tint)
                    .zelefinTextLinkButton()
                }
            }
            .padding(.horizontal, SearchRowMetrics.inset)
            .padding(.bottom, 8)

            if recents.isEmpty {
                Text(AppLanguage.string("search.recent_empty", default: "Titles you open from Search show up here."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.horizontal, SearchRowMetrics.inset)
                    .padding(.top, 8)
            } else {
                ForEach(recents) { item in
                    searchRow(item, isRecent: true)
                }
            }
        }
    }

    private var genreGrid: some View {
        LazyVGrid(columns: genreColumns, spacing: SearchGenreGrid.spacing) {
            ForEach(GenreOrder.shuffled(genres, name: \.name)) { genre in
                NavigationLink {
                    CatalogGridView(title: genre.name, query: .genre(genre.id))
                } label: {
                    SearchGenreTile(genre: genre, compact: genreColumnCount >= 5)
                }
                .zelefinPosterButton()
            }
        }
        #if os(tvOS)
        .padding(.horizontal, TVHomeLayout.margin)
        #else
        .padding(.horizontal, SearchGenreGrid.horizontalInset / 2)
        #endif
        .padding(.top, 8)
        .geometryGroup()
    }

    private func searchRow(_ item: MediaItem, isRecent: Bool) -> some View {
        HStack(spacing: 14) {
            NavigationLink {
                ItemDetailView(item: item)
                    .onAppear { recordRecent(item) }
            } label: {
                HStack(spacing: 14) {
                    PosterImage(url: session.library?.primaryURL(for: item))
                        .frame(width: SearchRowMetrics.poster.width, height: SearchRowMetrics.poster.height)
                        .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(item.searchListSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .zelefinPosterButton()

            Menu {
                Button(AppLanguage.string("common.play", default: "Play"), systemImage: "play.fill") {
                    play(item)
                }
                NavigationLink("View Details") {
                    ItemDetailView(item: item)
                }
                if item.kind == .movie || item.kind == .episode {
                    TitlePlaybackMenus(
                        item: item,
                        onAddSubtitles: { subtitleSearchItem = item }
                    )
                } else if session.shouldShowAddSubtitles(for: item) {
                    Button(AppLanguage.string("search.add_subtitles", default: "Add Subtitles"), systemImage: "captions.bubble") {
                        subtitleSearchItem = item
                    }
                }
                if isRecent {
                    Button(AppLanguage.string("common.remove", default: "Remove"), systemImage: "trash", role: .destructive) {
                        SearchHistoryStore.remove(id: item.id)
                        recents = SearchHistoryStore.load()
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(width: SearchRowMetrics.menuWidth, height: SearchRowMetrics.menuHeight)
                    .contentShape(Rectangle())
            }
            .zelefinPosterButton()
        }
        .padding(.horizontal, SearchRowMetrics.inset)
        .padding(.vertical, SearchRowMetrics.rowPadding)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
                .padding(.leading, SearchRowMetrics.dividerLeading)
        }
    }

    @ViewBuilder
    private func searchHitRow(_ hit: LibrarySearchHit) -> some View {
        HStack(spacing: 14) {
            NavigationLink {
                searchDestination(hit)
            } label: {
                HStack(spacing: 14) {
                    PosterImage(url: searchImageURL(hit))
                        .frame(width: SearchRowMetrics.poster.width, height: SearchRowMetrics.poster.height)
                        .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(hit.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if let subtitle = hit.subtitle {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.45))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .zelefinPosterButton()
        }
        .padding(.horizontal, SearchRowMetrics.inset)
        .padding(.vertical, SearchRowMetrics.rowPadding)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
                .padding(.leading, SearchRowMetrics.dividerLeading)
        }
    }

    @ViewBuilder
    private func searchDestination(_ hit: LibrarySearchHit) -> some View {
        switch hit.kind {
        case let .title(kind):
            switch kind {
            case .playlist:
                PlaylistDetailView(playlist: hit.recentItem(kind: kind))
            case .photo:
                PhotoViewerView(item: hit.recentItem(kind: kind))
            default:
                ItemDetailView(itemID: hit.id)
                    .onAppear {
                        recordRecent(hit.recentItem(kind: kind))
                    }
            }
        case .person:
            PersonDetailView(personID: hit.id, name: hit.name, imageTag: hit.imageTag)
        case .genre:
            CatalogGridView(title: hit.name, query: .genre(hit.id))
        case .studio:
            CatalogGridView(title: hit.name, query: .studio(hit.id))
        }
    }

    private func searchImageURL(_ hit: LibrarySearchHit) -> URL? {
        session.library?.searchHitImageURL(hit)
    }

    private func loadGenres() async {
        if let cached = session.homeLayout.sections.first(where: { $0.id == "genres" })?.items, !cached.isEmpty {
            genres = cached
            return
        }
        genres = await session.library?.genresSectionIgnoringErrors()?.items ?? []
    }

    private func loadDiscover() async {
        guard let client = PluginSettings.seerrClient else { return }
        if !discoverHome.isEmpty { return }
        isLoadingDiscover = true
        defer { isLoadingDiscover = false }
        discoverHome = await client.discoverHome()
    }

    private func search(_ newValue: String) async {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            hits = []
            seerrResults = []
            discoverError = nil
            isLoadingResults = false
            return
        }
        isLoadingResults = true
        if scope == .discover {
            hits = []
            do {
                if let client = PluginSettings.seerrClient {
                    seerrResults = try await client.search(term: trimmed)
                } else {
                    seerrResults = []
                }
                discoverError = nil
            } catch {
                seerrResults = []
                discoverError = error.localizedDescription
            }
        } else {
            seerrResults = []
            discoverError = nil
            hits = (try? await session.library?.searchLibrary(trimmed)) ?? []
        }
        isLoadingResults = false
    }

    private func handleRequest(_ title: SeerrTitle) {
        guard !title.isInJellyfin(catalog: session.tmdbCatalog) else { return }
        requestTitle = title
    }

    private func markRequested(_ title: SeerrTitle) {
        var pending = title
        pending.availability = .pending
        if let index = seerrResults.firstIndex(where: { $0.id == title.id }) {
            seerrResults[index].availability = .pending
        }
        discoverHome.markRequested(title)
        RequestLiveActivityBridge.noteSubmitted(pending)
    }

    private func recordRecent(_ item: MediaItem) {
        SearchHistoryStore.record(item)
        recents = SearchHistoryStore.load()
    }

    private func play(_ item: MediaItem) {
        recordRecent(item)
        if session.playIfSyncPlay(item) { return }
        playingItem = item
    }
}

/// A Discover search result. The row opens the title's page; the pill requests it straight away.
struct SeerrRequestRow: View {
    @Environment(SessionStore.self) private var session
    let title: SeerrTitle
    var onRequested: (SeerrTitle) -> Void = { _ in }
    var onRequest: () -> Void

    private var isInJellyfin: Bool {
        title.isInJellyfin(catalog: session.tmdbCatalog)
    }

    private var isFullyOnServer: Bool {
        title.availability == .available || (title.kind == .movie && isInJellyfin)
    }

    private var canRequestNow: Bool {
        title.canRequest && !isFullyOnServer
    }

    /// Available titles open the library detail page instead of the Seerr/Ombi request page.
    private var libraryItemID: String? {
        var current = title
        if !current.availability.isOnServer, isInJellyfin {
            current.availability = .available
        }
        let fullyOnServer = current.availability == .available
            || (current.kind == .movie && current.availability.isOnServer)
        guard fullyOnServer else { return nil }
        return session.tmdbCatalog.itemID(for: current)
    }

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let libraryItemID {
                    NavigationLink {
                        ItemDetailView(itemID: libraryItemID)
                    } label: {
                        details
                    }
                } else {
                    NavigationLink {
                        RequestTitleDetailView(title: title, onRequested: onRequested)
                    } label: {
                        details
                    }
                }
            }
            .zelefinPosterButton()

            Button(action: onRequest) { pill }
                .zelefinPosterButton()
                .disabled(!canRequestNow)
        }
        .padding(.horizontal, SearchRowMetrics.inset)
        .padding(.vertical, SearchRowMetrics.rowPadding)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
                .padding(.leading, SearchRowMetrics.dividerLeading)
        }
    }

    private var details: some View {
        HStack(spacing: 14) {
            PosterImage(url: title.posterURL)
                .frame(width: SearchRowMetrics.poster.width, height: SearchRowMetrics.poster.height)
                .overlay(alignment: .topTrailing) {
                    if isInJellyfin {
                        JellyfinLibraryMark()
                            .font(.system(size: 16, weight: .bold))
                            .padding(3)
                    }
                }
                .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)

            VStack(alignment: .leading, spacing: 4) {
                Text(title.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private var pill: some View {
        Text(isFullyOnServer ? AppLanguage.string("ui.in_library", default: "In Library") : (title.review == .pendingApproval ? AppLanguage.string("ui.pending", default: "Pending") : title.availability.buttonTitle))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(canRequestNow ? LoginPalette.actionLabel : .white.opacity(0.7))
            .padding(.horizontal, 12)
            .frame(height: SearchRowMetrics.pillHeight)
            .background(
                canRequestNow ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.18)),
                in: Capsule()
            )
    }

    private var subtitle: String {
        var parts = [title.kind == .movie ? "Movie" : "Show"]
        if let year = title.year {
            parts.append("\(year)")
        }
        return parts.joined(separator: " · ")
    }
}
