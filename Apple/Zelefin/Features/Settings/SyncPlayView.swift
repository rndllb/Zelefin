import SwiftUI

struct SyncPlayView: View {
    @Environment(SessionStore.self) private var session
    @State private var groups: [SyncPlayGroupInfo] = []
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var newName = ""
    @State private var roomCode = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Section {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
                .zelefinRowBackground()
            }
            if let name = session.syncPlayGroupName, session.syncPlayGroupID != nil {
                Section {
                    LabeledContent(AppLanguage.string("ui.joined", default: "Joined"), value: name)
                    Button(AppLanguage.string("ui.leave_group", default: "Leave Group"), role: .destructive) {
                        Task { await leave() }
                    }
                    .disabled(isWorking)
                } header: {
                    Text(AppLanguage.string("settings.this_device", default: "This Device"))
                }
                .zelefinRowBackground()
            }
            if session.isEveyServer {
                WatchRoomJoinSection(code: $roomCode, errorMessage: $errorMessage) {}
            } else {
            Section {
                ZelefinSettingsTextField(AppLanguage.string("ui.name", default: "Name"), text: $newName)
                Button(AppLanguage.string("common.create", default: "Create")) {
                    Task { await create() }
                }
                .disabled(isWorking || newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text(AppLanguage.string("ui.new_group", default: "New Group"))
            }
            .zelefinRowBackground()
            Section {
                if isLoading && groups.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if groups.isEmpty {
                    SettingsStackedRow(title: AppLanguage.string("ui.no_syncplay_groups_are_running", default: "No SyncPlay groups are running."))
                } else {
                    ForEach(groups) { group in
                        Button {
                            Task { await join(group) }
                        } label: {
                            SettingsStackedRow(title: group.name, subtitle: group.subtitle)
                        }
                        .buttonStyle(.plain)
                        .disabled(isWorking || session.syncPlayGroupID == group.id)
                        .opacity(session.syncPlayGroupID == group.id ? 0.55 : 1)
                    }
                }
            } header: {
                Text(AppLanguage.string("ui.groups", default: "Groups"))
            }
            .zelefinRowBackground()
            }
        }
        .zelefinInsetGroupedList()
        .refreshable { await load(showProgress: false) }
        .zelefinSettingsChrome(title: session.watchTogetherName, systemImage: "person.3.fill")
        .task { await load() }
    }

    private func load(showProgress: Bool = true) async {
        guard let library = session.library else {
            isLoading = false
            errorMessage = "Sign in to use \(session.watchTogetherName)."
            return
        }
        if showProgress, groups.isEmpty { isLoading = true }
        do {
            groups = try await library.syncPlayGroups()
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.createSyncPlayGroup(name: name)
            newName = ""
            await load(showProgress: false)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func join(_ group: SyncPlayGroupInfo) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.joinSyncPlayGroup(group)
            await load(showProgress: false)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func leave() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.leaveSyncPlayGroup()
            await load(showProgress: false)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct SyncPlayPlaySheet: View {
    let item: MediaItem
    var onClose: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var groups: [SyncPlayGroupInfo] = []
    @State private var newName = ""
    @State private var roomCode = ""
    @State private var errorMessage: String?

    var body: some View {
        #if os(tvOS)
        TVTitlePage(title: session.watchTogetherName, item: item, onClose: onClose) {
            if let errorMessage {
                TVPageMessage(text: errorMessage, isError: true)
            }
            if session.isEveyServer {
                TVPageSection(note: "Others join with the room code, shown while you watch and under Watch Together in Settings.") {
                    Button {
                        Task { await createAndPlay(named: "Watch Together") }
                    } label: {
                        TVPageRowLabel(title: "Start a Room", symbol: "person.2.fill")
                    }
                    .buttonStyle(TVPageRowStyle())
                    .focusEffectDisabled()
                }
                TVPageSection(title: "Join a Room") {
                    ZelefinSettingsTextField("Room code", text: $roomCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 28)
                    Button("Join") {
                        Task { await joinRoom() }
                    }
                    .buttonStyle(TVPageChipStyle())
                    .focusEffectDisabled()
                    .disabled(roomCode.trimmingCharacters(in: .whitespaces).count < 4)
                }
            } else {
                TVPageSection(title: AppLanguage.string("ui.new_group", default: "New Group")) {
                    ZelefinSettingsTextField(AppLanguage.string("ui.name", default: "Name"), text: $newName)
                        .padding(.horizontal, 28)
                    Button(AppLanguage.string("ui.start", default: "Start")) {
                        Task { await createAndPlay(named: newName) }
                    }
                    .buttonStyle(TVPageChipStyle())
                    .focusEffectDisabled()
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                TVPageSection(title: AppLanguage.string("ui.join_and_play", default: "Join and Play")) {
                    if groups.isEmpty {
                        TVPageMessage(text: AppLanguage.string("ui.no_groups_yet_create_one_to_watch_together", default: "No groups yet. Create one to watch together."))
                    }
                    ForEach(groups) { group in
                        Button {
                            Task { await joinAndPlay(group) }
                        } label: {
                            TVPageRowLabel(title: group.name, symbol: "person.2")
                        }
                        .buttonStyle(TVPageRowStyle())
                        .focusEffectDisabled()
                    }
                }
            }
        }
        .task {
            if !session.isEveyServer {
                groups = (try? await session.library?.syncPlayGroups()) ?? []
            }
        }
        #else
        TitleSheet(title: session.watchTogetherName, onClose: onClose) {
            List {
                if let errorMessage {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
                if session.isEveyServer {
                    Section {
                        Button("Start a Room") {
                            Task { await createAndPlay(named: "Watch Together") }
                        }
                    } footer: {
                        Text("Others join with the room code, shown while you watch and under Watch Together in Settings.")
                    }
                    .zelefinRowBackground()
                    WatchRoomJoinSection(code: $roomCode, errorMessage: $errorMessage, onJoined: onClose)
                } else {
                Section {
                    ZelefinSettingsTextField(AppLanguage.string("ui.name", default: "Name"), text: $newName)
                    Button(AppLanguage.string("ui.start", default: "Start")) {
                        Task { await createAndPlay(named: newName) }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text(AppLanguage.string("ui.new_group", default: "New Group"))
                }
                .zelefinRowBackground()
                Section {
                    if groups.isEmpty {
                        SettingsStackedRow(title: AppLanguage.string("ui.no_groups_yet_create_one_to_watch_together", default: "No groups yet. Create one to watch together."))
                    } else {
                        ForEach(groups) { group in
                            Button {
                                Task { await joinAndPlay(group) }
                            } label: {
                                SettingsStackedRow(title: group.name)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text(AppLanguage.string("ui.join_and_play", default: "Join and Play"))
                }
                .zelefinRowBackground()
                }
            }
            .task {
                groups = (try? await session.library?.syncPlayGroups()) ?? []
            }
        }
        #endif
    }

    #if os(tvOS)
    private func joinRoom() async {
        do {
            try await session.joinWatchRoom(code: roomCode)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    #endif

    private func createAndPlay(named title: String) async {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            try await session.playInSyncPlay(item, createGroupNamed: name)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func joinAndPlay(_ group: SyncPlayGroupInfo) async {
        do {
            try await session.joinSyncPlayGroup(group)
            try await session.playInSyncPlay(item)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Joining an Evey watch-together room is by its code.
private struct WatchRoomJoinSection: View {
    @Binding var code: String
    @Binding var errorMessage: String?
    var onJoined: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var isJoining = false

    var body: some View {
        Section {
            ZelefinSettingsTextField("Room code", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Join") {
                Task {
                    isJoining = true
                    defer { isJoining = false }
                    do {
                        try await session.joinWatchRoom(code: code)
                        errorMessage = nil
                        onJoined()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
            .disabled(isJoining || code.trimmingCharacters(in: .whitespaces).count < 4)
        } header: {
            Text("Join a Room")
        }
        .zelefinRowBackground()
    }
}
