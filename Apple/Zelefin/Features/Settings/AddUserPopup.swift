import SwiftUI
import UIKit

/// The Add User pop-up. iPhone and iPad use the system's own alert. Mac and Apple TV draw those cramped, so they get
/// `AddUserPanel`: a Liquid Glass panel with the system's glass buttons. Presented with UIKit so it opens the same way from the avatar menu and from inside
/// the Settings sheet.
@MainActor
@Observable
final class AddUserPopup {
    static let shared = AddUserPopup()

    /// First-run setup waits for this: its cover cannot be presented while a pop-up is up.
    private(set) var isUp = false
    @ObservationIgnored private var session: SessionStore?
    @ObservationIgnored private var offersQuickConnect = false
    @ObservationIgnored private var work: Task<Void, Never>?

    static func present(_ session: SessionStore) {
        guard !shared.isUp else { return }
        shared.isUp = true
        shared.session = session
        #if os(tvOS) || targetEnvironment(macCatalyst)
        shared.presentPanel(session)
        #else
        Task { @MainActor in
            shared.offersQuickConnect = await quickConnectOffered(session)
            // Let the menu that asked for this finish closing first.
            try? await Task.sleep(for: .milliseconds(350))
            shared.showPassword()
        }
        #endif
    }

    #if os(tvOS) || targetEnvironment(macCatalyst)
    @ObservationIgnored private weak var panel: UIViewController?

    private func presentPanel(_ session: SessionStore) {
        Task { @MainActor in
            // Let the menu that asked for this finish closing first.
            try? await Task.sleep(for: .milliseconds(350))
            guard let presenter = ProfilePresentation.topViewController() else { return finish() }
            let host = AddUserHost(rootView: AnyView(
                AddUserPanel()
                    .environment(session)
                    .preferredColorScheme(.dark)
                    .zelefinAccentTint()
            ))
            host.modalPresentationStyle = .overFullScreen
            host.modalTransitionStyle = .crossDissolve
            host.view.backgroundColor = .clear
            panel = host
            presenter.present(host, animated: true)
        }
    }

    func closePanel() {
        work?.cancel()
        panel?.dismiss(animated: true)
    }

    fileprivate func panelClosed() {
        work?.cancel()
        finish()
    }

    /// The panel's attempt in progress, so closing it (Apple TV's Menu button included) stops it.
    func run(_ operation: @escaping @MainActor () async -> Void) {
        work?.cancel()
        work = Task { await operation() }
    }

    func stopAttempt() {
        work?.cancel()
    }
    #endif

    /// A slow server must not hold the pop-up back. Unanswered counts as offered, and choosing it then explains
    /// why it did not work.
    private static func quickConnectOffered(_ session: SessionStore) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await session.canAddUserWithQuickConnect() }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return !Task.isCancelled
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    private var title: String {
        session?.isSiloServer == true
            ? AppLanguage.string("settings.add_account", default: "Add Account")
            : AppLanguage.string("settings.add_user", default: "Add User")
    }

    private var serverLabel: String {
        session?.session?.displayServer ?? session?.serverName ?? "Jellyfin"
    }

    private var cancelTitle: String {
        AppLanguage.string("common.cancel", default: "Cancel")
    }

    private func showPassword(username: String = "", error: String? = nil) {
        guard let session else { return finish() }
        let hint = session.isSiloServer ? "Sign in as username#profile to add another household profile." : serverLabel
        let alert = UIAlertController(title: title, message: error ?? hint, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = session.isSiloServer ? "username#profile" : AppLanguage.string("connect.username", default: "Username")
            field.text = username
            field.textContentType = .username
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addTextField { field in
            field.placeholder = AppLanguage.string("connect.password", default: "Password")
            field.textContentType = .password
            field.isSecureTextEntry = true
        }
        let add = UIAlertAction(title: title, style: .default) { [weak alert] _ in
            let fields = alert?.textFields ?? []
            self.signIn(username: fields.first?.text ?? "", password: fields.last?.text ?? "")
        }
        alert.addAction(add)
        alert.preferredAction = add
        if offersQuickConnect {
            alert.addAction(UIAlertAction(title: "Use Quick Connect Code", style: .default) { _ in self.showCode() })
        }
        alert.addAction(UIAlertAction(title: cancelTitle, style: .cancel) { _ in self.finish() })
        show(alert)
    }

    private func signIn(username: String, password: String) {
        guard let session else { return finish() }
        let progress = UIAlertController(title: title, message: "Signing in…", preferredStyle: .alert)
        progress.addAction(UIAlertAction(title: cancelTitle, style: .cancel) { _ in
            self.work?.cancel()
            self.finish()
        })
        show(progress)
        work = Task {
            do {
                try await session.addUserOnCurrentServer(username: username, password: password)
                guard !Task.isCancelled else { return }
                await dismiss(progress)
                succeeded()
            } catch {
                guard !Task.isCancelled else { return }
                await dismiss(progress)
                showPassword(username: username, error: error.localizedDescription)
            }
        }
    }

    private func showCode() {
        guard let session else { return finish() }
        let app = session.isEveyServer ? "Evey" : session.isEmbyServer ? "Emby" : "Jellyfin"
        let alert = UIAlertController(title: "Quick Connect", message: "Getting a code…", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Use Password Instead", style: .default) { _ in
            self.work?.cancel()
            self.showPassword()
        })
        alert.addAction(UIAlertAction(title: cancelTitle, style: .cancel) { _ in
            self.work?.cancel()
            self.finish()
        })
        show(alert)
        work = Task {
            do {
                try await session.addUserUsingQuickConnect { [weak alert] code in
                    alert?.title = code
                    alert?.message = "Have the new user open \(app) where they are already signed in and enter this code under Quick Connect."
                }
                guard !Task.isCancelled else { return }
                await dismiss(alert)
                succeeded()
            } catch {
                guard !Task.isCancelled else { return }
                await dismiss(alert)
                showPassword(error: error.localizedDescription)
            }
        }
    }

    private func show(_ alert: UIAlertController) {
        guard let presenter = ProfilePresentation.topViewController() else { return finish() }
        presenter.present(alert, animated: true)
    }

    private func dismiss(_ alert: UIAlertController) async {
        guard alert.presentingViewController != nil else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            alert.dismiss(animated: true) { continuation.resume() }
        }
    }

    private func succeeded() {
        // The Settings sheet underneath belongs to the previous user.
        ProfilePresentation.dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            finish()
        }
    }

    private func finish() {
        work = nil
        session = nil
        isUp = false
    }
}

#if os(tvOS) || targetEnvironment(macCatalyst)
private final class AddUserHost: UIHostingController<AnyView> {
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { AddUserPopup.shared.panelClosed() }
    }
}

struct AddUserPanel: View {
    @Environment(SessionStore.self) private var session
    @State private var username = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?
    @State private var offersQuickConnect = false
    @State private var showsCode = false
    @State private var code: String?
    @FocusState private var focused: Field?

    private enum Field { case username, password }

    #if os(tvOS)
    private static let width: CGFloat = 820
    private static let padding: CGFloat = 56
    private static let spacing: CGFloat = 28
    #else
    // The Mac build draws at 77% of these.
    private static let width: CGFloat = 540
    private static let padding: CGFloat = 40
    private static let spacing: CGFloat = 22
    #endif

    var body: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: Self.spacing) {
                header
                if showsCode {
                    codeContent
                } else {
                    passwordContent
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                buttons
            }
            .padding(Self.padding)
            .frame(width: Self.width)
            .modifier(AddUserGlass())
        }
        .onAppear { focused = .username }
        .task { offersQuickConnect = await session.canAddUserWithQuickConnect() }
        .accessibilityAddTraits(.isModal)
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: showsCode ? "link" : "person.badge.plus")
                .font(.largeTitle)
                .foregroundStyle(.tint)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(showsCode ? "Quick Connect" : title)
            #if os(tvOS)
                .font(.title2.weight(.bold))
            #else
                .font(.title.weight(.bold))
            #endif
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var passwordContent: some View {
        let name = TextField(session.isSiloServer ? "username#profile" : AppLanguage.string("connect.username", default: "Username"), text: $username)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focused, equals: .username)
            .onSubmit { focused = .password }
        let secret = SecureField(AppLanguage.string("connect.password", default: "Password"), text: $password)
            .textContentType(.password)
            .focused($focused, equals: .password)
            .onSubmit { add() }
        #if os(tvOS)
        VStack(spacing: 20) {
            name
            secret
        }
        #else
        VStack(spacing: 0) {
            name.textFieldStyle(.plain).padding(.horizontal, 14).frame(height: 52)
            Divider().padding(.leading, 14)
            secret.textFieldStyle(.plain).padding(.horizontal, 14).frame(height: 52)
        }
        .font(.title3)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.12)))
        #endif
    }

    @ViewBuilder
    private var codeContent: some View {
        if let code {
            Text(code)
                .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                .tracking(6)
                .accessibilityLabel(String(format: AppLanguage.string("connect.qc_code_a11y", default: "Quick Connect code %@"), code))
        } else {
            SkeletonBlock(width: 180, height: 34)
        }
    }

    private var buttons: some View {
        VStack(spacing: Self.spacing * 0.6) {
            if showsCode {
                button("Use Password Instead") {
                    AddUserPopup.shared.stopAttempt()
                    showsCode = false
                }
            } else {
                button(isConnecting ? "Signing In…" : title, prominent: true) { add() }
                    .disabled(!canSubmit)
                    .keyboardShortcutDefault()
                if offersQuickConnect {
                    button("Use Quick Connect Code") { quickConnect() }
                        .disabled(isConnecting)
                }
            }
            button(AppLanguage.string("common.cancel", default: "Cancel")) { AddUserPopup.shared.closePanel() }
                .keyboardShortcutCancel()
        }
    }

    private func button(_ label: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                #if os(tvOS)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                #else
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                // The pale glass would otherwise get a black label.
                .foregroundStyle(.white)
                #endif
        }
        .modifier(AddUserButtonStyle(prominent: prominent))
    }

    private var title: String {
        session.isSiloServer
            ? AppLanguage.string("settings.add_account", default: "Add Account")
            : AppLanguage.string("settings.add_user", default: "Add User")
    }

    private var subtitle: String {
        if showsCode {
            let app = session.isEveyServer ? "Evey" : session.isEmbyServer ? "Emby" : "Jellyfin"
            return "Have the new user open \(app) where they are already signed in and enter this code under Quick Connect."
        }
        if session.isSiloServer { return "Sign in as username#profile to add another household profile." }
        return session.session?.displayServer ?? session.serverName ?? "Jellyfin"
    }

    private var canSubmit: Bool {
        !isConnecting && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func add() {
        guard canSubmit else { return }
        isConnecting = true
        errorMessage = nil
        AddUserPopup.shared.run {
            defer { isConnecting = false }
            do {
                try await session.addUserOnCurrentServer(username: username, password: password)
                guard !Task.isCancelled else { return }
                finished()
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func quickConnect() {
        errorMessage = nil
        code = nil
        showsCode = true
        AddUserPopup.shared.run {
            do {
                try await session.addUserUsingQuickConnect { code = $0 }
                guard !Task.isCancelled else { return }
                finished()
            } catch {
                guard !Task.isCancelled else { return }
                showsCode = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func finished() {
        // The Settings sheet underneath belongs to the previous user.
        ProfilePresentation.dismiss()
        AddUserPopup.shared.closePanel()
    }
}

private struct AddUserGlass: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)

    func body(content: Content) -> some View {
        if #available(iOS 26, tvOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}

private struct AddUserButtonStyle: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, tvOS 26, *) {
            if prominent {
                content.buttonStyle(.glassProminent).controlSize(.large)
            } else {
                #if os(tvOS)
                // White labels: the accent reads poorly on unfocused glass there.
                content.buttonStyle(.glass).controlSize(.large).tint(.white)
                #else
                // The Mac fills glass buttons with the accent, which would make all three look like the main one.
                content.buttonStyle(.glass).controlSize(.large).tint(Color.white.opacity(0.14))
                #endif
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent).controlSize(.large)
        } else {
            content.buttonStyle(.bordered).controlSize(.large)
        }
    }
}

private extension View {
    @ViewBuilder
    func keyboardShortcutDefault() -> some View {
        #if os(tvOS)
        self
        #else
        keyboardShortcut(.defaultAction)
        #endif
    }

    @ViewBuilder
    func keyboardShortcutCancel() -> some View {
        #if os(tvOS)
        self
        #else
        keyboardShortcut(.cancelAction)
        #endif
    }
}
#endif
