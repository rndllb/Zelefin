import SwiftUI

/// Sign in to the person's own OpenSubtitles.com account, and manage what's saved on this device.
struct OpenSubtitlesAccountView: View {
    @State private var userName = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var signedInAs: String?
    @State private var saved: [DeviceSubtitleStore.Entry] = []
    @State private var status: String?
    @State private var failed = false
    @State private var isWorking = false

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
                    Button("Sign Out", role: .destructive) {
                        Task { await signOut() }
                    }
                    .disabled(isWorking)
                }
                .zelefinRowBackground()
            } else {
                Section {
                    ZelefinSettingsTextField("Username", text: $userName)
                    ZelefinSettingsTextField("Password", text: $password, secure: true)
                    if OpenSubtitlesAPI.bundledKey == nil {
                        ZelefinSettingsTextField("API Key", text: $apiKey, secure: true)
                    }
                    Button("Sign In") {
                        Task { await signIn() }
                    }
                    .disabled(isWorking || userName.isEmpty || password.isEmpty || (account.apiKey == nil && apiKey.isEmpty))
                } footer: {
                    Text("Use your OpenSubtitles.com account (username, not email). It sets how many subtitles you can download a day, and is saved in this device's Keychain.")
                }
                .zelefinRowBackground()
            }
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
        .zelefinSettingsChrome(title: "OpenSubtitles", systemImage: "captions.bubble")
        .onAppear {
            signedInAs = account.isSignedIn ? account.userName : nil
            saved = DeviceSubtitleStore.all()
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
