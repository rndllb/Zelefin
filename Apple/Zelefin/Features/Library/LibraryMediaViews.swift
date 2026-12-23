import SwiftUI

struct LibraryItemRoute: View {
    let item: MediaItem

    var body: some View {
        switch item.kind {
        case .playlist:
            PlaylistDetailView(playlist: item)
        case .photo:
            PhotoViewerView(item: item)
        default:
            ItemDetailView(item: item)
        }
    }
}

struct PlaylistDetailView: View {
    let playlist: MediaItem
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @State private var entries: [PlaylistEntry] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView(showsIndicators: true) {
            if isLoading && entries.isEmpty {
                PageLoadingIndicator()
            } else if entries.isEmpty {
                ContentUnavailableView(
                    "Empty Playlist",
                    systemImage: "list.bullet.rectangle",
                    description: Text(errorMessage ?? AppLanguage.string("ui.add_titles_from_a_movie_or_show_page", default: "Add titles from a movie or show page."))
                )
                .padding(.top, 40)
            } else {
                LazyVGrid(columns: PosterGridLayout.columns(for: sidebarLayout), spacing: 20) {
                    ForEach(entries) { entry in
                        NavigationLink {
                            LibraryItemRoute(item: entry.item)
                        } label: {
                            FillingPortraitPoster(
                                item: entry.item,
                                imageURL: session.library?.primaryURL(for: entry.item)
                            )
                        }
                        .zelefinPosterButton()
                    }
                }
                .padding(16)
            }
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        #if !os(tvOS)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
        .task { await load() }
    }

    private func load() async {
        do {
            entries = try await session.library?.playlistEntries(playlistID: playlist.id) ?? []
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct PlaylistPickerSheet: View {
    let item: MediaItem
    var onClose: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var playlists: [MediaItem] = []
    @State private var newName = ""
    @State private var errorMessage: String?

    var body: some View {
        #if os(tvOS)
        TVTitlePage(title: AppLanguage.string("ui.add_to_playlist", default: "Add to Playlist"), item: item, onClose: onClose) {
            if let errorMessage {
                TVPageMessage(text: errorMessage, isError: true)
            }
            TVPageSection(title: AppLanguage.string("ui.new_playlist", default: "New Playlist")) {
                ZelefinSettingsTextField(AppLanguage.string("ui.name", default: "Name"), text: $newName)
                    .padding(.horizontal, 28)
                Button(AppLanguage.string("common.create", default: "Create")) {
                    Task { await create() }
                }
                .buttonStyle(TVPageChipStyle())
                .focusEffectDisabled()
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            TVPageSection(title: AppLanguage.string("ui.playlists", default: "Playlists")) {
                if playlists.isEmpty {
                    TVPageMessage(text: AppLanguage.string("ui.no_playlists_yet", default: "No playlists yet."))
                }
                ForEach(playlists) { playlist in
                    Button {
                        Task { await add(to: playlist) }
                    } label: {
                        TVPageRowLabel(title: playlist.name, symbol: "music.note.list")
                    }
                    .buttonStyle(TVPageRowStyle())
                    .focusEffectDisabled()
                }
            }
        }
        .task { await load() }
        #else
        TitleSheet(title: AppLanguage.string("ui.add_to_playlist", default: "Add to Playlist"), onClose: onClose) {
            List {
                if let errorMessage {
                    Section {
                        SettingsStatusText(text: errorMessage, isError: true)
                    }
                    .zelefinRowBackground()
                }
                Section(AppLanguage.string("ui.new_playlist", default: "New Playlist")) {
                    HStack {
                        TextField(AppLanguage.string("ui.name", default: "Name"), text: $newName)
                            .textFieldStyle(.plain)
                        Button(AppLanguage.string("common.create", default: "Create")) {
                            Task { await create() }
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .zelefinRowBackground()
                Section(AppLanguage.string("ui.playlists", default: "Playlists")) {
                    if playlists.isEmpty {
                        Text(AppLanguage.string("ui.no_playlists_yet", default: "No playlists yet."))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(playlists) { playlist in
                            Button {
                                Task { await add(to: playlist) }
                            } label: {
                                TitleSheetRow(title: playlist.name)
                            }
                            .zelefinPosterButton()
                        }
                    }
                }
                .zelefinRowBackground()
            }
            .task { await load() }
        }
        #endif
    }

    private func load() async {
        playlists = (try? await session.library?.playlists()) ?? []
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let library = session.library else { return }
        do {
            try await library.createPlaylist(name: name, itemIDs: [item.id])
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func add(to playlist: MediaItem) async {
        do {
            try await session.library?.addToPlaylist(playlistID: playlist.id, itemIDs: [item.id])
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct PhotoViewerView: View {
    let item: MediaItem
    @Environment(SessionStore.self) private var session

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PosterImage(
                url: session.library?.primaryURL(for: item, maxHeight: 1600),
                aspectRatio: 1,
                contentMode: .fit,
                fill: .black
            )
            .padding(12)
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        #if !os(tvOS)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
        .background(Color.black.ignoresSafeArea())
    }
}

struct RemoteImagePickerView: View {
    let item: MediaItem
    var onClose: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var kind: RemoteArtworkKind = .poster
    @State private var images: [RemoteImageChoice] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var busyID: String?

    var body: some View {
        #if os(tvOS)
        TVTitlePage(title: AppLanguage.string("ui.edit_images", default: "Edit Images"), item: item, busy: busyID != nil, onClose: onClose) {
            TVPageSection(title: AppLanguage.string("ui.type", default: "Type")) {
                HStack(spacing: 20) {
                    ForEach(RemoteArtworkKind.allCases) { option in
                        Button {
                            kind = option
                        } label: {
                            Label(option.title, systemImage: option.systemImage)
                        }
                        .buttonStyle(TVPageChipStyle(selected: kind == option))
                        .focusEffectDisabled()
                        .disabled(busyID != nil)
                        .accessibilityAddTraits(kind == option ? .isSelected : [])
                    }
                }
            }
            TVPageSection(title: kind.title) {
                if isLoading && images.isEmpty {
                    TVPageMessage(text: "Loading \(kind.title.lowercased())s", loading: true)
                } else if images.isEmpty {
                    TVPageMessage(
                        text: errorMessage ?? "Jellyfin did not return any \(kind.title.lowercased()) options.",
                        isError: errorMessage != nil
                    )
                } else {
                    if let errorMessage {
                        TVPageMessage(text: errorMessage, isError: true)
                    }
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 36, alignment: .top), count: kind == .poster ? 5 : 3),
                        alignment: .leading,
                        spacing: 44
                    ) {
                        ForEach(images) { image in
                            artworkTile(image)
                        }
                    }
                }
            }
        }
        .task(id: kind) { await load() }
        #else
        TitleSheet(title: AppLanguage.string("ui.edit_images", default: "Edit Images"), closeDisabled: busyID != nil, onClose: onClose) {
            List {
                heroSection
                kindSection
                artworkSection
            }
            .task(id: kind) { await load() }
        }
        #endif
    }

    private var heroSection: some View {
        Section {
            VStack(spacing: 14) {
                SettingsHeroGlyph(systemImage: "photo.on.rectangle")
                Text(item.name)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(LoginPalette.primaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsChip(icon: kind.systemImage, leading: kind.title)
            }
            .frame(maxWidth: .infinity)
            .settingsHeroRow()
        }
    }

    private var kindSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                SettingsFieldLabel(title: AppLanguage.string("ui.artwork", default: "Artwork"))
                kindButtons
            }
        } header: {
            Text(AppLanguage.string("ui.type", default: "Type"))
        }
        .zelefinRowBackground()
    }

    @ViewBuilder
    private var artworkSection: some View {
        Section {
            if isLoading && images.isEmpty {
                VStack(spacing: 16) {
                    ConnectBrandMark(size: 72)
                    Text("Loading \(kind.title.lowercased())s")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LoginPalette.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else if images.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SettingsFieldLabel(title: kind.emptyTitle)
                    SettingsStatusText(
                        text: errorMessage ?? "Jellyfin did not return any \(kind.title.lowercased()) options.",
                        isError: errorMessage != nil
                    )
                }
            } else {
                if let errorMessage {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
                FixedColumnGrid(minimum: CGFloat(kind.gridMinimum), spacing: 10) {
                    ForEach(images) { image in
                        artworkTile(image)
                    }
                }
                .listRowInsets(SettingsChrome.cardInsets)
                .listRowBackground(Color.clear)
                #if !os(tvOS)
                .listRowSeparator(.hidden)
                #endif
            }
        } header: {
            Text(kind.title)
        }
    }

    private func artworkTile(_ image: RemoteImageChoice) -> some View {
        Button {
            Task { await choose(image) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                PosterImage(
                    url: image.previewURL,
                    aspectRatio: kind.previewAspectRatio,
                    contentMode: kind == .logo ? .fit : .fill
                )
                .aspectRatio(kind.previewAspectRatio, contentMode: .fit)
                .clipShape(PosterMetrics.thumbShape)
                .overlay {
                    if busyID == image.id {
                        PosterMetrics.thumbShape
                            .fill(Color.black.opacity(0.45))
                        ProgressView()
                            .tint(.white)
                    }
                }
                Text(image.provider)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(LoginPalette.primaryText)
                    .lineLimit(1)
                if let size = image.sizeLabel {
                    Text(size)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(LoginPalette.captionText)
                }
            }
            .padding(10)
            .modifier(LoginCardBackground())
        }
        .zelefinPosterButton()
        .disabled(busyID != nil)
        .accessibilityLabel(image.sizeLabel.map { "\(image.provider), \($0)" } ?? image.provider)
    }

    /// Two columns of intrinsic-height buttons. A `LazyVGrid` in this `List` reports the
    /// proposed row height back as its own, so every type tap adds another empty band.
    private var kindButtons: some View {
        let options = Array(RemoteArtworkKind.allCases)
        let rows = (options.count + 1) / 2
        return VStack(spacing: 8) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 8) {
                    kindButton(options[row * 2])
                    if row * 2 + 1 < options.count {
                        kindButton(options[row * 2 + 1])
                    }
                }
            }
        }
    }

    private func kindButton(_ option: RemoteArtworkKind) -> some View {
        Button {
            kind = option
        } label: {
            HStack(spacing: 8) {
                Image(systemName: option.systemImage)
                    .font(.caption.weight(.bold))
                Text(option.title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundStyle(kind == option ? LoginPalette.actionLabel : LoginPalette.primaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                PosterMetrics.thumbShape
                    .fill(kind == option ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.08)))
            )
        }
        .zelefinPosterButton()
        .disabled(busyID != nil)
        .accessibilityAddTraits(kind == option ? .isSelected : [])
    }

    private func load() async {
        isLoading = true
        busyID = nil
        images = []
        do {
            images = try await session.library?.remoteArtwork(for: item.id, kind: kind) ?? []
            errorMessage = nil
        } catch {
            images = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func choose(_ image: RemoteImageChoice) async {
        busyID = image.id
        defer { busyID = nil }
        do {
            try await session.library?.downloadRemoteArtwork(itemID: item.id, kind: kind, imageURL: image.imageURL)
            let refreshed = try? await session.library?.item(id: item.id)
            session.noteLibraryArtworkChanged(for: item, refreshed: refreshed)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Column grid whose height is the tiles, never the height the parent proposed.
/// `LazyVGrid` inside a `List` echoes that proposal, so the row grows on every update.
private struct FixedColumnGrid: Layout {
    var minimum: CGFloat
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minimum
        let spec = columns(width: width, count: subviews.count)
        var height: CGFloat = 0
        for row in 0..<spec.rows {
            if row > 0 { height += spacing }
            height += rowHeight(row: row, spec: spec, subviews: subviews)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let spec = columns(width: bounds.width, count: subviews.count)
        var y = bounds.minY
        for row in 0..<spec.rows {
            let height = rowHeight(row: row, spec: spec, subviews: subviews)
            var x = bounds.minX
            let start = row * spec.count
            let end = min(start + spec.count, subviews.count)
            for index in start..<end {
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: spec.tileWidth, height: height)
                )
                x += spec.tileWidth + spacing
            }
            y += height + spacing
        }
    }

    private func rowHeight(row: Int, spec: ColumnSpec, subviews: Subviews) -> CGFloat {
        let start = row * spec.count
        let end = min(start + spec.count, subviews.count)
        return (start..<end).reduce(0) { tallest, index in
            max(tallest, subviews[index].sizeThatFits(ProposedViewSize(width: spec.tileWidth, height: nil)).height)
        }
    }

    private func columns(width: CGFloat, count: Int) -> ColumnSpec {
        let available = max(width, minimum)
        let countAcross = max(1, Int((available + spacing) / (minimum + spacing)))
        let tileWidth = (available - spacing * CGFloat(countAcross - 1)) / CGFloat(countAcross)
        let rows = count == 0 ? 0 : Int(ceil(Double(count) / Double(countAcross)))
        return ColumnSpec(count: countAcross, rows: rows, tileWidth: tileWidth)
    }

    private struct ColumnSpec {
        var count: Int
        var rows: Int
        var tileWidth: CGFloat
    }
}
