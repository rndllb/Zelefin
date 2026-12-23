package app.zelefin.client.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Label
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel
import app.zelefin.client.evey.EveyImportExtra
import app.zelefin.client.evey.EveyImportPreview
import app.zelefin.client.evey.EveyImportStatus
import app.zelefin.client.evey.EveyImportTarget
import app.zelefin.client.evey.EveyLibrary
import app.zelefin.client.evey.EveySource
import app.zelefin.client.evey.EveySourceProbe
import app.zelefin.client.evey.EveySourceUser
import app.zelefin.client.evey.addSource
import app.zelefin.client.evey.applyImport
import app.zelefin.client.evey.discardImportPreview
import app.zelefin.client.evey.importMapping
import app.zelefin.client.evey.importPreview
import app.zelefin.client.evey.importSources
import app.zelefin.client.evey.importStatus
import app.zelefin.client.evey.importTargets
import app.zelefin.client.evey.installedPlugins
import app.zelefin.client.evey.previewImport
import app.zelefin.client.evey.probeSource
import app.zelefin.client.evey.removeSource
import app.zelefin.client.evey.sourceUsers
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The Switcher plugin for administrators: servers to import from, and the import itself. */
@Composable
internal fun EveySwitcherTopic() {
    val model: ZelefinModel = viewModel()
    val library = remember { model.eveyOrNull() } ?: return
    var pluginId by remember { mutableStateOf<String?>(null) }
    var sources by remember { mutableStateOf<List<EveySource>?>(null) }
    var open by remember { mutableStateOf<EveySource?>(null) }
    var adding by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var version by remember { mutableStateOf(0) }

    LaunchedEffect(version) {
        attempt({ error = it }) {
            val id = pluginId ?: library.installedPlugins().switcherId ?: return@attempt
            pluginId = id
            sources = library.importSources(id)
        }
    }

    val id = pluginId
    val source = open
    fun back() {
        open = null
        adding = false
        version++
    }
    if (id != null && adding) {
        SettingsSecondaryButton("Back to Servers", enabled = true) { back() }
        AddSource(library, id, ::back)
    } else if (id != null && source != null) {
        SettingsSecondaryButton("Back to Servers", enabled = true) { back() }
        Import(library, id, source, ::back)
    } else {
        Note(error ?: if (sources == null) "Loading…" else null)
        val found = sources ?: return
        SettingsCard {
            found.forEach { entry ->
                SettingsNavRow(entry.name, Icons.Outlined.Dns, summary = entry.address, onClick = { open = entry })
                SettingsCardDivider()
            }
            SettingsSecondaryButton("Add a Server", enabled = true) { adding = true }
        }
        SettingsFooter("Bring what people watched on a Jellyfin or Plex server over to Evey.")
    }
}

private suspend fun attempt(failed: (String?) -> Unit, work: suspend () -> Unit) {
    try {
        work()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        failed(e.message)
    }
}

@Composable
private fun Note(text: String?) {
    if (text != null) SettingsCard {
        Column(Modifier.padding(vertical = 14.dp)) { Text(text, color = IOSColors.secondaryLabel, fontFamily = ZelefinFont, fontSize = 13.sp) }
    }
}

@Composable
private fun Line(title: String, detail: String) {
    Column(Modifier.fillMaxWidth().padding(vertical = 11.dp)) {
        Text(title, style = SettingsRowText)
        Text(detail, color = IOSColors.secondaryLabel, fontFamily = ZelefinFont, fontSize = 13.sp)
    }
}

@Composable
private fun AddSource(library: EveyLibrary, pluginId: String, done: () -> Unit) {
    var plex by remember { mutableStateOf(false) }
    var label by remember { mutableStateOf("") }
    var url by remember { mutableStateOf("") }
    var key by remember { mutableStateOf("") }
    var probe by remember { mutableStateOf<EveySourceProbe?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    fun run(work: suspend () -> Unit) {
        busy = true
        error = null
        scope.launch {
            attempt({ error = it }, work)
            busy = false
        }
    }

    SettingsCard {
        SettingsToggleRow("Plex Server", plex, { plex = it }, summary = "Off for Jellyfin")
        SettingsCardDivider()
        SettingsTextField("Name", label, Icons.Outlined.Label, { label = it })
        SettingsCardDivider()
        SettingsTextField("Address", url, Icons.Outlined.Link, { url = it; probe = null }, placeholder = "http://192.168.1.20:8096")
        SettingsCardDivider()
        SettingsTextField(if (plex) "Plex Token" else "API Key", key, Icons.Outlined.Key, { key = it }, password = true)
    }
    SettingsFooter(if (plex) "The server owner's X-Plex-Token." else "In Jellyfin: Dashboard, API Keys, then add one.")
    Note(error)
    val found = probe
    SettingsCard {
        if (found == null) {
            SettingsSecondaryButton("Check Address", enabled = !busy && label.isNotBlank() && url.isNotBlank() && key.isNotEmpty()) {
                run { probe = library.probeSource(pluginId, url.trim()) }
            }
        } else {
            Line(
                "Found at ${found.resolvedIp}",
                if (found.plainHttp) "Not encrypted: the key and the data travel in the clear."
                else "Certificate ${found.certSubject}: ${found.certSha256.take(24)}…",
            )
            SettingsCardDivider()
            SettingsSecondaryButton("Add This Server", enabled = !busy) {
                run {
                    library.addSource(pluginId, label.trim(), plex, url.trim(), key, found)
                    done()
                }
            }
        }
    }
}

/** One source: who is who, a preview of the changes, then the import. */
@Composable
private fun Import(library: EveyLibrary, pluginId: String, source: EveySource, removed: () -> Unit) {
    var users by remember { mutableStateOf<List<EveySourceUser>?>(null) }
    var targets by remember { mutableStateOf(emptyList<EveyImportTarget>()) }
    var picks by remember { mutableStateOf(emptyMap<String, String>()) }
    var status by remember { mutableStateOf<EveyImportStatus?>(null) }
    var preview by remember { mutableStateOf<EveyImportPreview?>(null) }
    var excluded by remember { mutableStateOf(emptySet<String>()) }
    var extras by remember { mutableStateOf(emptyMap<String, Set<EveyImportExtra>>()) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf<Pair<String, suspend () -> Unit>?>(null) }
    val scope = rememberCoroutineScope()

    /** Watches Evey work until it is done, then shows what it built. */
    suspend fun follow() {
        do {
            val now = library.importStatus(pluginId, source.id)
            status = now
            if (now.busy) delay(2_000)
        } while (status?.busy == true)
        preview = if (status?.phase == "preview_ready") library.importPreview(pluginId, source.id) else null
        status?.errors?.takeIf { it.isNotEmpty() }?.let { error = it.joinToString("\n") }
    }

    fun run(work: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = null
        scope.launch {
            attempt({ error = it }, work)
            busy = false
        }
    }

    LaunchedEffect(source.id) {
        attempt({ error = it }) {
            targets = library.importTargets()
            val found = library.sourceUsers(pluginId, source.id)
            val saved = library.importMapping(pluginId, source.id)
            picks = found.associate { it.id to if (saved.isEmpty()) it.suggestedProfileId else saved[it.id].orEmpty() }
            users = found
            follow()
        }
    }

    confirm?.let { (title, work) ->
        SettingsAlertDialog(
            title = title,
            message = if (title == "Import Now?") "Evey writes what the preview shows into those profiles." else "Its user choices and last report go too. Nothing already imported is undone.",
            confirmLabel = if (title == "Import Now?") "Import" else "Remove",
            destructive = title != "Import Now?",
            onConfirm = {
                confirm = null
                run(work)
            },
            onDismiss = { confirm = null },
        )
    }

    SettingsHeader(source.name)
    Note(error)
    if (status?.busy == true) Note(status?.progress)
    val working = busy || status?.busy == true
    val shown = preview
    if (shown != null) {
        shown.users.forEach { user ->
            SettingsHeader(user.heading)
            SettingsCard {
                SettingsToggleRow("Import", user.id !in excluded, { on -> excluded = if (on) excluded - user.id else excluded + user.id })
                SettingsCardDivider()
                Line(user.changes, user.found)
                if (user.id !in excluded) user.extras.forEach { extra ->
                    SettingsCardDivider()
                    val picked = extras[user.id].orEmpty()
                    SettingsToggleRow(extra.title, extra in picked, { on -> extras = extras + (user.id to if (on) picked + extra else picked - extra) })
                }
            }
        }
        Note(shown.errors.joinToString("\n").ifEmpty { null })
        SettingsCard {
            SettingsSecondaryButton("Import Now", enabled = !working && shown.users.any { it.id !in excluded }) {
                val left = excluded
                val ticked = extras
                confirm = "Import Now?" to suspend {
                    library.applyImport(pluginId, source.id, shown.id, left, ticked)
                    preview = null
                    follow()
                }
            }
            SettingsCardDivider()
            SettingsSecondaryButton("Discard Preview", enabled = !working) {
                run {
                    library.discardImportPreview(pluginId, source.id)
                    preview = null
                }
            }
        }
    } else {
        val list = users
        if (list == null) {
            if (error == null) Note("Loading…")
        } else {
            val mapping = list.mapNotNull { user -> targets.firstOrNull { it.profileId == picks[user.id] }?.let { user to it } }
            SettingsHeader("Who Is Who")
            SettingsCard {
                list.forEach { user ->
                    // Tapping steps through the Evey profiles, then "Don't Import".
                    val index = targets.indexOfFirst { it.profileId == picks[user.id] }
                    SettingsNavRow(user.name, Icons.Outlined.Label, trailing = targets.getOrNull(index)?.name ?: "Don't Import", onClick = {
                        picks = picks + (user.id to targets.getOrNull(index + 1)?.profileId.orEmpty())
                    })
                    SettingsCardDivider()
                }
                SettingsSecondaryButton("Preview Import", enabled = !working && mapping.isNotEmpty()) {
                    run {
                        library.previewImport(pluginId, source.id, mapping)
                        excluded = emptySet()
                        extras = emptyMap()
                        follow()
                    }
                }
            }
            SettingsFooter("Tap a person to choose their Evey profile. The preview writes nothing.")
            status?.takeIf { it.phase == "applied" }?.let { last ->
                SettingsHeader("Last Import")
                SettingsCard { last.applied.forEach { Line(it.first, it.second) } }
            }
        }
    }
    SettingsSecondaryButton("Remove This Server", enabled = !working) {
        confirm = "Remove ${source.name}?" to suspend {
            library.removeSource(pluginId, source.id)
            removed()
        }
    }
}
