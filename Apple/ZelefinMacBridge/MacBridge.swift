import AppKit

/// AppKit's side of the Mac Catalyst app, loaded from the app's PlugIns folder: Catalyst's split view
/// can't stop its sidebar from collapsing, AppKit's can. The sidebar is the Mac's only navigation, so
/// it stays put: it can't collapse, can't be dragged to another width, and has no sidebar button.
@objc(ZelefinMacBridge)
@MainActor
final class ZelefinMacBridge: NSObject {
    /// Each sidebar's width when it first opened, which SwiftUI sets; it's kept from then on.
    private var lockedWidths: [ObjectIdentifier: CGFloat] = [:]
    /// Asks the app where its controls in the title bar strip (back, filter, search) are, in window
    /// points from the top left.
    @objc var titlebarControls: (@convention(block) () -> [NSValue])?
    /// Writes to the app's own log, the one a user can share from Settings → Log.
    @objc var diagnosticLog: (@convention(block) (NSString) -> Void)?
    /// Asks the app which of its views is under a point, for the same log.
    @objc var describeHit: (@convention(block) (NSValue) -> NSString)?
    /// macOS 27 only answers header clicks handed over the way 1.0.2 did it; earlier releases ignore
    /// those and need the title bar opened instead.
    private let handsClicksOver = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    /// The view a click in a title bar control went to, which gets the rest of that click too.
    private var clickTarget: NSView?
    /// Title bar view classes already changed to let clicks through to those controls.
    private var openedClasses: Set<ObjectIdentifier> = []

    @objc func start() {
        startTitlebarDiagnostics()
        if handsClicksOver { handTitlebarClicksToApp() }
        // Windows update after every event, so a sidebar or toolbar item that turns up late is
        // caught on the next one.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidUpdate(_:)),
            name: NSWindow.didUpdateNotification,
            object: nil
        )
        // Launch has no events yet, so the first few seconds are covered by a timer too.
        let timerEnd = Date().addingTimeInterval(5)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                NSApp.windows.forEach { self?.apply(to: $0) }
            }
            if Date() >= timerEnd { timer.invalidate() }
        }
        // Opening a page shows the sidebar button again without a window event to catch it on, so
        // the toolbar is checked when it gains an item and a few times a second. That only reads a
        // handful of items.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(toolbarWillAddItem(_:)),
            name: NSToolbar.willAddItemNotification,
            object: nil
        )
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                NSApp.windows.forEach { self?.hideSidebarButtons(in: $0) }
            }
        }
    }

    /// The title bar sits over the top strip of the app and takes the clicks there, even on the app's
    /// controls. Its views are changed to miss inside those controls, so AppKit delivers the click to
    /// the app the usual way. Passing the event on by hand didn't work: Catalyst ignored it.
    private func openTitlebar(of window: NSWindow) {
        guard let content = window.contentView, let frame = content.superview else { return }
        for view in frame.subviews where view !== content && String(describing: type(of: view)).contains("Titlebar") {
            letClicksThrough(type(of: view))
        }
    }

    private func letClicksThrough(_ viewClass: NSView.Type) {
        guard openedClasses.insert(ObjectIdentifier(viewClass)).inserted else { return }
        let selector = #selector(NSView.hitTest(_:))
        guard let method = class_getInstanceMethod(viewClass, selector) else { return }
        typealias HitTest = @convention(c) (NSView, Selector, NSPoint) -> NSView?
        let original = unsafeBitCast(method_getImplementation(method), to: HitTest.self)
        let replacement: @convention(block) (NSView, NSPoint) -> NSView? = { [weak self] view, point in
            let passes = MainActor.assumeIsolated { self?.isOverControl(point, in: view) ?? false }
            return passes ? nil : original(view, selector, point)
        }
        class_replaceMethod(viewClass, selector, imp_implementationWithBlock(replacement), method_getTypeEncoding(method))
    }

    /// Whether `point`, in the coordinates of `view`'s superview, is on one of the app's controls.
    private func isOverControl(_ point: NSPoint, in view: NSView) -> Bool {
        guard let content = view.window?.contentView, let superview = view.superview else { return false }
        let local = content.convert(superview.convert(point, to: nil), from: nil)
        let fromTop = CGPoint(x: local.x, y: content.isFlipped ? local.y : content.bounds.height - local.y)
        // Only the top strip can hold the title bar, so other points don't need the app's answer.
        guard fromTop.y < 80, let frames = titlebarControls?() else { return false }
        return frames.contains { $0.rectValue.contains(fromTop) }
    }

    // MARK: Handing clicks over (macOS 27)

    private func handTitlebarClicksToApp() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.route(event) ?? false }
            return handled ? nil : event
        }
    }

    /// True when the click went to the app instead of the title bar.
    private func route(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            guard let target = titlebarControlTarget(for: event) else { return false }
            clickTarget = target
            diagnosticLog?("Click handed to \(type(of: target))" as NSString)
            target.mouseDown(with: event)
            return true
        case .leftMouseDragged:
            guard let target = clickTarget else { return false }
            target.mouseDragged(with: event)
            return true
        case .leftMouseUp:
            guard let target = clickTarget else { return false }
            clickTarget = nil
            target.mouseUp(with: event)
            return true
        default:
            return false
        }
    }

    /// The app's view under a click that lands on one of its controls inside the title bar strip.
    private func titlebarControlTarget(for event: NSEvent) -> NSView? {
        guard let window = event.window, let content = window.contentView, let frame = content.superview else { return nil }
        let local = content.convert(event.locationInWindow, from: nil)
        let fromTop = CGPoint(x: local.x, y: content.isFlipped ? local.y : content.bounds.height - local.y)
        let titlebarHeight = window.frame.height - window.contentLayoutRect.height
        guard fromTop.y <= titlebarHeight,
              (titlebarControls?() ?? []).contains(where: { $0.rectValue.contains(fromTop) }) else { return nil }
        return content.hitTest(frame.convert(event.locationInWindow, from: nil))
    }

    // MARK: Title bar diagnostics
    // Temporary: the header buttons are dead on macOS 27 and there's no machine here to reproduce it.
    // Remove once a user's log has shown what takes the click.

    private func startTitlebarDiagnostics() {
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { self?.reportClick(event) }
            return event
        }
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            if let window = event.window, window.contentView != nil {
                MainActor.assumeIsolated {
                    let point = event.locationInWindow
                    if window.frame.height - point.y < 80 {
                        self?.diagnosticLog?("Release at \(NSStringFromPoint(point)), window movable \(window.isMovable)" as NSString)
                    }
                }
            }
            return event
        }
        // Written once without a click too, in case macOS never hands the app the click at all.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            let done = MainActor.assumeIsolated {
                let shown = NSApp.windows.filter { $0.frame.width > 300 }
                guard self?.diagnosticLog != nil, !shown.isEmpty else { return false }
                shown.forEach { self?.reportHierarchy(of: $0) }
                return true
            }
            if done { timer.invalidate() }
        }
    }

    private func reportHierarchy(of window: NSWindow) {
        guard let content = window.contentView, let frame = content.superview else { return }
        var lines = [
            "Window \(type(of: window)) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString), "
                + "size \(NSStringFromSize(window.frame.size)), full screen \(window.styleMask.contains(.fullScreen)), "
                + "movable \(window.isMovable), by background \(window.isMovableByWindowBackground), "
                + "toolbar \(window.toolbar != nil)",
            "Frame \(type(of: frame))"
        ]
        func walk(_ view: NSView, depth: Int) {
            let note = view === content ? " (content)" : ""
            lines.append(String(repeating: "  ", count: depth) + "\(type(of: view)) \(NSStringFromRect(view.frame)) hidden \(view.isHidden)\(note)")
            guard view !== content, depth < 4 else { return }
            view.subviews.forEach { walk($0, depth: depth + 1) }
        }
        frame.subviews.forEach { walk($0, depth: 1) }
        diagnosticLog?(lines.joined(separator: "\n") as NSString)
    }

    private func reportClick(_ event: NSEvent) {
        guard let window = event.window, let content = window.contentView, let frame = content.superview else { return }
        let local = content.convert(event.locationInWindow, from: nil)
        let fromTop = CGPoint(x: local.x, y: content.isFlipped ? local.y : content.bounds.height - local.y)
        guard fromTop.y < 80 else { return }
        let controls = (titlebarControls?() ?? []).map(\.rectValue)
        var chain: [String] = []
        var view = frame.hitTest(event.locationInWindow)
        while let current = view {
            chain.append(String(describing: type(of: current)))
            view = current === content ? nil : current.superview
        }
        diagnosticLog?("""
        Click at \(NSStringFromPoint(fromTop)), on a control: \(controls.contains { $0.contains(fromTop) })
        Controls: \(controls.map { NSStringFromRect($0) }.joined(separator: " "))
        Received by: \(chain.isEmpty ? "nothing" : chain.joined(separator: " < "))
        App view: \(describeHit?(NSValue(point: fromTop)) ?? "unknown")
        Window movable: \(window.isMovable)
        """ as NSString)
    }

    @objc private func toolbarWillAddItem(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            NSApp.windows.forEach { self?.hideSidebarButtons(in: $0) }
        }
    }

    @objc private func windowDidUpdate(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        apply(to: window)
    }

    private func apply(to window: NSWindow) {
        if !handsClicksOver { openTitlebar(of: window) }
        lockSidebars(in: window)
        hideSidebarButtons(in: window)
        fitFullScreenToolbar(in: window)
    }

    /// In full screen AppKit keeps the toolbar showing in a band of its own above the app, which
    /// pushes the app down. The toolbar holds only the hidden sidebar button, so full screen drops it
    /// and the app runs to the top of the screen; it's back once the window leaves full screen.
    private func fitFullScreenToolbar(in window: NSWindow) {
        guard let toolbar = window.toolbar else { return }
        let shows = !window.styleMask.contains(.fullScreen)
        if toolbar.isVisible != shows { toolbar.isVisible = shows }
    }

    private func lockSidebars(in window: NSWindow) {
        guard let content = window.contentView else { return }
        for splitView in splitViews(in: content) {
            guard let controller = splitView.delegate as? NSSplitViewController,
                  let sidebar = controller.splitViewItems.first(where: { $0.behavior == .sidebar }),
                  !sidebar.isCollapsed else { continue }
            let key = ObjectIdentifier(sidebar)
            let width = lockedWidths[key] ?? sidebar.viewController.view.frame.width
            guard width > 100 else { continue }
            lockedWidths[key] = width
            if sidebar.canCollapse { sidebar.canCollapse = false }
            if sidebar.minimumThickness != width { sidebar.minimumThickness = width }
            if sidebar.maximumThickness != width { sidebar.maximumThickness = width }
        }
    }

    private func hideSidebarButtons(in window: NSWindow) {
        guard let toolbar = window.toolbar else { return }
        for item in toolbar.items where isSidebarButton(item) && !item.isHidden {
            item.isHidden = true
        }
    }

    private func isSidebarButton(_ item: NSToolbarItem) -> Bool {
        item.itemIdentifier == .toggleSidebar
            || item.action == #selector(NSSplitViewController.toggleSidebar(_:))
            || item.itemIdentifier.rawValue.localizedCaseInsensitiveContains("togglesidebar")
    }

    private func splitViews(in view: NSView) -> [NSSplitView] {
        var found: [NSSplitView] = []
        if let split = view as? NSSplitView { found.append(split) }
        for subview in view.subviews {
            found += splitViews(in: subview)
        }
        return found
    }
}
