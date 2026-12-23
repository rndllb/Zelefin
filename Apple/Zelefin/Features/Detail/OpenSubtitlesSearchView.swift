import SwiftUI
import UniformTypeIdentifiers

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
    @State private var shortWarning: String?
    @State private var onDevice = true
    @State private var saved: [DeviceSubtitleStore.Entry] = []
    @State private var importsFile = false

    private var account: OpenSubtitlesAPI { OpenSubtitlesAPI() }
    private var serverAllowed: Bool { session.canSaveSubtitlesToServer(for: item) }
    private var serverName: String { session.isEmbyServer ? "Emby" : "Jellyfin" }
    private var accountTitle: String {
        account.isSignedIn ? "OpenSubtitles: \(account.userName ?? "signed in")" : "Sign In to OpenSubtitles"
    }

    var body: some View {
        page
        .task(id: searchKey) { await search() }
        .onAppear { saved = DeviceSubtitleStore.entries(for: item) }
        #if !os(tvOS)
        .fileImporter(
            isPresented: $importsFile,
            allowedContentTypes: DeviceSubtitleStore.formats.compactMap { UTType(filenameExtension: $0) }
        ) { result in
            importFile(result)
        }
        #endif
        .alert(AppLanguage.string("player.subtitles", default: "Subtitles"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(shortWarning == nil ? AppLanguage.string("ui.subtitles_saved", default: "Subtitles saved") : "These subtitles may not match", isPresented: $didSave) {
            Button(AppLanguage.string("common.ok", default: "OK")) { dismiss() }
        } message: {
            Text(onDevice
                ? shortWarning ?? "Saved on this device only. Zelefin uses it whenever you play this title here."
                : "\(serverName) stored the file on the server. The subtitle list on this title is updated.")
        }
    }

    #if os(tvOS)
    private var pageTitle: String {
        session.isEmbyServer ? AppLanguage.string("ui.find_subtitles", default: "Find Subtitles") : AppLanguage.string("search.add_subtitles", default: "Add Subtitles")
    }

    private var page: some View {
        TVTitlePage(title: pageTitle, item: item, busy: downloadingID != nil, onClose: { dismiss() }) {
            TVPageSection(title: "Save To") {
                if serverAllowed {
                    HStack(spacing: 20) {
                        Button("This Apple TV") { onDevice = true }
                            .buttonStyle(TVPageChipStyle(selected: onDevice))
                            .focusEffectDisabled()
                        Button("\(serverName) Server") { onDevice = false }
                            .buttonStyle(TVPageChipStyle(selected: !onDevice))
                            .focusEffectDisabled()
                    }
                    .padding(12)
                }
                if onDevice {
                    NavigationLink {
                        OpenSubtitlesAccountView()
                    } label: {
                        TVPageRowLabel(title: accountTitle, symbol: "person.crop.circle")
                    }
                    .buttonStyle(TVPageRowStyle())
                    .focusEffectDisabled()
                }
                ForEach(saved) { entry in
                    Button {
                        remove(entry)
                    } label: {
                        TVPageRowLabel(title: entry.name, detail: "On this Apple TV. Select to remove.", symbol: "trash")
                    }
                    .buttonStyle(TVPageRowStyle())
                    .focusEffectDisabled()
                }
            }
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
                if !onDevice {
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
                if serverAllowed {
                    Picker("Save To", selection: $onDevice) {
                        Text("This Device").tag(true)
                        Text("\(serverName) Server").tag(false)
                    }
                }
                Picker(AppLanguage.string("settings.language.header", default: "Language"), selection: $language) {
                    ForEach(SubtitleSearchLanguage.choices) { choice in
                        Text(choice.name).tag(choice)
                    }
                }
                if !onDevice {
                    Toggle(AppLanguage.string("ui.perfect_match_only", default: "Perfect match only"), isOn: $perfectMatch)
                        .tint(AccentPreferences.current)
                }
            } footer: {
                Text(onDevice
                    ? "Kept on this device only. Nothing changes on your server."
                    : "Downloads onto this \(serverName) server for everyone. Perfect match uses the file hash.")
            }
            .zelefinRowBackground()

            if onDevice {
                Section {
                    NavigationLink(accountTitle) { OpenSubtitlesAccountView() }
                    Button("Import a Subtitle File", systemImage: "square.and.arrow.down") { importsFile = true }
                }
                .zelefinRowBackground()
            }

            if !saved.isEmpty {
                Section {
                    ForEach(saved) { entry in
                        HStack {
                            Text(entry.name)
                            Spacer(minLength: 8)
                            Button("Remove", systemImage: "trash", role: .destructive) { remove(entry) }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("On This Device")
                }
                .zelefinRowBackground()
            }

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
        "\(item.id)|\(mediaSourceID ?? "")|\(language.code)|\(perfectMatch)|\(onDevice)"
    }

    private var emptyCopy: String {
        if onDevice, account.apiKey == nil {
            "Sign in to OpenSubtitles to search."
        } else if isSearching {
            "Searching subtitles…"
        } else if perfectMatch, !onDevice {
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
            if onDevice {
                // Without a key there is nothing to search; the account row says where to add one.
                guard account.apiKey != nil else { return }
                matches = try await account.search(item, language: language.code)
                return
            }
            guard let searcher = session.remoteSubtitleSearcher() else {
                errorMessage = ZelefinError.missingUser.localizedDescription
                return
            }
            matches = try await searcher.search(
                itemID: item.id,
                language: language.code,
                perfectMatch: perfectMatch
            )
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func download(_ match: RemoteSubtitleMatch) async {
        downloadingID = match.id
        defer { downloadingID = nil }
        do {
            if onDevice {
                let data = try await account.download(fileID: match.id)
                try keep(data, format: "srt", name: match.title)
                return
            }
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

extension OpenSubtitlesSearchView {
    private func keep(_ data: Data, format: String, name: String) throws {
        let entry = try DeviceSubtitleStore.add(data, format: format, name: name, language: language.code, item: item)
        saved = DeviceSubtitleStore.entries(for: item)
        let sidecar = DeviceSubtitleStore.sidecar(entry)
        session.updateLaunchOptions(for: item.id) { options in
            options.subtitlesDisabled = false
            options.subtitleIndex = sidecar.streamIndex
        }
        NotificationCenter.default.post(
            name: .zelefinDeviceSubtitleAdded,
            object: nil,
            userInfo: ["itemID": item.id, "sidecar": sidecar]
        )
        shortWarning = DeviceSubtitleStore.earlyEnd(of: data, runtime: item.runtime).map {
            "Saved, but the last line is at \(Self.clock($0)) and this video runs \(Self.clock(item.runtime ?? 0)). It may be for a short or an extra. If so, remove it here and pick another result."
        }
        didSave = true
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }

    private func remove(_ entry: DeviceSubtitleStore.Entry) {
        DeviceSubtitleStore.remove(entry)
        saved = DeviceSubtitleStore.entries(for: item)
    }

    #if !os(tvOS)
    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try keep(Data(contentsOf: url), format: url.pathExtension, name: url.deletingPathExtension().lastPathComponent)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    #endif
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
