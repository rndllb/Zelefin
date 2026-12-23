import SwiftUI

struct IdentifySheet: View {
    let item: MediaItem
    var onClose: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var hits: [RemoteIdentifyHit] = []
    @State private var loading = true
    @State private var applying: String?
    @State private var errorMessage: String?

    var body: some View {
        #if os(tvOS)
        TVTitlePage(title: AppLanguage.string("ui.identify", default: "Identify"), item: item, busy: applying != nil, onClose: onClose) {
            TVPageSection(
                title: "Matches for \(item.name)",
                note: AppLanguage.string("Choosing a match replaces this title's metadata and artwork with the provider's.", default: "Choosing a match replaces this title's metadata and artwork with the provider's.")
            ) {
                if loading {
                    TVPageMessage(text: AppLanguage.string("ui.searching", default: "Searching…"), loading: true)
                } else if let errorMessage {
                    TVPageMessage(text: errorMessage, isError: true)
                } else if hits.isEmpty {
                    TVPageMessage(text: AppLanguage.string("ui.no_matches_found", default: "No matches found."))
                } else {
                    ForEach(hits) { hit in
                        Button {
                            Task { await apply(hit) }
                        } label: {
                            TVPageRowLabel(
                                title: [hit.name, hit.year.map(String.init)].compactMap { $0 }.joined(separator: " · "),
                                detail: hit.overview,
                                imageURL: hit.imageURL,
                                showsImage: true,
                                busy: applying == hit.id
                            )
                        }
                        .buttonStyle(TVPageRowStyle())
                        .focusEffectDisabled()
                        .disabled(applying != nil)
                    }
                }
            }
        }
        .task { await load() }
        #else
        TitleSheet(title: AppLanguage.string("ui.identify", default: "Identify"), closeDisabled: applying != nil, onClose: onClose) {
            List {
                Section {
                    if loading {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(AppLanguage.string("ui.searching", default: "Searching…")).foregroundStyle(.secondary)
                        }
                    } else if let errorMessage {
                        SettingsStatusText(text: errorMessage, isError: true)
                    } else if hits.isEmpty {
                        Text(AppLanguage.string("ui.no_matches_found", default: "No matches found.")).foregroundStyle(.secondary)
                    } else {
                        ForEach(hits) { hit in
                            Button {
                                Task { await apply(hit) }
                            } label: {
                                HStack(alignment: .center, spacing: 8) {
                                    TitleSheetRow(
                                        title: [hit.name, hit.year.map(String.init)].compactMap { $0 }.joined(separator: " · "),
                                        detail: hit.overview,
                                        imageURL: hit.imageURL,
                                        showsImage: true
                                    )
                                    if applying == hit.id {
                                        ProgressView()
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(applying != nil)
                        }
                    }
                } header: {
                    Text("Matches for \(item.name)")
                } footer: {
                    Text(AppLanguage.string("Choosing a match replaces this title's metadata and artwork with the provider's.", default: "Choosing a match replaces this title's metadata and artwork with the provider's."))
                        .font(TitleSheetFont.note)
                }
                .zelefinRowBackground()
            }
            .task { await load() }
        }
        #endif
    }

    private func load() async {
        loading = true
        hits = await session.library?.identifyHits(for: item) ?? []
        loading = false
    }

    private func apply(_ hit: RemoteIdentifyHit) async {
        applying = hit.id
        do {
            try await session.library?.applyIdentify(itemID: item.id, hit: hit)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
            applying = nil
        }
    }
}

struct EditMetadataSheet: View {
    let item: MediaItem
    var onClose: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var draft: ItemMetadataDraft
    @State private var busy = false
    @State private var errorMessage: String?

    init(item: MediaItem, onClose: @escaping () -> Void) {
        self.item = item
        self.onClose = onClose
        _draft = State(initialValue: ItemMetadataDraft(item: item))
    }

    var body: some View {
        #if os(tvOS)
        TVTitlePage(title: AppLanguage.string("ui.edit_metadata", default: "Edit Metadata"), item: item, busy: busy, onClose: onClose) {
            Button {
                Task { await save() }
            } label: {
                Label(busy ? "Saving…" : "Save", systemImage: "checkmark")
            }
            .buttonStyle(TVPageChipStyle(selected: true))
            .disabled(busy)
        } content: {
            if let errorMessage {
                TVPageMessage(text: errorMessage, isError: true)
            }
            TVPageSection(title: AppLanguage.string("settings.title_field", default: "Title")) {
                tvField("Name", text: $draft.name)
                HStack(alignment: .top, spacing: 30) {
                    tvField("Year", text: $draft.year)
                    tvField("Rating", text: $draft.officialRating)
                }
            }
            TVPageSection(
                title: AppLanguage.string("ui.categories", default: "Categories"),
                note: AppLanguage.string("Separate genres and tags with commas.", default: "Separate genres and tags with commas.")
            ) {
                tvField("Genres", text: $draft.genres)
                tvField("Tags", text: $draft.tags)
            }
            TVPageSection(title: AppLanguage.string("ui.overview", default: "Overview")) {
                tvField("Description", text: $draft.overview)
                if !draft.overview.isEmpty {
                    Text(draft.overview)
                        .font(.system(size: 24))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        #else
        TitleSheet(
            title: AppLanguage.string("ui.edit_metadata", default: "Edit Metadata"),
            closeDisabled: busy,
            confirmTitle: busy ? "Saving…" : "Save",
            confirmDisabled: busy,
            onConfirm: { Task { await save() } },
            onClose: onClose
        ) {
            List {
                if let errorMessage {
                    Section {
                        SettingsStatusText(text: errorMessage, isError: true)
                    }
                    .zelefinRowBackground()
                }
                Section(AppLanguage.string("settings.title_field", default: "Title")) {
                    TitleSheetField(label: "Name", text: $draft.name)
                    TitleSheetField(label: "Year", text: $draft.year, prompt: "2021")
                    TitleSheetField(label: "Rating", text: $draft.officialRating, prompt: "PG-13")
                }
                .zelefinRowBackground()
                Section {
                    TitleSheetField(label: "Genres", text: $draft.genres, prompt: "Drama, Science Fiction")
                    TitleSheetField(label: "Tags", text: $draft.tags)
                } header: {
                    Text(AppLanguage.string("ui.categories", default: "Categories"))
                } footer: {
                    Text(AppLanguage.string("Separate genres and tags with commas.", default: "Separate genres and tags with commas."))
                        .font(TitleSheetFont.note)
                }
                .zelefinRowBackground()
                Section(AppLanguage.string("ui.overview", default: "Overview")) {
                    TitleSheetField(label: "Description", text: $draft.overview, multiline: true)
                }
                .zelefinRowBackground()
            }
        }
        #endif
    }

    #if os(tvOS)
    private func tvField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            ZelefinSettingsTextField(label, text: text)
                .padding(.horizontal, 28)
                .padding(.vertical, 8)
        }
    }
    #endif

    private func save() async {
        busy = true
        do {
            try await session.library?.updateItemMetadata(itemID: item.id, draft: draft)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
            busy = false
        }
    }
}
