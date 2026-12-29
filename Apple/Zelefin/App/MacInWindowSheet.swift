#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

/// On macOS 27, Catalyst can't drag-reorder a list shown in a sheet, which it hosts in a window of its
/// own: the row snaps back (FB24200602). The same list works inside the app's main window, so Settings
/// opens there as a panel that looks like the sheet.
enum MacInWindowSheet {
    static var isNeeded: Bool {
        #if DEBUG
        // Launch with `-ZelefinInWindowSettings YES` to try it on an earlier macOS.
        if UserDefaults.standard.bool(forKey: "ZelefinInWindowSettings") { return true }
        #endif
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }
}

/// Presents `makeContent` over the window it sits in while `destination` is set.
struct MacInWindowSheetAnchor: UIViewRepresentable {
    var destination: ProfileSheet?
    var makeContent: (ProfileSheet) -> AnyView
    var onClosed: (ProfileSheet) -> Void

    func makeCoordinator() -> MacInWindowSheetPresenter { MacInWindowSheetPresenter() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        context.coordinator.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.makeContent = makeContent
        context.coordinator.onClosed = onClosed
        context.coordinator.show(destination)
    }

    static func dismantleUIView(_ view: UIView, coordinator: MacInWindowSheetPresenter) {
        coordinator.onClosed = nil
        coordinator.show(nil)
        coordinator.apply()
    }
}

/// A UIKit modal, so alerts and the Add User pop-up still find the panel through
/// `presentedViewController` and open over it.
@MainActor
final class MacInWindowSheetPresenter: NSObject, UIViewControllerTransitioningDelegate {
    weak var anchor: UIView?
    var makeContent: ((ProfileSheet) -> AnyView)?
    var onClosed: ((ProfileSheet) -> Void)?

    private var wanted: ProfileSheet?
    private var shown: (destination: ProfileSheet, host: MacInWindowSheetHost)?
    private var isTransitioning = false
    private var retries = 0

    func show(_ destination: ProfileSheet?) {
        guard destination != wanted else { return }
        wanted = destination
        retries = 0
        // Not in the middle of SwiftUI's update.
        DispatchQueue.main.async { self.apply() }
    }

    fileprivate func apply() {
        guard !isTransitioning, shown?.destination != wanted else { return }
        if let shown { return close(shown.host) }
        guard let wanted, let makeContent else { return }

        guard let root = anchor?.window?.rootViewController, root.presentedViewController == nil else {
            // Another sheet may still be closing.
            guard retries < 20 else {
                self.wanted = nil
                onClosed?(wanted)
                return
            }
            retries += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.apply() }
            return
        }

        let host = MacInWindowSheetHost(rootView: AnyView(MacInWindowSheetRoot(content: makeContent(wanted))))
        host.modalPresentationStyle = .custom
        host.transitioningDelegate = self
        host.overrideUserInterfaceStyle = .dark
        host.onEscape = { [weak self] in
            guard let self, !self.isTransitioning else { return }
            self.wanted = nil
            self.onClosed?(wanted)
            self.apply()
        }
        host.onGone = { [weak self, weak host] in
            // Something else dismissed it, such as UIKit tearing down the stack.
            guard let self, let current = self.shown, current.host === host else { return }
            self.shown = nil
            if self.wanted == current.destination {
                self.wanted = nil
                self.onClosed?(current.destination)
            }
            self.apply()
        }
        shown = (wanted, host)
        isTransitioning = true
        root.present(host, animated: true) { [weak self, weak root, weak host] in
            guard let self else { return }
            ZelefinLog.info("Settings", "Opened in the main window: \(host?.view.window === root?.view.window)")
            self.isTransitioning = false
            self.apply()
        }
        if root.presentedViewController !== host {
            shown = nil
            isTransitioning = false
            self.wanted = nil
            onClosed?(wanted)
        }
    }

    private func close(_ host: MacInWindowSheetHost) {
        shown = nil
        guard let presenter = host.presentingViewController else { return apply() }
        if host.isBeingDismissed || host.presentedViewController?.isBeingDismissed == true {
            // Add User closes its own pop-up in the same breath; a second dismissal now is dropped.
            isTransitioning = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.isTransitioning = false
                self.close(host)
            }
            return
        }
        isTransitioning = true
        // From the presenter, so anything opened over the panel goes with it.
        presenter.dismiss(animated: true) { [weak self] in
            self?.isTransitioning = false
            self?.apply()
        }
    }

    func presentationController(
        forPresented presented: UIViewController,
        presenting: UIViewController?,
        source: UIViewController
    ) -> UIPresentationController? {
        MacInWindowSheetPresentation(presentedViewController: presented, presenting: presenting)
    }

    func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        MacInWindowSheetFade(appearing: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        MacInWindowSheetFade(appearing: false)
    }
}

/// Puts back what the app's root hands a native sheet.
private struct MacInWindowSheetRoot: View {
    var content: AnyView
    @AppStorage(AppLanguage.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue

    var body: some View {
        content
            .appLanguage(AppLanguage.stored(from: appLanguageRaw))
            .preferredColorScheme(.dark)
            .zelefinAccentTint()
    }
}

private final class MacInWindowSheetHost: UIHostingController<AnyView> {
    var onEscape: (() -> Void)?
    var onGone: (() -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escapePressed))
        return (super.keyCommands ?? []) + [escape]
    }

    @objc private func escapePressed() {
        guard presentedViewController == nil else { return }
        onEscape?()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !isFirstResponder, presentedViewController == nil { becomeFirstResponder() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { onGone?() }
    }
}

/// A centered, rounded panel over a dimmed window.
private final class MacInWindowSheetPresentation: UIPresentationController {
    private static let preferredSize = CGSize(width: 520, height: 560)
    /// Keeps the panel's toolbar clear of the title bar strip, which takes clicks for the window.
    private static let margin: CGFloat = 60
    private let dimming = UIView()

    override var frameOfPresentedViewInContainerView: CGRect {
        guard let bounds = containerView?.bounds else { return .zero }
        let width = max(0, min(Self.preferredSize.width, bounds.width - 40))
        let height = max(0, min(Self.preferredSize.height, bounds.height - Self.margin * 2))
        return CGRect(
            x: ((bounds.width - width) / 2).rounded(),
            y: ((bounds.height - height) / 2).rounded(),
            width: width,
            height: height
        )
    }

    override func presentationTransitionWillBegin() {
        guard let containerView, let panel = presentedView else { return }
        dimming.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        dimming.frame = containerView.bounds
        dimming.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimming.alpha = 0
        containerView.insertSubview(dimming, at: 0)
        panel.frame = frameOfPresentedViewInContainerView
        panel.layer.cornerRadius = 24
        panel.layer.cornerCurve = .continuous
        panel.layer.masksToBounds = true
        panel.layer.borderWidth = 1
        panel.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        animateDimming(to: 1)
    }

    override func presentationTransitionDidEnd(_ completed: Bool) {
        if completed { dimming.alpha = 1 } else { dimming.removeFromSuperview() }
    }

    override func dismissalTransitionWillBegin() {
        animateDimming(to: 0)
    }

    override func dismissalTransitionDidEnd(_ completed: Bool) {
        if completed { dimming.removeFromSuperview() } else { dimming.alpha = 1 }
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        guard let containerView else { return }
        dimming.frame = containerView.bounds
        presentedView?.frame = frameOfPresentedViewInContainerView
    }

    private func animateDimming(to alpha: CGFloat) {
        guard let coordinator = presentedViewController.transitionCoordinator else {
            dimming.alpha = alpha
            return
        }
        coordinator.animate(alongsideTransition: { _ in self.dimming.alpha = alpha })
    }
}

@MainActor
private final class MacInWindowSheetFade: NSObject, UIViewControllerAnimatedTransitioning {
    private let appearing: Bool

    init(appearing: Bool) {
        self.appearing = appearing
    }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 0.18 }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let key: UITransitionContextViewKey = appearing ? .to : .from
        guard let panel = context.view(forKey: key) else {
            context.completeTransition(!context.transitionWasCancelled)
            return
        }
        if appearing {
            context.containerView.addSubview(panel)
            panel.alpha = 0
        }
        let appearing = appearing
        UIView.animate(withDuration: transitionDuration(using: context)) {
            panel.alpha = appearing ? 1 : 0
        } completion: { _ in
            if !appearing { panel.removeFromSuperview() }
            panel.alpha = 1
            context.completeTransition(!context.transitionWasCancelled)
        }
    }
}
#endif
