import SwiftUI
import UIKit

#if !os(tvOS)
enum InterfaceOrientationLock {
    @MainActor
    private static var allowsLandscapeOnPhone = false

    @MainActor
    static var mask: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom != .phone {
            return .all
        }
        return allowsLandscapeOnPhone ? .allButUpsideDown : .portrait
    }

    /// Playback opens in landscape; turning the phone back to portrait still works while it plays.
    @MainActor
    static func setPhoneLandscapeAllowed(_ allowed: Bool) {
        allowsLandscapeOnPhone = allowed
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }
        // UIKit caches each controller's supported orientations. Without this the new mask waits for
        // some later re-query, so turning the phone did nothing until something else forced one.
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
        // No error handler: UIKit calls it off the main thread, and a closure written here is
        // main-actor isolated, so Swift 6 traps when it runs.
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: allowed ? playbackOrientation : .portrait))
    }

    /// The landscape side the phone is already tilted to. Device and interface orientations are
    /// mirrored: a phone turned left shows the interface rotated right.
    @MainActor
    private static var playbackOrientation: UIInterfaceOrientationMask {
        UIDevice.current.orientation == .landscapeRight ? .landscapeLeft : .landscapeRight
    }
}
#endif

#if targetEnvironment(macCatalyst)
/// Loads `ZelefinMacBridge.bundle` (AppKit) from the app's PlugIns folder. Catalyst's split view can't
/// stop the sidebar from collapsing or resizing; AppKit's can.
enum MacBridge {
    @MainActor private static var bridge: NSObject?

    @MainActor
    static func start() {
        guard bridge == nil,
              let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("ZelefinMacBridge.bundle"),
              let bundle = Bundle(url: url), bundle.load(),
              let type = bundle.principalClass as? NSObject.Type else { return }
        let instance = type.init()
        instance.perform(NSSelectorFromString("start"))
        let frames: @convention(block) () -> [NSValue] = {
            MainActor.assumeIsolated { titlebarControlFrames() }.map { NSValue(cgRect: $0) }
        }
        instance.setValue(frames, forKey: "titlebarControls")
        let log: @convention(block) (NSString) -> Void = { ZelefinLog.info("Titlebar", $0 as String) }
        instance.setValue(log, forKey: "diagnosticLog")
        let hit: @convention(block) (NSValue) -> NSString = { value in
            let point = value.cgPointValue
            return MainActor.assumeIsolated { describeView(at: point) } as NSString
        }
        instance.setValue(hit, forKey: "describeHit")
        bridge = instance
    }

    /// The view UIKit would hand a click at `point` to, and the views around it. Temporary, for the
    /// header buttons that are dead on macOS 27.
    @MainActor
    private static func describeView(at point: CGPoint) -> String {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) else { return "no key window" }
        var view = window.hitTest(point, with: nil)
        var chain: [String] = []
        while let current = view, chain.count < 8 {
            chain.append("\(type(of: current)) \(NSCoder.string(for: current.convert(current.bounds, to: nil)))")
            view = current.superview
        }
        return chain.isEmpty ? "nothing" : chain.joined(separator: " < ")
    }

    /// Marks behind the controls drawn in the window's title bar strip.
    @MainActor private static let titlebarMarks = NSHashTable<UIView>.weakObjects()

    @MainActor
    static func addTitlebarMark(_ view: UIView) {
        titlebarMarks.add(view)
    }

    /// Where those controls are right now, in window points. Read at the moment of a click: a saved
    /// frame went stale when a page was still sliding in as it was measured, or when you came back to
    /// a page. A page that's covered isn't in the window, so it isn't listed.
    @MainActor
    private static func titlebarControlFrames() -> [CGRect] {
        titlebarMarks.allObjects
            .filter { $0.window != nil && !$0.bounds.isEmpty }
            .map { $0.convert($0.bounds, to: nil) }
    }
}

/// An empty view the size of the control it sits behind.
private struct MacTitlebarMark: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        MacBridge.addTitlebarMark(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

extension View {
    /// Lets clicks reach a control drawn level with the close, minimize, and zoom buttons, where the
    /// title bar otherwise takes them for dragging the window.
    func macTitlebarControl() -> some View {
        background(MacTitlebarMark())
    }
}

/// Apple Music's window on the Mac: no title bar, so the sidebar runs to the top and holds the
/// close, minimize and zoom buttons.
enum MacWindowChrome {
    @MainActor
    static func apply() {
        MacFullScreenSidebar.install()
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            guard let titlebar = scene.titlebar else { continue }
            titlebar.titleVisibility = .hidden
            titlebar.toolbar = nil
        }
    }
}

/// UIKit floats the Mac sidebar 8 pt in from the window's edges, but in full screen it starts below
/// the hidden title bar instead, 32 pt down, so there's more room above it than below. A watcher inside
/// the sidebar moves it back up each time the split view lays it out in full screen.
@MainActor
enum MacFullScreenSidebar {
    static func install(attempts: Int = 20) {
        var installed = false
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                guard let column = sidebarColumn(in: window) else { continue }
                installed = true
                guard !column.subviews.contains(where: { $0 is SidebarLayoutWatcher }) else { continue }
                let watcher = SidebarLayoutWatcher(frame: column.bounds)
                watcher.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                watcher.column = column
                column.addSubview(watcher)
                fit(column)
            }
        }
        // The split view is built a moment after the window appears.
        guard !installed, attempts > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { install(attempts: attempts - 1) }
    }

    /// The view the split view places for the sidebar: the sidebar's ancestor just inside the
    /// container that spans the whole split view.
    private static func sidebarColumn(in window: UIWindow) -> UIView? {
        guard let split = splitController(in: window.rootViewController),
              var view = split.viewControllers.first?.viewIfLoaded else { return nil }
        while let parent = view.superview, parent !== split.view, parent.bounds.size != split.view.bounds.size {
            view = parent
        }
        return view.superview == nil ? nil : view
    }

    private static func splitController(in controller: UIViewController?) -> UISplitViewController? {
        guard let controller else { return nil }
        if let split = controller as? UISplitViewController { return split }
        for child in controller.children {
            if let split = splitController(in: child) { return split }
        }
        return nil
    }

    static func fit(_ column: UIView) {
        guard let window = column.window, let screen = window.windowScene?.screen,
              window.bounds.size == screen.bounds.size else { return }
        let inset = column.frame.minX
        guard inset > 0, column.frame.minY > inset else { return }
        column.frame = CGRect(x: inset, y: inset, width: column.frame.width, height: column.frame.maxY - inset)
    }
}

/// Sits inside the sidebar and resizes with it, so it hears each new layout the split view gives it.
private final class SidebarLayoutWatcher: UIView {
    weak var column: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let column { MacFullScreenSidebar.fit(column) }
    }
}
#endif

#if !targetEnvironment(macCatalyst)
extension View {
    /// Only the Mac has a title bar to get through.
    func macTitlebarControl() -> some View { self }
}
#endif

@MainActor
final class ZelefinAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        LibraryAlertCenter.shared.prepare()
        CastManager.shared.start()
        #if targetEnvironment(macCatalyst)
        MacBridge.start()
        #endif
        return true
    }

    #if !os(tvOS)
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        InterfaceOrientationLock.mask
    }
    #endif

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushNotificationCenter.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        ZelefinLog.info("Push", "Apple gave no push token: \(error.localizedDescription)")
    }

    /// iOS relaunched or resumed the app to hand back a background download. Reconnect to the
    /// session and hold the completion handler until its queued events have been delivered.
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == BackgroundDownloadService.sessionIdentifier else {
            completionHandler()
            return
        }
        BackgroundDownloadService.shared.setBackgroundCompletionHandler(completionHandler)
        // Reconnect so queued events can arrive. Completions stay buffered until DownloadStore
        // attaches its handlers and flushes (flushBuffers keeps them if no handler yet).
        BackgroundDownloadService.shared.attachAndFlush()
    }
}

@main
struct ZelefinApp: App {
    @UIApplicationDelegateAdaptor(ZelefinAppDelegate.self) private var appDelegate
    @State private var session = SessionStore()
    @State private var downloads = DownloadStore()
    @State private var deepLinks = DeepLinkStore()
    @State private var sharePlay = SharePlayManager()
    @AppStorage(AppLanguage.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue

    init() {
        #if targetEnvironment(macCatalyst) && DEBUG
        // Xcode injects its view debugger into the app. A GPU driver that compiles shaders in a
        // helper process (AMDRadeonRDNA4) hands the helper the same setting, and the helper can't
        // load that library, so it dies and nothing gets compiled. This app already has it loaded.
        unsetenv("DYLD_INSERT_LIBRARIES")
        #endif
        PlaybackPreferences.moveEveryoneToMPVOnce()
        HomeArtworkBackdropPreferences.applyDefaults()
        AccentPreferences.moveOldDefaultToMidnight()
    }

    private var appLanguage: AppLanguage {
        AppLanguage.stored(from: appLanguageRaw)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onChange(of: session.session?.userID, initial: true) { _, userID in
                    AccentPreferences.activate(userID: userID)
                }
                .background(Color.zelefinPage)
                .appLanguage(appLanguage)
                .environment(session)
                .environment(\.libraryArtworkRevision, session.artworkRevision)
                .environment(downloads)
                .environment(deepLinks)
                .environment(sharePlay)
                .task { [session, downloads, sharePlay] in
                    downloads.chosenVersion = { session.launchOptions(for: $0).mediaSourceID }
                    downloads.libraryProvider = { session.library }
                    downloads.clientProvider = { session.client }
                    // Same Jellyfin/Emby host — not per-user accountID — so friends on the
                    // same server can SharePlay (and so a solo start doesn't false-reject).
                    sharePlay.currentServerId = {
                        guard let url = session.session?.serverURL else { return "" }
                        return SharePlayManager.serverIdentity(from: url)
                    }
                    sharePlay.openItem = { id in
                        Task { @MainActor in
                            if let item = try? await session.library?.item(id: id) {
                                session.presentPlayer(item)
                            }
                        }
                    }
                    await sharePlay.observeSessions()
                }
                .alert(
                    "SharePlay",
                    isPresented: Binding(
                        get: { sharePlay.notice != nil },
                        set: { if !$0 { sharePlay.notice = nil } }
                    )
                ) {
                    Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) { sharePlay.notice = nil }
                } message: {
                    Text(sharePlay.notice ?? "")
                }
                #if targetEnvironment(macCatalyst)
                .onAppear(perform: MacWindowChrome.apply)
                .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in
                    MacWindowChrome.apply()
                }
                #endif
        }
    }
}
