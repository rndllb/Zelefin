import SwiftUI

/// Signs in to Seerr or Ombi on the Discover page itself, shown there while signed out.
struct RequestSignInCard: View {
    var onSignedIn: () -> Void
    @Environment(SessionStore.self) private var session
    @State private var service = PluginSettings.requestService
    @State private var server = PluginSettings.seerrURLString
    @State private var username = ""
    @State private var password = ""
    @State private var errorMessage: String?
    @State private var isSigningIn = false

    private var canSignIn: Bool {
        !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
    }

    #if os(tvOS)
    private let prominentButton = false
    #else
    private let prominentButton = true
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(AppLanguage.string("search.sign_in_request", default: "Sign In to Seerr or Ombi"))
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 14) {
                Picker(AppLanguage.string("connect.service", default: "Service"), selection: $service) {
                    ForEach(RequestService.selectable) { service in
                        Text(service.name).tag(service)
                    }
                }
                .pickerStyle(.segmented)
                SettingsLabeledField(label: AppLanguage.string("settings.server", default: "Server"), systemImage: "link") {
                    TextField(service == .ombi ? "https://ombi.example.com" : "https://seerr.example.com", text: $server)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                SettingsLabeledField(label: "Username", systemImage: "person.fill") {
                    TextField(AppLanguage.string("connect.username_or_email", default: "Username or email"), text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                SettingsLabeledField(label: AppLanguage.string("connect.password", default: "Password"), systemImage: "lock.fill") {
                    SecureField(AppLanguage.string("connect.password", default: "Password"), text: $password)
                        .textContentType(.password)
                        .onSubmit { if canSignIn { Task { await signIn() } } }
                }
                SettingsPrimaryButton(
                    title: AppLanguage.string("connect.sign_in", default: "Sign In"),
                    isBusy: isSigningIn,
                    enabled: canSignIn,
                    prominent: prominentButton
                ) {
                    Task { await signIn() }
                }
                if let errorMessage {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
            }
            .settingsLoginCard()
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .task {
            if username.isEmpty {
                username = session.session?.userName ?? ""
            }
            // The Zelefin plugin holds the server's Seerr address.
            if server.isEmpty, service == .seerr, let url = await session.companionSeerrURL(), server.isEmpty {
                server = url
            }
        }
    }

    private func signIn() async {
        PluginSettings.seerrURLString = server
        PluginSettings.requestService = service
        guard PluginSettings.seerrURL != nil else {
            errorMessage = "Enter a valid \(service.name) URL."
            return
        }
        isSigningIn = true
        errorMessage = nil
        defer { isSigningIn = false }
        do {
            _ = try await PluginSettings.signIn(
                username: username,
                password: password,
                ownerAccountID: session.session?.accountID
            )
            password = ""
            onSignedIn()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct SeerrDiscoverHomeView: View {
    @Binding var home: SeerrDiscoverHome
    var isLoading: Bool
    var onRequested: (SeerrTitle) -> Void
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @State private var rowWidth: CGFloat = 0

    /// Eight posters across the Mac's visible width, as on Home; nil keeps the phone sizes.
    private var fittedPosterSize: CGSize? {
        DetailRowLayout.cardWidth(fitting: 8, in: rowWidth).map { CGSize(width: $0, height: ($0 * 1.5).rounded()) }
    }

    /// Five wide cards across the Mac's visible width, as on Home.
    private var fittedCardWidth: CGFloat? {
        DetailRowLayout.cardWidth(fitting: 5, in: rowWidth)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if isLoading && home.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }

            titleRow("Recent Requests", titles: home.recentRequests, query: .requests)
            titleRow("Trending", titles: home.trending, query: .trending)
            titleRow("Popular Movies", titles: home.popularMovies, query: .popularMovies)
            genreRow("Movie Genres", genres: home.movieGenres, kind: .movie)
            titleRow("Upcoming Movies", titles: home.upcomingMovies, query: .upcomingMovies)
            companyRow("Studios", companies: home.studios)
            titleRow("Popular TV", titles: home.popularTV, query: .popularTV)
            genreRow("TV Genres", genres: home.tvGenres, kind: .tv)
            titleRow("Upcoming TV", titles: home.upcomingTV, query: .upcomingTV)
            companyRow("Networks", companies: home.networks)
        }
        .padding(.top, 8)
        .padding(.bottom, 32)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
    }

    @ViewBuilder
    private func titleRow(_ title: String, titles: [SeerrTitle], query: SeerrDiscoverQuery) -> some View {
        if !titles.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink {
                    SeerrDiscoverGridView(query: query) { title in
                        onRequested(title)
                    }
                } label: {
                    SectionHeader(title: title)
                }
                .zelefinTextLinkButton()

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: DetailRowLayout.spacing) {
                        ForEach(titles) { item in
                            SeerrRequestPosterButton(title: item, size: fittedPosterSize) { item in
                                onRequested(item)
                            }
                        }
                    }
                    .padding(.horizontal, DetailRowLayout.inset)
                }
            }
        }
    }

    @ViewBuilder
    private func genreRow(_ title: String, genres: [SeerrGenreSliderItem], kind _: SeerrTitle.Kind) -> some View {
        if !genres.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: title, showsChevron: false)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: DetailRowLayout.spacing) {
                        ForEach(GenreOrder.shuffled(genres, name: \.name)) { genre in
                            NavigationLink {
                                SeerrDiscoverGridView(query: genre.discoverQuery) { title in
                                    onRequested(title)
                                }
                            } label: {
                                GenrePosterCard(title: genre.name, width: fittedPosterSize?.width, height: fittedPosterSize?.height)
                            }
                            .zelefinPosterButton()
                            .frame(width: fittedPosterSize?.width ?? PosterMetrics.portraitSize.width * sidebarLayout.scale, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, DetailRowLayout.inset)
                }
            }
        }
    }

    @ViewBuilder
    private func companyRow(_ title: String, companies: [SeerrCompany]) -> some View {
        if !companies.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: title, showsChevron: false)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: DetailRowLayout.spacing) {
                        ForEach(companies) { company in
                            NavigationLink {
                                SeerrDiscoverGridView(query: company.query) { title in
                                    onRequested(title)
                                }
                            } label: {
                                SeerrCompanyCard(company: company, width: fittedCardWidth)
                            }
                            .zelefinPosterButton()
                        }
                    }
                    .padding(.horizontal, DetailRowLayout.inset)
                }
            }
        }
    }
}

struct SeerrDiscoverGridView: View {
    let query: SeerrDiscoverQuery
    var onRequested: (SeerrTitle) -> Void = { _ in }
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout

    @State private var titles: [SeerrTitle] = []
    @State private var page = 1
    @State private var totalPages = 1
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var columns: [GridItem] {
        PosterGridLayout.columns(for: sidebarLayout)
    }

    var body: some View {
        ScrollView(showsIndicators: true) {
            if isLoading && titles.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else if let errorMessage, titles.isEmpty {
                ContentUnavailableView(
                    "Couldn’t Load \(query.title)",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage)
                )
                .padding(.top, 24)
            } else {
                #if os(tvOS)
                // Apple TV has no navigation bar title, so the grid names itself like Home's pushed grids.
                VStack(alignment: .leading, spacing: 24) {
                    Text(query.title)
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, TVHomeLayout.margin)
                    LazyVGrid(columns: columns, spacing: PosterGridLayout.gridRowSpacing) {
                        ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                            gridCell(title, index: index)
                        }
                    }
                    .padding(PosterGridLayout.pushedGridInsets)
                }
                .padding(.top, 24)
                #else
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                        gridCell(title, index: index)
                    }
                }
                .padding(16)
                #endif
            }
        }
        .zelefinPageBackground()
        #if !os(tvOS)
        .navigationTitle(query.title)
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color.zelefinPage, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
        .task { await load(page: 1, replace: true) }
    }

    private func gridCell(_ title: SeerrTitle, index: Int) -> some View {
        SeerrRequestPosterButton(title: title, fillsCell: true) { title in
            markRequested(title)
            onRequested(title)
        }
        .onAppear {
            if index >= titles.count - 4 {
                Task { await loadMore() }
            }
        }
    }

    private func loadMore() async {
        guard !isLoading, page < totalPages else { return }
        await load(page: page + 1, replace: false)
    }

    private func load(page nextPage: Int, replace: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let payload: SeerrDiscoverPage
            guard let client = PluginSettings.seerrClient else {
                errorMessage = "Sign in to \(PluginSettings.requestService.name) in Settings."
                return
            }
            payload = try await client.discover(query, page: nextPage)
            if replace {
                titles = payload.titles
            } else {
                let existing = Set(titles.map(\.id))
                titles.append(contentsOf: payload.titles.filter { !existing.contains($0.id) })
            }
            page = payload.page
            totalPages = max(payload.totalPages, 1)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func markRequested(_ title: SeerrTitle) {
        if let index = titles.firstIndex(where: { $0.id == title.id }) {
            titles[index].availability = .pending
        }
    }
}

/// A Discover poster that opens the library detail when available, otherwise the Seerr/Ombi page.
private struct SeerrRequestPosterButton: View {
    @Environment(SessionStore.self) private var session
    let title: SeerrTitle
    var fillsCell = false
    var size: CGSize? = nil
    var onRequested: (SeerrTitle) -> Void

    private var locked: Bool {
        title.isInJellyfin(catalog: session.tmdbCatalog)
    }

    /// Same gate as Android `libraryItemIfAvailable` / RequestTitleDetailView's "View in Library".
    private var libraryItemID: String? {
        var current = title
        if !current.availability.isOnServer, locked {
            current.availability = .available
        }
        let fullyOnServer = current.availability == .available
            || (current.kind == .movie && current.availability.isOnServer)
        guard fullyOnServer else { return nil }
        return session.tmdbCatalog.itemID(for: current)
    }

    var body: some View {
        Group {
            if let libraryItemID {
                NavigationLink {
                    ItemDetailView(itemID: libraryItemID)
                } label: {
                    poster
                }
            } else {
                NavigationLink {
                    RequestTitleDetailView(title: title, onRequested: onRequested)
                } label: {
                    poster
                }
            }
        }
        .zelefinPosterButton()
    }

    @ViewBuilder
    private var poster: some View {
        if fillsCell {
            FillingPosterCell { size in
                SeerrPoster(title: title, size: size, libraryMarkOnly: locked)
            }
        } else {
            SeerrPoster(title: title, size: size, libraryMarkOnly: locked)
        }
    }
}

struct SeerrPoster: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    let title: SeerrTitle
    var size: CGSize? = nil
    var libraryMarkOnly = false

    private var fittedSize: CGSize {
        size ?? PosterMetrics.portraitSize.scaled(by: sidebarLayout.scale)
    }

    private var isInJellyfin: Bool {
        title.isInJellyfin(catalog: session.tmdbCatalog)
    }

    var body: some View {
        PosterImage(url: title.posterURL)
            .frame(width: fittedSize.width, height: fittedSize.height)
            .overlay(alignment: .topLeading) {
                if !libraryMarkOnly {
                    SeerrKindMark(kind: title.kind)
                        .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if libraryMarkOnly || isInJellyfin {
                    JellyfinLibraryMark()
                        .padding(6)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !libraryMarkOnly, let requester = title.requestedByName {
                    Text(requester)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(LoginPalette.actionLabel)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.tint, in: Capsule(style: .continuous))
                        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                        .frame(maxWidth: max(0, fittedSize.width - 12), alignment: .leading)
                        .padding(6)
                }
            }
            .posterCard()
            .frame(width: fittedSize.width, alignment: .leading)
            .accessibilityLabel(accessibilityName)
    }

    private var accessibilityName: String {
        var parts = [title.name, title.kind.accessibilityName]
        if let requester = title.requestedByName {
            parts.append("requested by \(requester)")
        }
        if isInJellyfin {
            parts.append("on Jellyfin")
        }
        return parts.joined(separator: ", ")
    }
}

struct SeerrKindMark: View {
    let kind: SeerrTitle.Kind

    var body: some View {
        Image(systemName: kind.symbolName)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 24, height: 24)
            .background(Color.white, in: Circle())
            .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
            .accessibilityHidden(true)
    }
}

struct JellyfinLibraryMark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.black, Color.white)
            .font(.system(size: 20, weight: .bold))
            .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
            .accessibilityHidden(true)
    }
}

private struct SeerrCompanyCard: View {
    let company: SeerrCompany
    var width: CGFloat? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @Environment(\.zelefinSurfaces) private var surfaces

    private var size: CGSize {
        let base = CGSize(
            width: PosterMetrics.landscapeSize.width * 0.62,
            height: PosterMetrics.landscapeSize.height * 0.72
        )
        guard let width else { return base.scaled(by: sidebarLayout.scale) }
        return CGSize(width: width, height: (width * base.height / base.width).rounded())
    }

    var body: some View {
        ZStack {
            GenreCardBackdrop(palette: surfaces.genrePalette(for: company.name))
            PosterImage(
                url: company.imageURL,
                aspectRatio: 2.2,
                contentMode: .fit,
                fill: .clear,
                progressTint: Color.white.opacity(0.45)
            )
            .padding(18)
        }
        .frame(width: size.width, height: size.height)
        .posterCard()
        .accessibilityLabel(company.name)
    }
}
