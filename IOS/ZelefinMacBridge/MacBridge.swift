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
    /// Title bar view classes already changed to let clicks through to those controls.
    private var openedClasses: Set<ObjectIdentifier> = []

    @objc func start() {
        // Windows update after every event, so a sidebar or toolbar item that turns up late is
        // caught on the next one.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidUpdate(_:)),
            name: NSWindow.didUpdateNotification,
            object: nil
        )
        // Launch has no events yet, so the first few seconds are covered by a timer too.
        var remaining = 25
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                NSApp.windows.forEach { self?.apply(to: $0) }
            }
            remaining -= 1
            if remaining <= 0 { timer.invalidate() }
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
        openTitlebar(of: window)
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
