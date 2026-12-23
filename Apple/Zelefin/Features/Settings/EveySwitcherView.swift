import SwiftUI

/// The Switcher plugin for administrators: servers to import from, and the import itself.
struct EveySwitcherView: View {
    let pluginID: String

    @Environment(SessionStore.self) private var session
    @State private var sources: [EveySource]?
    @State private var error: String?

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        List {
            if let error {
                SettingsStatusText(text: error, isError: true)
                    .zelefinRowBackground()
            }
            Section {
                if let sources {
                    if sources.isEmpty {
                        Text("No servers yet.")
                    }
                    ForEach(sources) { source in
                        NavigationLink {
                            EveyImportView(pluginID: pluginID, source: source)
                        } label: {
                            SettingsStackedRow(title: source.name, subtitle: source.address)
                        }
                    }
                } else if error == nil {
                    ProgressView()
                }
                NavigationLink("Add a Server") {
                    EveyAddSourceView(pluginID: pluginID)
                }
            } footer: {
                Text("Bring what people watched on a Jellyfin or Plex server over to Evey.")
            }
            .zelefinRowBackground()
        }
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Import Watch History", systemImage: "arrow.down.circle")
        .onAppear { Task { await load() } }
    }

    private func load() async {
        do {
            sources = try await library?.importSources(pluginID: pluginID)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct EveyAddSourceView: View {
    let pluginID: String

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "jellyfin"
    @State private var label = ""
    @State private var url = ""
    @State private var key = ""
    @State private var probe: EveySourceProbe?
    @State private var error: String?
    @State private var busy = false

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }
    private var trimmedURL: String { url.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        List {
            Section {
                Picker("Type", selection: $kind) {
                    Text("Jellyfin").tag("jellyfin")
                    Text("Plex").tag("plex")
                }
                TextField("Name", text: $label)
                TextField("Address, such as http://192.168.1.20:8096", text: $url)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField(kind == "plex" ? "Plex token" : "API key", text: $key)
            } footer: {
                Text(kind == "plex"
                    ? "The server owner's X-Plex-Token."
                    : "In Jellyfin: Dashboard, API Keys, then add one.")
            }
            .zelefinRowBackground()

            if let error {
                SettingsStatusText(text: error, isError: true)
                    .zelefinRowBackground()
            }

            Section {
                if let probe {
                    SettingsStackedRow(title: "Found at \(probe.resolvedIp ?? "")", subtitle: trust(probe))
                    Button("Add This Server") { Task { await add(probe) } }
                } else {
                    Button("Check Address") { Task { await check() } }
                        .disabled(trimmedURL.isEmpty || key.isEmpty || label.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .zelefinRowBackground()
        }
        .disabled(busy)
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Add a Server", systemImage: "plus.circle")
        // The confirmation belongs to the address it was made for.
        .onChange(of: url) { probe = nil }
    }

    private func trust(_ probe: EveySourceProbe) -> String {
        if probe.plainHttp == true { return "Not encrypted: the key and the data travel in the clear." }
        return "Certificate \(probe.certSubject ?? ""): \(probe.certSha256?.prefix(24) ?? "")…"
    }

    private func check() async {
        busy = true
        defer { busy = false }
        do {
            let found = try await library?.probeSource(pluginID: pluginID, url: trimmedURL)
            guard let found, found.reachable == true else {
                error = found?.error ?? "Evey couldn't reach that address."
                return
            }
            probe = found
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add(_ probe: EveySourceProbe) async {
        busy = true
        defer { busy = false }
        do {
            try await library?.addSource(
                pluginID: pluginID, label: label.trimmingCharacters(in: .whitespaces),
                kind: kind, url: trimmedURL, key: key, probe: probe
            )
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One source: who is who, a preview of the changes, then the import.
private struct EveyImportView: View {
    let pluginID: String
    let source: EveySource

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var users: [EveySourceUser]?
    @State private var targets: [EveyImportTarget] = []
    /// Source user to Evey profile; "" is not imported.
    @State private var picks: [String: String] = [:]
    @State private var status: EveyImportStatus?
    @State private var preview: EveyImportPreview?
    @State private var excluded: Set<String> = []
    @State private var extras: [String: Set<EveyImportExtra>] = [:]
    @State private var error: String?
    @State private var busy = false
    @State private var pending: PendingChange?

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }
    private var working: Bool { busy || status?.busy == true }

    var body: some View {
        List {
            if let error {
                SettingsStatusText(text: error, isError: true)
                    .zelefinRowBackground()
            }
            if status?.busy == true {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(progress)
                    }
                }
                .zelefinRowBackground()
            }
            if let preview, preview.ready == true {
                previewSections(preview)
            } else {
                mappingSection
                results
            }
            Section {
                Button("Remove This Server", role: .destructive) {
                    let library = library
                    let id = pluginID, sourceID = source.sourceId
                    pending = PendingChange(title: "Remove \(source.name)?", message: "Its user choices and last report go too. Nothing already imported is undone.", button: "Remove") {
                        try await library?.removeSource(pluginID: id, sourceID: sourceID)
                    }
                }
            }
            .zelefinRowBackground()
        }
        .disabled(working)
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: source.name, systemImage: "arrow.down.circle")
        .task { await load() }
        .confirming($pending) { change in
            Task { await confirm(change) }
        }
    }

    private var progress: String {
        let verb = status?.phase == "applying" ? "Importing" : "Comparing"
        guard let total = status?.usersTotal, total > 0 else { return "\(verb)…" }
        return "\(verb) \(status?.currentSourceUser ?? "") (\(status?.usersDone ?? 0) of \(total))"
    }

    @ViewBuilder
    private var mappingSection: some View {
        Section {
            if let users {
                ForEach(users) { user in
                    Picker(user.name ?? user.id, selection: Binding(get: { picks[user.id] ?? "" }, set: { picks[user.id] = $0 })) {
                        Text("Don't Import").tag("")
                        ForEach(targets) { target in
                            Text(target.name).tag(target.profileID)
                        }
                    }
                }
                Button("Preview Import") { Task { await startPreview() } }
                    .disabled(mapping.isEmpty)
            } else if error == nil {
                ProgressView()
            }
        } header: {
            Text("Who Is Who")
        } footer: {
            Text("The preview writes nothing.")
        }
        .zelefinRowBackground()
    }

    @ViewBuilder
    private var results: some View {
        if status?.phase == "applied", let applied = status?.appliedUsers {
            Section("Last Import") {
                ForEach(applied, id: \.self) { user in
                    SettingsStackedRow(
                        title: "\(user.sourceUserName ?? "") → \(user.profileName ?? "")",
                        subtitle: counts([
                            (user.newlyWatched, "watched"), (user.positionsNew, "resume points"),
                            (user.positionsReplaced, "replaced"), (user.favoritesAdded, "favorites"),
                            (user.ratingsSet, "ratings"), (user.playlistsCreated, "playlists")
                        ])
                    )
                }
            }
            .zelefinRowBackground()
        }
    }

    @ViewBuilder
    private func previewSections(_ preview: EveyImportPreview) -> some View {
        ForEach(preview.users ?? [], id: \.sourceUserId) { user in
            let id = user.sourceUserId
            Section {
                Toggle("Import", isOn: Binding(
                    get: { !excluded.contains(id) },
                    set: { on in if on { excluded.remove(id) } else { excluded.insert(id) } }
                ))
                SettingsStackedRow(
                    title: counts([
                        (user.newlyWatched, "newly watched"), (user.positionsNew, "resume points"),
                        (user.positionsReplaced, "resume points replaced"), (user.playCountsRaised, "play counts")
                    ]),
                    subtitle: "\(user.matched ?? 0) found, \(user.unmatched ?? 0) not in your libraries"
                )
                if !excluded.contains(id) {
                    ForEach(user.extras, id: \.self) { extra in
                        Toggle(extra.title, isOn: Binding(
                            get: { extras[id]?.contains(extra) == true },
                            set: { on in if on { extras[id, default: []].insert(extra) } else { extras[id]?.remove(extra) } }
                        ))
                    }
                }
            } header: {
                Text("\(user.sourceUserName ?? "") → \(user.profileName ?? "")")
            }
            .zelefinRowBackground()
        }
        Section {
            ForEach(preview.errors ?? [], id: \.self) { SettingsStatusText(text: $0, isError: true) }
            Button("Import Now") { askToImport(preview) }
                .disabled((preview.users ?? []).allSatisfy { excluded.contains($0.sourceUserId) })
            Button("Discard Preview") { Task { await discard() } }
        }
        .zelefinRowBackground()
    }

    private func counts(_ parts: [(Int?, String)]) -> String {
        let text = parts.compactMap { count, word in count.flatMap { $0 > 0 ? "\($0) \(word)" : nil } }
        return text.isEmpty ? "Nothing new" : text.joined(separator: " · ")
    }

    private var mapping: [EveyImportMapping] {
        (users ?? []).compactMap { user in
            guard let target = targets.first(where: { $0.profileID == picks[user.id] }) else { return nil }
            return EveyImportMapping(sourceUserId: user.id, sourceUserName: user.name, userId: target.userID, profileId: target.profileID)
        }
    }

    private func askToImport(_ preview: EveyImportPreview) {
        guard let library, let previewID = preview.previewId else { return }
        let id = pluginID, sourceID = source.sourceId, excluded = excluded, extras = extras
        pending = PendingChange(title: "Import Now?", message: "Evey writes what the preview shows into those profiles.", button: "Import", destructive: false) {
            try await library.applyImport(pluginID: id, sourceID: sourceID, previewID: previewID, excluded: excluded, extras: extras)
        }
    }

    private func load() async {
        do {
            guard let library else { return }
            targets = try await library.importTargets()
            let found = try await library.sourceUsers(pluginID: pluginID, sourceID: source.sourceId)
            let saved = try await library.importMapping(pluginID: pluginID, sourceID: source.sourceId)
            for user in found {
                picks[user.id] = saved.isEmpty ? user.suggestedProfileId ?? "" : saved.first { $0.sourceUserId == user.id }?.profileId ?? ""
            }
            users = found
            await follow()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Watches Evey work until it is done, then shows what it built.
    private func follow() async {
        guard let library else { return }
        do {
            repeat {
                status = try await library.importStatus(pluginID: pluginID, sourceID: source.sourceId)
                if status?.busy == true { try await Task.sleep(for: .seconds(2)) }
            } while status?.busy == true
            preview = status?.phase == "preview_ready" ? try await library.importPreview(pluginID: pluginID, sourceID: source.sourceId) : nil
            if let failures = status?.errors, !failures.isEmpty { error = failures.joined(separator: "\n") }
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func startPreview() async {
        busy = true
        error = nil
        do {
            try await library?.previewImport(pluginID: pluginID, sourceID: source.sourceId, mapping: mapping)
            excluded = []
            extras = [:]
            busy = false
            await follow()
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    private func discard() async {
        do {
            try await library?.discardImportPreview(pluginID: pluginID, sourceID: source.sourceId)
            preview = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func confirm(_ change: PendingChange) async {
        busy = true
        error = nil
        do {
            try await change.work()
            busy = false
            if change.button == "Remove" {
                dismiss()
            } else {
                preview = nil
                await follow()
            }
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }
}
