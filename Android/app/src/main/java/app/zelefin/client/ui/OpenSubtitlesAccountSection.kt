package app.zelefin.client.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.zelefin.client.BuildConfig
import app.zelefin.client.plugins.OpenSubtitlesAccount
import app.zelefin.client.plugins.SubtitleProvider
import app.zelefin.client.plugins.SubtitleProviderStore
import app.zelefin.client.plugins.SubtitleProviders
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Sign in to subtitle sources used from this device. */
@Composable
internal fun OpenSubtitlesAccountSection(onChange: () -> Unit = {}) {
    val context = LocalContext.current
    val account = remember { OpenSubtitlesAccount(context) }
    val store = remember { SubtitleProviderStore(context) }
    val clients = remember { SubtitleProviders(context) }
    var signedInAs by remember { mutableStateOf(account.userName.takeIf { account.isSignedIn }) }
    var user by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var key by remember { mutableStateOf("") }
    var status by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    Column {
        var subvault by remember { mutableStateOf(store.subvaultEnabled) }
        SettingsSectionLabel("Subvault")
        SettingsGroup {
            Column(Modifier.padding(horizontal = 16.dp)) {
                SettingsToggleRow(
                    "Search Subvault",
                    subvault,
                    { on ->
                        subvault = on
                        store.subvaultEnabled = on
                        onChange()
                    },
                    summary = "Free, with no account. Covers TV episodes only, so movies need another source.",
                )
            }
        }
        SettingsSectionLabel("OpenSubtitles")
        SettingsGroup {
            Column(Modifier.padding(horizontal = 16.dp)) {
                val name = signedInAs
                if (name != null) {
                    SettingsActionRow("Sign Out of OpenSubtitles ($name)", busy = busy, destructive = true) {
                        scope.launch {
                            busy = true
                            account.signOut()
                            signedInAs = null
                            status = null
                            busy = false
                            onChange()
                        }
                    }
                } else {
                    SettingsTextField("OpenSubtitles Username", user, Icons.Outlined.Person, { user = it })
                    SettingsTextField("OpenSubtitles Password", password, Icons.Outlined.Lock, { password = it }, password = true)
                    if (BuildConfig.OPENSUBTITLES_API_KEY.isEmpty()) {
                        SettingsTextField("OpenSubtitles API Key", key, Icons.Outlined.Lock, { key = it }, password = true)
                    }
                    SettingsActionRow(
                        "Sign In to OpenSubtitles",
                        busy = busy,
                        enabled = !busy && user.isNotBlank() && password.isNotEmpty() && (account.apiKey != null || key.isNotBlank()),
                    ) {
                        scope.launch {
                            busy = true
                            try {
                                val allowed = account.signIn(user.trim(), password, key.trim())
                                signedInAs = user.trim()
                                password = ""
                                status = allowed?.let { "This account allows $it downloads a day." }
                                onChange()
                            } catch (cancel: CancellationException) {
                                throw cancel
                            } catch (failure: Throwable) {
                                status = failure.message ?: "Sign-in didn’t work."
                            }
                            busy = false
                        }
                    }
                }
            }
        }
        SettingsFooter(
            if (BuildConfig.OPENSUBTITLES_API_KEY.isEmpty()) {
                "Movies and shows. Sign in with a free OpenSubtitles.com account, using your username, not your email. The API key identifies the app to OpenSubtitles. It is not your password. Downloads count toward that account’s daily limit."
            } else {
                "Movies and shows. Sign in with a free OpenSubtitles.com account, using your username, not your email. Downloads count toward that account’s daily limit."
            },
        )
        status?.let { Text(it, style = SettingsRowText, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp)) }
        KeySection("SubDL", "Movies and shows. Make a free account at subdl.com, then copy the API key from your account page. Downloads count toward that account’s daily limit.", SubtitleProvider.SubDL, store, clients, onChange)
        KeySection("SubSource", "Movies and shows. Make a free account at subsource.net, then copy the key from its API tab.", SubtitleProvider.SubSource, store, clients, onChange)
    }
}

@Composable
private fun KeySection(
    title: String,
    help: String,
    provider: SubtitleProvider,
    store: SubtitleProviderStore,
    clients: SubtitleProviders,
    onChange: () -> Unit,
) {
    var saved by remember { mutableStateOf(store.key(provider) != null) }
    var key by remember { mutableStateOf("") }
    var status by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    SettingsSectionLabel(title)
    SettingsGroup {
        Column(Modifier.padding(horizontal = 16.dp)) {
            if (saved) {
                SettingsActionRow("Remove $title Key", busy = busy, destructive = true) {
                    store.removeKey(provider)
                    saved = false
                    status = null
                    onChange()
                }
            } else {
                SettingsTextField("$title API Key", key, Icons.Outlined.Lock, { key = it }, password = true)
                SettingsActionRow("Save $title Key", busy = busy, enabled = !busy && key.isNotBlank()) {
                    scope.launch {
                        busy = true
                        try {
                            clients.check(provider, key.trim())
                            store.saveKey(provider, key.trim())
                            saved = true
                            key = ""
                            status = "$title key saved."
                            onChange()
                        } catch (cancel: CancellationException) {
                            throw cancel
                        } catch (failure: Throwable) {
                            status = failure.message ?: "$title didn't accept that key."
                        }
                        busy = false
                    }
                }
            }
        }
    }
    SettingsFooter(help)
    status?.let { Text(it, style = SettingsRowText, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp)) }
}
