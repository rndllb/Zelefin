import SwiftUI

/// Sign in to subtitle sources, and manage what's saved on this device.
struct OpenSubtitlesAccountView: View {
    @State private var userName = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var signedInAs: String?
    @State private var saved: [DeviceSubtitleStore.Entry] = []
    @State private var status: String?
    @State private var failed = false
    @State private var isWorking = false
    @State private var subDLKey = ""
    @State private var subSourceKey = ""
    @State private var subDLSaved = false
    @State private var subSourceSaved = false
    @State private var subvaultOn = true

    private var account: OpenSubtitlesAPI { OpenSubtitlesAPI() }

    var body: some View {
        List {
            if let status {
                Section {
                    SettingsStatusText(text: status, isError: failed)
                }
                .zelefinRowBackground()
            }
            if let signedInAs {
                Section {
                    SettingsStackedRow(title: "Signed In", subtitle: signedInAs)
                    Button("Sign Out of OpenSubtitles", role: .destructive) {
                        Task { await signOut() }
                    }
                    .disabled(isWorking)
                } header: {
                    Text("OpenSubtitles")
                }
                .zelefinRowBackground()
            } else {
                Section {
                    ZelefinSettingsTextField("OpenSubtitles Username", text: $userName)
                    ZelefinSettingsTextField("OpenSubtitles Password", text: $password, secure: true)
                    if OpenSubtitlesAPI.bundledKey == nil {
                        ZelefinSettingsTextField("OpenSubtitles API Key", text: $apiKey, secure: true)
                    }
                    Button("Sign In to OpenSubtitles") {
                        Task { await signIn() }
                    }
                    .disabled(isWorking || userName.isEmpty || password.isEmpty || (account.apiKey == nil && apiKey.isEmpty))
                } header: {
                    Text("OpenSubtitles")
                } footer: {
                    Text(openSubtitlesFooter)
                }
                .zelefinRowBackground()
            }
            keySection(
                title: "SubDL",
                key: $subDLKey,
                saved: subDLSaved,
                footer: "A free key from your SubDL account. SubDL searches movies and shows, and its downloads use that account's daily limit."
            ) {
                await saveKey(.subDL, subDLKey)
            } remove: {
                SubtitleProviderStore.removeKey(for: .subDL)
                subDLSaved = false
                subDLKey = ""
            }
            keySection(
                title: "SubSource",
                key: $subSourceKey,
                saved: subSourceSaved,
                footer: "A free key from the API tab of your SubSource account. SubSource searches movies and shows."
            ) {
                await saveKey(.subSource, subSourceKey)
            } remove: {
                SubtitleProviderStore.removeKey(for: .subSource)
                subSourceSaved = false
                subSourceKey = ""
            }
            Section {
                Toggle("Search Subvault", isOn: $subvaultOn)
                    .tint(AccentPreferences.current)
                    .onChange(of: subvaultOn) { _, on in
                        SubtitleProviderStore.subvaultEnabled = on
                    }
            } header: {
                Text("Subvault")
            } footer: {
                Text("Subvault needs no account. It searches TV episodes only. Movies use the other sources.")
            }
            .zelefinRowBackground()
            if !saved.isEmpty {
                Section {
                    ForEach(saved) { entry in
                        Button(role: .destructive) {
                            DeviceSubtitleStore.remove(entry)
                            saved = DeviceSubtitleStore.all()
                        } label: {
                            SettingsStackedRow(title: entry.title, subtitle: entry.name)
                        }
                    }
                } header: {
                    Text("Saved on This Device")
                } footer: {
                    Text("Select one to remove it.")
                }
                .zelefinRowBackground()
            }
        }
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Subtitle Sources", systemImage: "captions.bubble")
        .onAppear {
            signedInAs = account.isSignedIn ? account.userName : nil
            saved = DeviceSubtitleStore.all()
            subDLSaved = SubtitleProviderStore.key(for: .subDL) != nil
            subSourceSaved = SubtitleProviderStore.key(for: .subSource) != nil
            subvaultOn = SubtitleProviderStore.subvaultEnabled
        }
    }

    private var openSubtitlesFooter: String {
        if OpenSubtitlesAPI.bundledKey == nil {
            "Sign in with your own OpenSubtitles.com username, not your email. The API key identifies the app to OpenSubtitles. It is not your password. Downloads use your account's daily limit."
        } else {
            "Sign in with your own OpenSubtitles.com username, not your email. This build already includes the key that identifies Zelefin to OpenSubtitles, so you do not enter one. Downloads use your account's daily limit."
        }
    }

    private func keySection(
        title: String,
        key: Binding<String>,
        saved: Bool,
        footer: String,
        save: @escaping () async -> Void,
        remove: @escaping () -> Void
    ) -> some View {
        Section {
            if saved {
                SettingsStackedRow(title: title, subtitle: "Key saved")
                Button("Remove Key", role: .destructive, action: remove)
                    .disabled(isWorking)
            } else {
                ZelefinSettingsTextField("\(title) API Key", text: key, secure: true)
                Button("Save \(title) Key") { Task { await save() } }
                    .disabled(isWorking || key.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
        .zelefinRowBackground()
    }

    private func saveKey(_ provider: SubtitleProvider, _ key: String) async {
        isWorking = true
        defer { isWorking = false }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch provider {
            case .subDL: try await SubDLClient.check(key: trimmed)
            case .subSource: try await SubSourceClient.check(key: trimmed)
            case .openSubtitles, .subvault: return
            }
            SubtitleProviderStore.saveKey(trimmed, for: provider)
            if provider == .subDL {
                subDLSaved = true
                subDLKey = ""
            } else {
                subSourceSaved = true
                subSourceKey = ""
            }
            status = "\(provider.title) key saved."
            failed = false
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }

    private func signIn() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let name = userName.trimmingCharacters(in: .whitespaces)
            let allowed = try await account.signIn(
                user: name,
                password: password,
                apiKey: apiKey.trimmingCharacters(in: .whitespaces)
            )
            signedInAs = name
            password = ""
            status = allowed.map { "Signed in. This account allows \($0) downloads a day." } ?? "Signed in."
            failed = false
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }

    private func signOut() async {
        isWorking = true
        defer { isWorking = false }
        await account.signOut()
        signedInAs = nil
        status = nil
    }
}
