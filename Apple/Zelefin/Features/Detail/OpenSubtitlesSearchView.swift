import SwiftUI

struct OpenSubtitlesSearchView: View {
    let item: MediaItem
    var mediaSourceID: String? = nil
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var language = SubtitleSearchLanguage.preferred
    @State private var perfectMatch = false
    @State private var matches: [RemoteSubtitleMatch] = []
    @State private var isSearching = false
    @State private var downloadingID: String?
    @State private var errorMessage: String?
    @State private var didSave = false

    var body: some View {
        page
        .task(id: searchKey) { await search() }
        .alert(AppLanguage.string("player.subtitles", default: "Subtitles"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(AppLanguage.string("ui.subtitles_saved", default: "Subtitles saved"), isPresented: $didSave) {
            Button(AppLanguage.string("common.ok", default: "OK")) { dismiss() }
        } message: {
            Text("\(session.isEmbyServer ? "Emby" : "Jellyfin") stored the file on the server. The subtitle list on this title is updated.")
        }
    }

    #if os(tvOS)
    private var pageTitle: String {
        session.isEmbyServer ? AppLanguage.string("ui.find_subtitles", default: "Find Subtitles") : AppLanguage.string("search.add_subtitles", default: "Add Subtitles")
    }

    private var page: some View {
        TVTitlePage(title: pageTitle, item: item, busy: downloadingID != nil, onClose: { dismiss() }) {
            TVPageSection(title: AppLanguage.string("settings.language.header", default: "Language")) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 20) {
                        ForEach(SubtitleSearchLanguage.choices) { choice in
                            Button(choice.name) { language = choice }
                                .buttonStyle(TVPageChipStyle(selected: language == choice))
                                .focusEffectDisabled()
                        }
                    }
                    .padding(12)
                }
                .scrollClipDisabled()
                Button {
                    perfectMatch.toggle()
                } label: {
                    TVPageRowLabel(
                        title: AppLanguage.string("ui.perfect_match_only", default: "Perfect match only"),
                        symbol: "number",
                        checked: perfectMatch
                    )
                }
                .buttonStyle(TVPageRowStyle())
                .focusEffectDisabled()
            }
            TVPageSection(title: AppLanguage.string("ui.results", default: "Results")) {
                if matches.isEmpty {
                    TVPageMessage(text: emptyCopy, loading: isSearching)
                }
                ForEach(matches) { match in
                    Button {
                        Task { await download(match) }
                    } label: {
                        TVPageRowLabel(
                            title: match.title,
                            detail: match.detail,
                            symbol: "captions.bubble",
                            busy: downloadingID == match.id
                        )
                    }
                    .buttonStyle(TVPageRowStyle())
                    .focusEffectDisabled()
                    .disabled(downloadingID != nil)
                }
            }
        }
    }
    #else
    private var page: some View {
        List {
            Section {
                Picker(AppLanguage.string("settings.language.header", default: "Language"), selection: $language) {
                    ForEach(SubtitleSearchLanguage.choices) { choice in
                        Text(choice.name).tag(choice)
                    }
                }
                Toggle(AppLanguage.string("ui.perfect_match_only", default: "Perfect match only"), isOn: $perfectMatch)
                    .tint(AccentPreferences.current)
            } footer: {
                Text(AppLanguage.string("Downloads from Open Subtitles onto this Jellyfin server. Perfect match uses the file hash.", default: "Downloads from Open Subtitles onto this Jellyfin server. Perfect match uses the file hash."))
            }
            .zelefinRowBackground()

            Section {
                if isSearching && matches.isEmpty {
                    HStack {
                        Spacer(minLength: 0)
                        ProgressView()
                        Spacer(minLength: 0)
                    }
                } else if matches.isEmpty {
                    Text(emptyCopy)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(matches) { match in
                        Button {
                            Task { await download(match) }
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(match.title)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    if !match.detail.isEmpty {
                                        Text(match.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                Spacer(minLength: 8)
                                if downloadingID == match.id {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(downloadingID != nil)
                    }
                }
            } header: {
                Text(AppLanguage.string("ui.results", default: "Results"))
            }
            .zelefinRowBackground()
        }
        .zelefinSettingsChrome(title: session.isEmbyServer ? AppLanguage.string("ui.find_subtitles", default: "Find Subtitles") : AppLanguage.string("search.add_subtitles", default: "Add Subtitles"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                CloseButton { dismiss() }
            }
        }
    }
    #endif

    private var searchKey: String {
        "\(item.id)|\(mediaSourceID ?? "")|\(language.code)|\(perfectMatch)"
    }

    private var emptyCopy: String {
        if isSearching {
            session.isEmbyServer ? "Searching subtitles…" : "Searching Open Subtitles…"
        } else if perfectMatch {
            "No hash match for this file in \(language.name)."
        } else {
            "No \(language.name) subtitles for this title."
        }
    }

    private func search() async {
        isSearching = true
        matches = []
        defer { isSearching = false }
        do {
            guard let searcher = session.remoteSubtitleSearcher() else {
                errorMessage = ZelefinError.missingUser.localizedDescription
                return
            }
            matches = try await searcher.search(
                itemID: item.id,
                language: language.code,
                perfectMatch: perfectMatch
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func download(_ match: RemoteSubtitleMatch) async {
        downloadingID = match.id
        defer { downloadingID = nil }
        do {
            guard let searcher = session.remoteSubtitleSearcher() else {
                errorMessage = ZelefinError.missingUser.localizedDescription
                return
            }
            try await searcher.download(
                itemID: item.id,
                subtitleID: match.id,
                userID: session.session?.userID ?? ""
            )
            SubtitleCatalogRefresh.postSaved(itemID: item.id)
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    func openSubtitlesSearch(item: Binding<MediaItem?>, mediaSourceID: String? = nil) -> some View {
        modifier(OpenSubtitlesSheet(item: item, mediaSourceID: mediaSourceID))
    }
}

private struct OpenSubtitlesSheet: ViewModifier {
    @Binding var item: MediaItem?
    var mediaSourceID: String?
    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads

    func body(content: Content) -> some View {
        content.zelefinTitlePage(item: $item) { title in
            NavigationStack {
                OpenSubtitlesSearchView(item: title, mediaSourceID: mediaSourceID)
                    .font(TitleSheetFont.row)
            }
            .zelefinTitleSheetSize()
            .zelefinSheetStores(session, downloads)
        }
    }
}
