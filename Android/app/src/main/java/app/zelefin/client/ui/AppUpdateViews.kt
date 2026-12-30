package app.zelefin.client.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import app.zelefin.client.Screen
import app.zelefin.client.ZelefinUiState
import app.zelefin.client.release.AppUpdater
import app.zelefin.client.release.AppUpdater.Phase
import app.zelefin.client.release.UsageCounts
import kotlinx.coroutines.launch

private const val COUNTED = "Zelefin counts how often it’s opened, with your device model, Android version and Zelefin version. " +
    "It never sends your name, your server, what you watch, or anything that identifies you or this device."

/** The update pop-up. Never over setup or a playing video. */
@Composable
fun AppPrompts(state: ZelefinUiState) {
    val context = LocalContext.current
    LifecycleEventEffect(Lifecycle.Event.ON_START) { AppUpdater.checkIfDue(context) }
    if (state.screen is Screen.Player || FirstRunSetup.showing) return
    if (AppUpdater.prompting) UpdateDialog()
}

@Composable
private fun UpdateDialog() {
    val context = LocalContext.current
    val phase = AppUpdater.phase
    val release = AppUpdater.release() ?: return
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { AppUpdater.resumeAfterPermission(context) }
    val notes = rememberScrollState()
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = { AppUpdater.later(context) },
        // The buttons sit side by side, so Up and Down on a remote are free to scroll the notes.
        modifier = Modifier.onPreviewKeyEvent { event ->
            val step = when (event.key) { Key.DirectionUp -> -300f; Key.DirectionDown -> 300f; else -> 0f }
            if (step == 0f || phase !is Phase.Available) return@onPreviewKeyEvent false
            if (event.type == KeyEventType.KeyDown) scope.launch { notes.animateScrollBy(step) }
            true
        },
        properties = DialogProperties(dismissOnClickOutside = false),
        title = { Text(if (phase is Phase.Failed) "Update didn’t finish" else "Zelefin ${release.version} is available") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                when (phase) {
                    is Phase.Downloading -> {
                        Text("Downloading… ${(phase.fraction * 100).toInt()}% of ${release.apkSize / 1_048_576} MB")
                        LinearProgressIndicator(progress = { phase.fraction }, modifier = Modifier.fillMaxWidth(), color = ZelefinCyan)
                    }
                    is Phase.Ready -> Text(
                        if (AppUpdater.mayInstall(context)) "The update is ready to install."
                        else "Android needs your permission first. Tap Continue, turn on “Allow from this source” for Zelefin, then come back.",
                    )
                    is Phase.Installing -> {
                        Text("Installing… Zelefin closes when it’s done. Open it again to use the new version.")
                        LinearProgressIndicator(modifier = Modifier.fillMaxWidth(), color = ZelefinCyan)
                    }
                    is Phase.Failed -> Text(phase.message)
                    else -> {
                        Text("Build ${release.code} · ${release.apkSize / 1_048_576} MB")
                        if (release.notes.isNotBlank()) {
                            Text(release.notes, fontSize = 14.sp, modifier = Modifier.heightIn(max = 300.dp).verticalScroll(notes))
                        }
                    }
                }
            }
        },
        confirmButton = {
            when (phase) {
                is Phase.Downloading, is Phase.Installing -> Unit
                is Phase.Ready -> TextButton(onClick = {
                    if (AppUpdater.mayInstall(context)) AppUpdater.install(context) else AppUpdater.openInstallPermission(context)
                }) { Text(if (AppUpdater.mayInstall(context)) "Install" else "Continue") }
                is Phase.Failed -> TextButton(onClick = { AppUpdater.download(context) }) { Text("Try Again") }
                else -> TextButton(onClick = { AppUpdater.download(context) }) { Text("Update") }
            }
        },
        dismissButton = {
            if (phase !is Phase.Installing) {
                TextButton(onClick = { AppUpdater.later(context) }) { Text(if (phase is Phase.Downloading) "Cancel" else "Later") }
            }
        },
    )
}

/** Settings → About: check for updates, and the usage counts switch. */
@Composable
internal fun AppUpdateSettings() {
    val context = LocalContext.current
    var automatic by remember { mutableStateOf(AppUpdater.automatic(context)) }
    val phase = AppUpdater.phase
    Column(
        Modifier.fillMaxWidth().clip(SettingsGroupShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(horizontal = 16.dp),
    ) {
        val release = AppUpdater.release()
        SettingsActionRow(
            title = when {
                release != null -> "Update to ${release.version} (${release.code})"
                phase is Phase.UpToDate -> "Zelefin is up to date"
                phase is Phase.Failed -> "Couldn’t check. Try again"
                else -> "Check for Updates"
            },
            busy = phase is Phase.Checking || phase is Phase.Downloading || phase is Phase.Installing,
        ) { if (release != null) AppUpdater.prompting = true else AppUpdater.check(context) }
        SettingsCardDivider()
        SettingsToggleRow("Check Automatically", automatic, { automatic = it; AppUpdater.setAutomatic(context, it) }, summary = "Looks for a new version on GitHub once a day.")
        SettingsCardDivider()
        SettingsToggleRow("Anonymous Usage Counts", UsageCounts.enabled, { UsageCounts.setEnabled(context, it) }, summary = COUNTED)
    }
}
