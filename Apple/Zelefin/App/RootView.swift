import SwiftUI

struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads
    @Environment(DeepLinkStore.self) private var deepLinks
    @Environment(\.appLanguage) private var appLanguage
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var profileSheet: ProfileSheet?
    @Namespace private var nowPlayingTransition

    var body: some View {
        let _ = appLanguage
        rootContent
            .environment(\.nowPlayingTransition, nowPlayingTransition)
            .modifier(ProfileSheetPresenter(profileSheet: $profileSheet))
            .modifier(RootNotificationModifier(profileSheet: $profileSheet))
            .modifier(RootSessionLifecycleModifier(profileSheet: $profileSheet))
            .modifier(DeepLinkTitlePresenter())
            #if targetEnvironment(macCatalyst)
            // fullScreenCover keeps the size it was presented at, so expanding the Mac window
            // left the picture in the top-left. An overlay is part of the window and resizes with it.
            .overlay {
                if let item = session.pendingPlayerItem {
                    PlayerView(item: item)
                        .environment(session)
                        .environment(downloads)
                        .ignoresSafeArea()
                }
            }
            #else
            .fullScreenCover(item: Binding(
                get: { session.pendingPlayerItem },
                set: { session.pendingPlayerItem = $0 }
            )) { item in
                PlayerView(item: item)
                    .environment(session)
                    .environment(downloads)
                    .nowPlayingZoom(in: nowPlayingTransition)
            }
            #endif
            .alert(
                "Can't Open Title",
                isPresented: Binding(
                    get: { deepLinks.errorMessage != nil },
                    set: { if !$0 { deepLinks.clearError() } }
                )
            ) {
                if let url = deepLinks.browserFallbackURL {
                    Button(AppLanguage.string("ui.open_in_browser", default: "Open in Browser")) { openURL(url) }
                }
                Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
            } message: {
                Text(deepLinks.errorMessage ?? "")
            }
            .alert(
                "Signed Out",
                isPresented: Binding(
                    get: { session.authNotice != nil },
                    set: { if !$0 { session.authNotice = nil } }
                )
            ) {
                Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
            } message: {
                Text(session.authNotice ?? "")
            }
            .alert(
                session.incomingSessionMessage?.alertTitle ?? "Message",
                isPresented: Binding(
                    get: { session.incomingSessionMessage != nil },
                    set: { if !$0 { session.incomingSessionMessage = nil } }
                )
            ) {
                Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) { session.incomingSessionMessage = nil }
            } message: {
                if let body = session.incomingSessionMessage?.alertBody {
                    Text(body)
                }
            }
            .task(id: session.incomingSessionMessage?.id) {
                await dismissSessionMessageIfTimedOut()
            }
            .preferredColorScheme(.dark)
            .zelefinAccentTint()
            .task {
                await session.restore()
                #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
                ZelefinLiveActivityController.shared.endLegacyPlaybackActivities()
                #endif
                RemoteSessionsLiveActivityMonitor.startIfEnabled()
                consumePendingNotificationDestination()
                await deepLinks.flushPending(session: session)
            }
            #if !os(tvOS)
            // Evey: register for push, and watch the bell while open for what push doesn't carry.
            .task(id: EveyAlertKey(active: scenePhase == .active, account: session.session?.accountID, isEvey: session.isEveyServer && session.isSignedIn)) {
                guard scenePhase == .active, session.isEveyServer, session.isSignedIn, !session.isReviewDemo else { return }
                Task { await session.syncEveyPush() }
                await EveyAlertMonitor.shared.run(session: session)
            }
            #endif
            .onReceive(NotificationCenter.default.publisher(for: .zelefinPlaybackSessions)) { notification in
                guard RemoteSessionsLiveActivityMonitor.isEnabled else { return }
                let sessions = notification.object as? [PlaybackSession] ?? []
                RemoteSessionsLiveActivityMonitor.handle(
                    sessions,
                    localDeviceID: session.session?.deviceID
                )
            }
    }

    @ViewBuilder
    private var rootContent: some View {
        if session.isRestoring {
            ZelefinLoadingView()
        } else if session.isSignedIn {
            MainTabView()
                .modifier(FirstRunSetupPresenter())
        } else {
            ConnectView()
        }
    }

    private func consumePendingNotificationDestination() {
        if let itemID = LibraryAlertCenter.shared.takePendingItemID() {
            deepLinks.openLibraryItem(itemID, session: session)
        }
        if LibraryAlertCenter.shared.takePendingScheduledTasks() {
            guard session.isSignedIn else { return }
            profileSheet = .scheduledTasks
        }
    }

    private func dismissSessionMessageIfTimedOut() async {
        guard let message = session.incomingSessionMessage, let timeout = message.timeoutMs, timeout > 0 else { return }
        try? await Task.sleep(for: .milliseconds(timeout))
        if session.incomingSessionMessage?.id == message.id {
            session.incomingSessionMessage = nil
        }
    }
}

private struct FirstRunSetupPresenter: ViewModifier {
    @Environment(SessionStore.self) private var session

    private var isShowing: Bool { session.needsFirstRunSetup && !AddUserPopup.shared.isUp }

    func body(content: Content) -> some View {
        #if os(tvOS)
        // Menu always closes a full-screen cover. In an overlay it can go back a page instead.
        content
            .disabled(isShowing)
            .overlay {
                if isShowing {
                    FirstRunSetupView()
                        .environment(session)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: isShowing)
        #else
        content
            .fullScreenCover(isPresented: Binding(
                get: { isShowing },
                set: { if !$0 { session.completeFirstRunSetup() } }
            )) {
                FirstRunSetupView()
                    .environment(session)
            }
        #endif
    }
}

private struct RootNotificationModifier: ViewModifier {
    @Environment(SessionStore.self) private var session
    @Environment(DeepLinkStore.self) private var deepLinks
    @Binding var profileSheet: ProfileSheet?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .zelefinProfileSheet)) { notification in
                guard session.isSignedIn else { return }
                profileSheet = notification.object as? ProfileSheet
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinRemotePlayItem)) { notification in
                guard let itemID = notificationString(notification.object) else { return }
                if session.syncPlayGroupID != nil {
                    Task {
                        let start = (notification.userInfo?["startSeconds"] as? TimeInterval)
                            ?? (notification.userInfo?["startSeconds"] as? Double)
                        await session.presentSyncPlayItem(id: itemID, start: start)
                    }
                } else {
                    deepLinks.openLibraryItem(itemID, session: session)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinSyncPlayJoined)) { notification in
                session.noteSyncPlayJoined(
                    groupID: notificationString(notification.object),
                    name: notification.userInfo?["name"] as? String
                )
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinSyncPlayLeft)) { _ in
                session.noteSyncPlayLeft()
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinSyncPlayQueueItem)) { notification in
                session.noteSyncPlayPlaylistItem(notificationString(notification.object))
                if let name = session.syncPlayGroupName {
                    SyncPlayActivityPresenter.update(statusLine: "Queue updated", groupName: name)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinPushTokenReady)) { notification in
                guard let token = notification.object as? String else { return }
                Task { await session.registerPushToken(token) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinOpenLibraryItem)) { notification in
                _ = LibraryAlertCenter.shared.takePendingItemID()
                guard let itemID = notification.object as? String else { return }
                deepLinks.openLibraryItem(itemID, session: session)
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinOpenScheduledTasks)) { _ in
                _ = LibraryAlertCenter.shared.takePendingScheduledTasks()
                guard session.isSignedIn else { return }
                profileSheet = .scheduledTasks
            }
            .onReceive(NotificationCenter.default.publisher(for: .zelefinSessionMessage)) { notification in
                guard let message = notification.object as? SessionDisplayMessage else { return }
                session.incomingSessionMessage = message
            }
    }
}

private struct RootSessionLifecycleModifier: ViewModifier {
    @Environment(SessionStore.self) private var session
    @Environment(DeepLinkStore.self) private var deepLinks
    @Environment(\.scenePhase) private var scenePhase
    @Binding var profileSheet: ProfileSheet?

    func body(content: Content) -> some View {
        content
            .onChange(of: session.isSignedIn) { _, signedIn in
                if !signedIn {
                    profileSheet = nil
                    deepLinks.dismissPresentedItem()
                } else {
                    Task { await deepLinks.flushPending(session: session) }
                }
            }
            // A fresh sign-in (Add User included) can fire first-run setup while the profile
            // sheet is still up. The setup cover is anchored under that sheet, and on Apple TV
            // the sheet leaves the whole tree disabled, so the cover inherited disabled buttons
            // with no focus and no way out. Close the sheet so setup is the only thing presented.
            .onChange(of: session.needsFirstRunSetup) { _, needsSetup in
                if needsSetup {
                    profileSheet = nil
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard session.isSignedIn, !session.isReviewDemo else { return }
                if phase == .active {
                    consumePendingNotificationDestination()
                    Task { await session.renewCompanionPush() }
                }
            }
            .onOpenURL { url in
                Task { await deepLinks.handle(url, session: session) }
            }
            #if os(tvOS)
            // The Apple TV Home Screen's Top Shelf shows what is featured on Home, and clears when signed out.
            .onChange(of: session.homeLayout) { _, _ in TopShelfPublisher.publish(session: session) }
            .onChange(of: session.isSignedIn) { _, _ in TopShelfPublisher.publish(session: session) }
            #endif
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .onChange(of: session.homeLayout) { _, _ in
                WidgetPublisher.publish(session: session)
                ExtraWidgetsPublisher.publish(session: session)
            }
            .onChange(of: session.isSignedIn) { _, _ in
                WidgetPublisher.publish(session: session)
                ExtraWidgetsPublisher.publish(session: session)
            }
            #endif
    }

    private func consumePendingNotificationDestination() {
        if let itemID = LibraryAlertCenter.shared.takePendingItemID() {
            deepLinks.openLibraryItem(itemID, session: session)
        }
        if LibraryAlertCenter.shared.takePendingScheduledTasks() {
            guard session.isSignedIn else { return }
            profileSheet = .scheduledTasks
        }
    }
}

private struct EveyAlertKey: Hashable {
    var active: Bool
    var account: String?
    var isEvey: Bool
}

private func notificationString(_ object: Any?) -> String? {
    switch object {
    case let text as String:
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    case let uuid as UUID:
        return uuid.uuidString
    default:
        return nil
    }
}

/// Profile, Settings and the account sheets. Apple TV has no sheets worth the name, so they take the
/// whole screen there.
private struct ProfileSheetPresenter: ViewModifier {
    @Binding var profileSheet: ProfileSheet?
    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads

    func body(content: Content) -> some View {
        #if os(tvOS)
        // A full-screen cover answers Menu by closing itself, even from a pushed page. An overlay
        // keeps Menu as Back inside Settings, the way the rest of the app behaves.
        content
            .disabled(profileSheet != nil)
            .overlay {
                if let destination = profileSheet {
                    ProfileSheetContainer(destination: destination)
                        .id(destination)
                        .environment(session)
                        .environment(downloads)
                        .environment(\.playsInLocalCover, true)
                        .background(Color.zelefinPage.ignoresSafeArea())
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: profileSheet)
        #elseif targetEnvironment(macCatalyst)
        if MacInWindowSheet.isNeeded {
            content
                .sheet(item: Binding(
                    get: { profileSheet == .settings ? nil : profileSheet },
                    set: { next in
                        // A closing native sheet must not clear the Settings panel that replaced it.
                        if profileSheet == .settings, next == nil { return }
                        profileSheet = next
                    }
                )) { sheet($0) }
                .background(MacInWindowSheetAnchor(
                    destination: profileSheet == .settings ? .settings : nil,
                    makeContent: { AnyView(sheet($0)) },
                    onClosed: { if profileSheet == $0 { profileSheet = nil } }
                ))
        } else {
            content.sheet(item: $profileSheet) { sheet($0) }
        }
        #else
        content.sheet(item: $profileSheet) { sheet($0) }
        #endif
    }

    #if !os(tvOS)
    private func sheet(_ destination: ProfileSheet) -> some View {
        ProfileSheetContainer(destination: destination)
            .environment(session)
            .environment(downloads)
            .environment(\.playsInLocalCover, true)
    }
    #endif
}

/// A title opened from a link (Top Shelf, a shared URL, a notification): a sheet with a Close button. Apple TV opens it
/// inside the app instead.
private struct DeepLinkTitlePresenter: ViewModifier {
    @Environment(SessionStore.self) private var session
    @Environment(DownloadStore.self) private var downloads
    @Environment(DeepLinkStore.self) private var deepLinks

    private var binding: Binding<DeepLinkItem?> {
        Binding(get: { deepLinks.presentedItem }, set: { deepLinks.presentedItem = $0 })
    }

    func body(content: Content) -> some View {
        #if os(tvOS)
        // Apple TV pushes a linked title inside the app, under the dock (see `MainTabView.openLinkedTitle`).
        content
        #else
        content.sheet(item: binding) { item in
            NavigationStack {
                ItemDetailView(itemID: item.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            CloseButton { deepLinks.dismissPresentedItem() }
                        }
                    }
            }
            .environment(session)
            .environment(downloads)
            .environment(\.playsInLocalCover, true)
        }
        #endif
    }
}
