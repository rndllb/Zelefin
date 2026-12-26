import SwiftUI

/// The Librarian plugin's four pages, for administrators.
struct EveyCleanupView: View {
    let pluginID: String

    var body: some View {
        List {
            Section {
                NavigationLink("Missing") { EveyMissingView(pluginID: pluginID) }
                NavigationLink("Duplicates") { EveyDuplicatesView(pluginID: pluginID) }
                NavigationLink("Trash") { EveyTrashView() }
            }
            .zelefinRowBackground()
        }
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Library Cleanup", systemImage: "trash")
    }
}

/// A change waiting for a yes.
struct PendingChange {
    var title: String
    var message: String
    var button: String
    var destructive = true
    var work: () async throws -> Void
}

extension View {
    func confirming(_ change: Binding<PendingChange?>, then run: @escaping (PendingChange) -> Void) -> some View {
        alert(
            change.wrappedValue?.title ?? "",
            isPresented: Binding(get: { change.wrappedValue != nil }, set: { if !$0 { change.wrappedValue = nil } }),
            presenting: change.wrappedValue
        ) { pending in
            Button("Cancel", role: .cancel) {}
            Button(pending.button, role: pending.destructive ? .destructive : nil) { run(pending) }
        } message: { pending in
            Text(pending.message)
        }
    }
}

private func fileSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

private struct EveyMissingView: View {
    let pluginID: String

    @Environment(SessionStore.self) private var session
    @State private var gaps: EveyGaps?
    @State private var status: String?
    @State private var failed = false
    @State private var pending: PendingChange?

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        List {
            if let status {
                SettingsStatusText(text: status, isError: failed)
                    .zelefinRowBackground()
            }
            if let gaps {
                ForEach(gaps.sagas ?? [], id: \.collectionId) { saga in
                    Section(saga.name ?? "Saga") {
                        ForEach(saga.missing ?? [], id: \.self) { film in
                            HStack {
                                SettingsStackedRow(title: film.title ?? "Film", subtitle: film.releaseDate.map { String($0.prefix(4)) } ?? "")
                                Spacer()
                                if let status = film.requestStatus, status != "none" {
                                    Text("Requested")
                                        .foregroundStyle(.secondary)
                                } else if let id = film.tmdbId?.value {
                                    Button("Request") { ask(film.title ?? "this film", id) }
                                }
                            }
                        }
                    }
                    .zelefinRowBackground()
                }
                Section("Series") {
                    if (gaps.series ?? []).isEmpty {
                        Text("No missing seasons or episodes.")
                    }
                    ForEach(gaps.series ?? [], id: \.seriesId) { series in
                        SettingsStackedRow(title: series.title ?? "Series", subtitle: series.summary)
                        #if os(tvOS)
                            .focusable()
                        #endif
                    }
                }
                .zelefinRowBackground()
            } else if status == nil {
                SkeletonList()
                    .zelefinRowBackground()
            }
        }
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Missing", systemImage: "questionmark.folder")
        .task { await load() }
        .confirming($pending) { change in
            Task {
                do {
                    try await change.work()
                    status = "Requested."
                    failed = false
                    await load()
                } catch {
                    status = error.localizedDescription
                    failed = true
                }
            }
        }
    }

    private func ask(_ title: String, _ id: Int64) {
        let library = library
        pending = PendingChange(title: "Request \(title)?", message: "Evey adds it to your requests.", button: "Request", destructive: false) {
            try await library?.requestMissingFilms([id])
        }
    }

    private func load() async {
        do {
            gaps = try await library?.catalogGaps(pluginID: pluginID)
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }
}

private struct EveyDuplicatesView: View {
    let pluginID: String

    @Environment(SessionStore.self) private var session
    @State private var groups: [EveyDuplicateGroup]?
    /// The copy the administrator chose to keep, by group.
    @State private var chosen: [String: String] = [:]
    @State private var status: String?
    @State private var failed = false
    @State private var busy = false
    @State private var pending: PendingChange?
    /// What was set aside as not a duplicate, shared with the plugin's page.
    @State private var dismissed: Set<String> = []

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        List {
            if let status {
                SettingsStatusText(text: status, isError: failed)
                    .zelefinRowBackground()
            }
            if let groups {
                let shown = groups.filter { !dismissed.contains($0.dismissalKey) }
                if shown.isEmpty {
                    Text("No duplicates found.")
                        .zelefinRowBackground()
                }
                ForEach(shown) { group in
                    Section {
                        if group.isSeries {
                            seriesRows(group)
                        } else {
                            filmRows(group)
                        }
                        Button("Not a Duplicate") {
                            Task { await setAside(dismissed.union([group.dismissalKey])) }
                        }
                    } header: {
                        Text("\(group.title)\(group.entries.first?.year.map { " (\($0))" } ?? "")")
                    }
                    .zelefinRowBackground()
                }
                if dismissed.contains(where: { $0.hasPrefix("dup:") }) {
                    Button("Show Set Aside Again") {
                        Task { await setAside(dismissed.filter { !$0.hasPrefix("dup:") }) }
                    }
                    .zelefinRowBackground()
                }
            } else if status == nil {
                SkeletonList()
                    .zelefinRowBackground()
            }
        }
        .disabled(busy)
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Duplicates", systemImage: "doc.on.doc")
        .task { await load() }
        .confirming($pending) { change in
            Task { await run(change) }
        }
    }

    @ViewBuilder
    private func filmRows(_ group: EveyDuplicateGroup) -> some View {
        let plan = group.plan(keeping: chosen[group.id])
        ForEach(group.entries) { copy in
            Button {
                chosen[group.id] = copy.id
            } label: {
                HStack {
                    SettingsStackedRow(title: fileName(copy), subtitle: quality(copy), caption: copy.filePath ?? "")
                    Spacer()
                    if plan?.keep.id == copy.id {
                        Label("Keep", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
        }
        if let plan {
            Button("Move \(plan.spares.count == 1 ? "Spare Copy" : "\(plan.spares.count) Spare Copies") to Trash", role: .destructive) {
                let library = library
                let names = plan.spares.map(fileName).joined(separator: "\n")
                pending = PendingChange(
                    title: "Move to Trash?",
                    message: "\(names)\n\nKept: \(fileName(plan.keep)). Files can be restored from Trash.",
                    button: "Move to Trash"
                ) {
                    try await library?.trashCopies(plan.spares.map(\.id), keeping: plan.keep.id)
                }
            }
        }
    }

    @ViewBuilder
    private func seriesRows(_ group: EveyDuplicateGroup) -> some View {
        let fullest = group.entries.max { ($0.series?.episodes?.value ?? 0) < ($1.series?.episodes?.value ?? 0) }
        let target = group.entries.first { $0.id == chosen[group.id] } ?? fullest
        ForEach(group.entries) { entry in
            Button {
                chosen[group.id] = entry.id
            } label: {
                HStack {
                    SettingsStackedRow(
                        title: "\(entry.series?.episodes?.value ?? 0) episodes · \(fileSize(entry.series?.size?.value ?? 0))",
                        subtitle: entry.series?.folder ?? ""
                    )
                    Spacer()
                    if target?.id == entry.id {
                        Label("Keep", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
        }
        if let target {
            ForEach(group.entries.filter { $0.id != target.id }) { source in
                Button("Merge \(source.series?.folder?.split(separator: "/").last.map(String.init) ?? "the other") Into the Kept One") {
                    Task { await preview(source, into: target) }
                }
            }
        }
    }

    private func fileName(_ item: EveyPublicItem) -> String {
        item.filePath?.split(separator: "/").last.map(String.init) ?? item.title ?? "File"
    }

    private func quality(_ item: EveyPublicItem) -> String {
        let quality = item.quality
        var parts: [String] = []
        if let height = quality?.height?.value, height > 0 { parts.append("\(height)p") }
        if let codec = quality?.videoCodec, !codec.isEmpty { parts.append(codec.uppercased()) }
        if let hdr = quality?.hdrType, !hdr.isEmpty { parts.append(hdr) }
        if let size = item.fileSize?.value, size > 0 { parts.append(fileSize(size)) }
        return parts.joined(separator: " · ")
    }

    private func preview(_ source: EveyPublicItem, into target: EveyPublicItem) async {
        guard let library else { return }
        do {
            let result = try await library.previewMerge(from: source.id, into: target.id)
            guard result.state == "ok", result.movable > 0 else {
                status = "Evey can't merge these (\(result.state ?? "no reason given"))."
                failed = true
                return
            }
            pending = PendingChange(
                title: "Merge Series?",
                message: "Evey moves \(result.movable) files from \(source.series?.folder ?? "one folder") into \(target.series?.folder ?? "the other").",
                button: "Merge"
            ) {
                try await library.merge(from: source.id, into: target.id)
            }
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }

    private func run(_ change: PendingChange) async {
        busy = true
        defer { busy = false }
        do {
            try await change.work()
            status = "Done."
            failed = false
        } catch {
            status = error.localizedDescription
            failed = true
        }
        await load()
    }

    private func setAside(_ keys: Set<String>) async {
        do {
            try await library?.saveDismissed(keys, pluginID: pluginID)
            dismissed = keys
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }

    private func load() async {
        do {
            // Read first: saving without it would forget what was set aside elsewhere.
            dismissed = try await library?.dismissedFindings(pluginID: pluginID) ?? []
            groups = try await library?.duplicates(pluginID: pluginID)
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }
}

private struct EveyTrashView: View {
    @Environment(SessionStore.self) private var session
    @State private var files: [EveyTrashedFile]?
    @State private var status: String?
    @State private var failed = false
    @State private var busy = false
    @State private var pending: PendingChange?

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        List {
            if let status {
                SettingsStatusText(text: status, isError: failed)
                    .zelefinRowBackground()
            }
            if let files {
                if files.isEmpty {
                    Text("The trash is empty.")
                        .zelefinRowBackground()
                }
                ForEach(files) { file in
                    Section {
                        SettingsStackedRow(
                            title: file.name,
                            subtitle: [fileSize(file.size?.value ?? 0), file.why].compactMap(\.self).joined(separator: " · "),
                            caption: file.originalPath ?? ""
                        )
                        Button("Restore") {
                            let library = library
                            Task { await run { try await library?.restoreTrashed([file.trashedPath]) } }
                        }
                        Button("Delete for Good", role: .destructive) {
                            askToDelete([file], title: "Delete \(file.name)?")
                        }
                    }
                    .zelefinRowBackground()
                }
                if files.count > 1 {
                    Button("Empty Trash", role: .destructive) {
                        askToDelete(files, title: "Delete all \(files.count) files?")
                    }
                    .zelefinRowBackground()
                }
            } else if status == nil {
                SkeletonList()
                    .zelefinRowBackground()
            }
        }
        .disabled(busy)
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Trash", systemImage: "trash")
        .task { await load() }
        .confirming($pending) { change in
            Task { await run(change.work) }
        }
    }

    private func askToDelete(_ doomed: [EveyTrashedFile], title: String) {
        let library = library
        pending = PendingChange(title: title, message: "This can't be undone.", button: "Delete for Good") {
            try await library?.purgeTrashed(doomed.map(\.trashedPath))
        }
    }

    private func run(_ work: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await work()
            status = "Done."
            failed = false
        } catch {
            status = error.localizedDescription
            failed = true
        }
        await load()
    }

    private func load() async {
        do {
            files = try await library?.trashedFiles()
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }
}
