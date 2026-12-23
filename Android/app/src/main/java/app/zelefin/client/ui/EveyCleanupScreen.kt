package app.zelefin.client.ui

import android.text.format.Formatter
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel
import app.zelefin.client.evey.EveyDuplicateGroup
import app.zelefin.client.evey.EveyGaps
import app.zelefin.client.evey.EveyLibrary
import app.zelefin.client.evey.EveyPublicItem
import app.zelefin.client.evey.EveyTrashedFile
import app.zelefin.client.evey.catalogGaps
import app.zelefin.client.evey.dismissedFindings
import app.zelefin.client.evey.saveDismissed
import app.zelefin.client.evey.duplicates
import app.zelefin.client.evey.installedPlugins
import app.zelefin.client.evey.mergeSeries
import app.zelefin.client.evey.previewMerge
import app.zelefin.client.evey.purgeTrashed
import app.zelefin.client.evey.requestMissingFilm
import app.zelefin.client.evey.restoreTrashed
import app.zelefin.client.evey.trashCopies
import app.zelefin.client.evey.trashedFiles
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** A change waiting for a yes. */
private data class PendingChange(
    val title: String,
    val message: String,
    val button: String,
    val destructive: Boolean = true,
    val work: suspend () -> Unit,
)

private enum class CleanupPage(val title: String) { Missing("Missing"), Duplicates("Duplicates"), Trash("Trash") }

/** The Librarian plugin's pages, for administrators. */
@Composable
internal fun EveyCleanupTopic() {
    val model: ZelefinModel = viewModel()
    val library = remember { model.eveyOrNull() }
    var pluginId by remember { mutableStateOf<String?>(null) }
    var page by remember { mutableStateOf<CleanupPage?>(null) }

    LaunchedEffect(Unit) { pluginId = library?.installedPlugins()?.librarianId }

    val id = pluginId ?: return
    val evey = library ?: return
    val shown = page
    if (shown == null) {
        SettingsCard {
            CleanupPage.entries.forEachIndexed { index, entry ->
                if (index > 0) SettingsCardDivider()
                Text(entry.title, style = SettingsRowText, modifier = Modifier.fillMaxWidth().clickable { page = entry }.padding(vertical = 14.dp))
            }
        }
        return
    }
    SettingsSecondaryButton("Back to Cleanup", enabled = true) { page = null }
    SettingsHeader(shown.title)
    when (shown) {
        CleanupPage.Missing -> Missing(evey, id)
        CleanupPage.Duplicates -> Duplicates(evey, id)
        CleanupPage.Trash -> Trash(evey)
    }
}

/** Runs changes one at a time, asks first when told to, and reloads after each. */
private class Changes(
    val status: String?,
    val busy: Boolean,
    val ask: (PendingChange) -> Unit,
    val run: (suspend () -> Unit) -> Unit,
)

@Composable
private fun rememberChanges(reload: suspend () -> Unit): Changes {
    var status by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var pending by remember { mutableStateOf<PendingChange?>(null) }
    val scope = rememberCoroutineScope()

    suspend fun load() {
        runCatching { reload() }.onFailure { if (it is CancellationException) throw it else status = it.message }
    }
    LaunchedEffect(Unit) { load() }

    fun run(work: suspend () -> Unit) {
        if (busy) return
        busy = true
        scope.launch {
            runCatching { work() }
                .onSuccess { status = "Done." }
                .onFailure { if (it is CancellationException) throw it else status = it.message }
            load()
            busy = false
        }
    }

    pending?.let { change ->
        SettingsAlertDialog(
            title = change.title,
            message = change.message,
            confirmLabel = change.button,
            destructive = change.destructive,
            onConfirm = {
                pending = null
                run(change.work)
            },
            onDismiss = { pending = null },
        )
    }
    return Changes(status, busy, { pending = it }, ::run)
}

@Composable
private fun Caption(text: String, color: Color = AdminSecondary) {
    Text(text, color = color, fontFamily = ZelefinFont, fontSize = 13.sp)
}

@Composable
private fun Status(text: String?) {
    if (text != null) SettingsCard { Column(Modifier.padding(vertical = 14.dp)) { Caption(text) } }
}

@Composable
private fun Missing(library: EveyLibrary, pluginId: String) {
    var gaps by remember { mutableStateOf<EveyGaps?>(null) }
    val changes = rememberChanges { gaps = library.catalogGaps(pluginId) }
    Status(changes.status ?: if (gaps == null) "Loading…" else null)
    val found = gaps ?: return
    found.sagas.forEach { saga ->
        SettingsHeader(saga.name)
        SettingsCard {
            saga.missing.forEachIndexed { index, film ->
                if (index > 0) SettingsCardDivider()
                Row(Modifier.fillMaxWidth().padding(vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(film.title, style = SettingsRowText)
                        Caption(film.year)
                    }
                    if (film.requested) {
                        Caption("Requested")
                    } else if (film.tmdbId > 0) {
                        Text(
                            "Request",
                            color = ZelefinCyan,
                            fontFamily = ZelefinFont,
                            modifier = Modifier.clickable(enabled = !changes.busy) {
                                changes.ask(
                                    PendingChange("Request ${film.title}?", "Evey adds it to your requests.", "Request", destructive = false) {
                                        library.requestMissingFilm(film.tmdbId)
                                    },
                                )
                            },
                        )
                    }
                }
            }
        }
    }
    SettingsHeader("Series")
    SettingsCard {
        if (found.series.isEmpty()) Text("No missing seasons or episodes.", style = SettingsRowText, modifier = Modifier.padding(vertical = 14.dp))
        found.series.forEachIndexed { index, series ->
            if (index > 0) SettingsCardDivider()
            Column(Modifier.fillMaxWidth().padding(vertical = 11.dp)) {
                Text(series.title, style = SettingsRowText)
                Caption(series.summary)
            }
        }
    }
}

@Composable
private fun CopyRow(title: String, detail: String, path: String, kept: Boolean, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = SettingsRowText)
            if (detail.isNotEmpty()) Caption(detail)
            if (path.isNotEmpty()) Caption(path)
        }
        if (kept) Text("✓ Keep", color = ZelefinCyan, fontFamily = ZelefinFont, fontSize = 14.sp)
    }
}

private fun fileName(item: EveyPublicItem) = item.filePath.substringAfterLast('/').ifEmpty { item.title }

@Composable
private fun Duplicates(library: EveyLibrary, pluginId: String) {
    val context = LocalContext.current
    var groups by remember { mutableStateOf<List<EveyDuplicateGroup>?>(null) }
    var chosen by remember { mutableStateOf(emptyMap<String, String>()) }
    var dismissed by remember { mutableStateOf(emptySet<String>()) }
    val changes = rememberChanges {
        // Read first: saving without it would forget what was set aside elsewhere.
        dismissed = library.dismissedFindings(pluginId)
        groups = library.duplicates(pluginId)
    }
    fun setAside(keys: Set<String>) = changes.run { library.saveDismissed(keys, pluginId) }
    val scope = rememberCoroutineScope()
    var mergeError by remember { mutableStateOf<String?>(null) }

    Status(mergeError ?: changes.status ?: if (groups == null) "Loading…" else null)
    val all = groups ?: return
    val found = all.filter { it.dismissalKey !in dismissed }
    if (found.isEmpty()) Status("No duplicates found.")
    if (dismissed.any { it.startsWith("dup:") }) {
        SettingsSecondaryButton("Show Set Aside Again", enabled = !changes.busy) { setAside(dismissed.filterNot { it.startsWith("dup:") }.toSet()) }
    }
    fun size(bytes: Long) = Formatter.formatFileSize(context, bytes)

    found.forEach { group ->
        val year = group.entries.first().year.takeIf { it > 0 }?.let { " ($it)" }.orEmpty()
        SettingsHeader(group.title + year)
        SettingsCard {
            SettingsSecondaryButton("Not a Duplicate", enabled = !changes.busy) { setAside(dismissed + group.dismissalKey) }
            SettingsCardDivider()
            if (group.isSeries) {
                val target = group.entries.firstOrNull { it.id == chosen[group.id] } ?: group.entries.maxBy { it.episodes }
                group.entries.forEach { entry ->
                    CopyRow("${entry.episodes} episodes · ${size(entry.folderSize)}", entry.folder, "", entry.id == target.id) {
                        chosen = chosen + (group.id to entry.id)
                    }
                    SettingsCardDivider()
                }
                group.entries.filter { it.id != target.id }.forEach { source ->
                    SettingsSecondaryButton("Merge ${source.folder.substringAfterLast('/')} Into the Kept One", enabled = !changes.busy) {
                        scope.launch {
                            runCatching { library.previewMerge(source.id, target.id) }
                                .onSuccess { count ->
                                    mergeError = null
                                    changes.ask(
                                        PendingChange("Merge Series?", "Evey moves $count files from ${source.folder} into ${target.folder}.", "Merge") {
                                            library.mergeSeries(source.id, target.id)
                                        },
                                    )
                                }
                                .onFailure { if (it is CancellationException) throw it else mergeError = it.message }
                        }
                    }
                }
            } else {
                val plan = group.plan(chosen[group.id])
                group.entries.forEachIndexed { index, copy ->
                    if (index > 0) SettingsCardDivider()
                    val detail = listOfNotNull(
                        copy.height.takeIf { it > 0 }?.let { "${it}p" },
                        copy.codec.takeIf { it.isNotEmpty() }?.uppercase(),
                        copy.hdr.takeIf { it.isNotEmpty() },
                        copy.fileSize.takeIf { it > 0 }?.let(::size),
                    ).joinToString(" · ")
                    CopyRow(fileName(copy), detail, copy.filePath, plan?.first?.id == copy.id) { chosen = chosen + (group.id to copy.id) }
                }
                if (plan != null) {
                    val (keep, spares) = plan
                    SettingsCardDivider()
                    SettingsSecondaryButton(if (spares.size == 1) "Move Spare Copy to Trash" else "Move ${spares.size} Spare Copies to Trash", enabled = !changes.busy) {
                        changes.ask(
                            PendingChange(
                                "Move to Trash?",
                                spares.joinToString("\n", transform = ::fileName) + "\n\nKept: ${fileName(keep)}. Files can be restored from Trash.",
                                "Move to Trash",
                            ) { library.trashCopies(spares.map { it.id }, keep.id) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Trash(library: EveyLibrary) {
    val context = LocalContext.current
    var files by remember { mutableStateOf<List<EveyTrashedFile>?>(null) }
    val changes = rememberChanges { files = library.trashedFiles() }
    Status(changes.status ?: if (files == null) "Loading…" else null)
    val found = files ?: return
    if (found.isEmpty()) Status("The trash is empty.")

    fun askToDelete(doomed: List<EveyTrashedFile>, title: String) = changes.ask(
        PendingChange(title, "This can't be undone.", "Delete for Good") { library.purgeTrashed(doomed.map { it.trashedPath }) },
    )

    found.forEach { file ->
        SettingsCard {
            Column(Modifier.fillMaxWidth().padding(vertical = 11.dp)) {
                Text(file.name, style = SettingsRowText)
                Caption(Formatter.formatFileSize(context, file.size))
                Caption(file.originalPath)
                if (file.why.isNotEmpty()) Caption(file.why)
            }
            SettingsCardDivider()
            SettingsSecondaryButton("Restore", enabled = !changes.busy) { changes.run { library.restoreTrashed(listOf(file.trashedPath)) } }
            SettingsCardDivider()
            SettingsSecondaryButton("Delete for Good", enabled = !changes.busy) { askToDelete(listOf(file), "Delete ${file.name}?") }
        }
    }
    if (found.size > 1) {
        SettingsSecondaryButton("Empty Trash", enabled = !changes.busy) { askToDelete(found, "Delete all ${found.size} files?") }
    }
}
