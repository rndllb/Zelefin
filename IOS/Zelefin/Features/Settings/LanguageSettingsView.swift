import SwiftUI

/// App language, on its own Settings page (it used to sit inside Interface).
struct LanguageSettingsView: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue

    private var appLanguage: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage.stored(from: appLanguageRaw) },
            set: { next in
                // Write through AppStorage only — do not rebuild the root view identity
                // (that was popping this Settings stack and crashing the picker).
                appLanguageRaw = next.rawValue
            }
        )
    }

    var body: some View {
        List {
            Section {
                Picker(AppLanguage.string("settings.language.app", default: "App Language"), selection: appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.nativeName).tag(language)
                    }
                }
            } footer: {
                Text(AppLanguage.string("settings.language.footer", default: "Controls Zelefin’s menus and labels. Audio and subtitle language stay under Playback. System follows the device language."))
            }
            .zelefinRowBackground()
        }
        .zelefinSettingsChrome(title: AppLanguage.string("settings.language.header", default: "Language"), systemImage: "globe")
    }
}
