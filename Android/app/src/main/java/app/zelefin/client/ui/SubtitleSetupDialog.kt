package app.zelefin.client.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.zelefin.client.Screen
import app.zelefin.client.ZelefinUiState
import app.zelefin.client.plugins.OpenSubtitlesAccount

private const val PREFERENCES = "zelefin.setup"
private const val OFFERED = "subtitlesOffered"

/**
 * Offers the OpenSubtitles sign-in once per device, right after someone signs in to a server.
 * Opening the app with a saved account doesn't count.
 */
@Composable
fun SubtitleSetupPrompt(state: ZelefinUiState) {
    val context = LocalContext.current
    val preferences = remember { context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE) }
    var signingIn by rememberSaveable { mutableStateOf(false) }
    var showing by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(state.screen, state.busy, state.quickConnect) {
        if (state.screen == Screen.Connect) {
            if (state.busy || state.quickConnect != null) signingIn = true
        } else if (signingIn && state.screen == Screen.Library && state.session != null) {
            signingIn = false
            showing = !preferences.getBoolean(OFFERED, false) && !OpenSubtitlesAccount(context).isSignedIn
        }
    }
    if (!showing) return

    val close = {
        preferences.edit().putBoolean(OFFERED, true).apply()
        showing = false
    }
    var signedIn by remember { mutableStateOf(false) }
    Dialog(onDismissRequest = close, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            Modifier
                .fillMaxSize()
                .background(MaterialTheme.colorScheme.background)
                .safeDrawingPadding()
                .verticalScroll(rememberScrollState())
                .padding(vertical = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 480.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(
                    "Your own subtitles",
                    style = MaterialTheme.typography.headlineMedium,
                    color = MaterialTheme.colorScheme.onBackground,
                    modifier = Modifier.padding(horizontal = 24.dp),
                )
                Text(
                    "Sign in to OpenSubtitles.com to find and download subtitles for anything you watch. " +
                        "Zelefin does this itself, so your server needs no subtitle plugin, you don’t need to be its " +
                        "admin, and the files stay on this device. SubDL, SubSource, and Subvault can be added here too, " +
                        "and searched together.\n\nYou can also import a subtitle file of your own " +
                        "from a title’s Add Subtitles menu, no account needed.",
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 24.dp),
                )
                OpenSubtitlesAccountSection(onChange = { signedIn = OpenSubtitlesAccount(context).isSignedIn })
                TextButton(onClick = close, modifier = Modifier.align(Alignment.CenterHorizontally)) {
                    Text(if (signedIn) "Done" else "Skip for Now", textAlign = TextAlign.Center)
                }
            }
        }
    }
}
