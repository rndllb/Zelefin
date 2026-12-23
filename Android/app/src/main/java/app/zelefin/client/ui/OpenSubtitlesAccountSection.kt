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
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Sign in to the person's own OpenSubtitles.com account. */
@Composable
internal fun OpenSubtitlesAccountSection(onChange: () -> Unit = {}) {
    val context = LocalContext.current
    val account = remember { OpenSubtitlesAccount(context) }
    var signedInAs by remember { mutableStateOf(account.userName.takeIf { account.isSignedIn }) }
    var user by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var key by remember { mutableStateOf("") }
    var status by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    Column {
        SettingsSectionLabel("OpenSubtitles Account")
        SettingsGroup {
            Column(Modifier.padding(horizontal = 16.dp)) {
                val name = signedInAs
                if (name != null) {
                    SettingsActionRow("Sign Out of $name", busy = busy, destructive = true) {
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
                    SettingsTextField("Username", user, Icons.Outlined.Person, { user = it })
                    SettingsTextField("Password", password, Icons.Outlined.Lock, { password = it }, password = true)
                    if (BuildConfig.OPENSUBTITLES_API_KEY.isEmpty()) {
                        SettingsTextField("Api Key", key, Icons.Outlined.Lock, { key = it }, password = true)
                    }
                    SettingsActionRow(
                        "Sign In",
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
        status?.let { Text(it, style = SettingsRowText, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp)) }
    }
}
