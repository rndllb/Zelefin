package app.zelefin.client.ui

import app.zelefin.client.R
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.platform.LocalContext
import app.zelefin.client.plugins.DeviceSubtitleSearch
import app.zelefin.client.plugins.DeviceSubtitles
import app.zelefin.client.plugins.SubtitleProvider
import app.zelefin.client.plugins.SubtitleProviderStore
import app.zelefin.client.plugins.OpenSubtitlesMatch
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.zelefin.client.PluginsController
import app.zelefin.client.plugins.RemoteSubtitle
import app.zelefin.client.plugins.SubtitleSearchLanguage
import app.zelefin.core.MediaItem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

private val SubtitleCaption = Color.White.copy(alpha = 0.55f)

/** Open Subtitles search for one movie or episode; saves the chosen file onto the Jellyfin server. */
@Composable
internal fun OpenSubtitlesSheet(
    item: MediaItem,
    plugins: PluginsController,
    onClose: () -> Unit,
    onSaved: () -> Unit,
) {
    var language by remember(item.id) { mutableStateOf(SubtitleSearchLanguage.preferred(null)) }
    var perfectMatch by remember(item.id) { mutableStateOf(false) }
    var languageOpen by remember(item.id) { mutableStateOf(false) }
    var matches by remember(item.id) { mutableStateOf(emptyList<RemoteSubtitle>()) }
    var searching by remember(item.id) { mutableStateOf(true) }
    var downloadingId by remember(item.id) { mutableStateOf<String?>(null) }
    var error by remember(item.id) { mutableStateOf<String?>(null) }
    var saved by remember(item.id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val emby = plugins.state.value.isEmbyServer
    val context = LocalContext.current
    val sources = remember { SubtitleProviderStore(context) }
    val searcher = remember { DeviceSubtitleSearch(context) }
    var sourceChoice by remember(item.id) { mutableStateOf("all") }
    var sourceOpen by remember(item.id) { mutableStateOf(false) }
    var sourceNote by remember(item.id) { mutableStateOf<String?>(null) }
    val readySources = sources.ready()
    val serverName = if (emby) "Emby" else "Jellyfin"
    val serverAllowed = plugins.state.value.canSaveSubtitlesToServer(item.kind)
    var onDevice by remember(item.id) { mutableStateOf(true) }
    var accountRevision by remember { mutableIntStateOf(0) }
    var kept by remember(item.id) { mutableStateOf(DeviceSubtitles.entries(context, item)) }
    var shortWarning by remember(item.id) { mutableStateOf<String?>(null) }
    var checkedFile by remember(item.id) { mutableStateOf(false) }

    fun keep(data: ByteArray, format: String, name: String) {
        DeviceSubtitles.add(context, data, format, name, language.code, item)
        shortWarning = DeviceSubtitles.earlyEnd(data, item.runtime)?.let { end ->
            fun clock(seconds: Double) = android.text.format.DateUtils.formatElapsedTime(seconds.toLong())
            "Saved, but the last line is at ${clock(end)} and this video runs ${clock(item.runtime!!)}. " +
                "It may be for a short or an extra. If so, remove it here and pick another result."
        }
        kept = DeviceSubtitles.entries(context, item)
        saved = true
        onSaved()
    }

    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        try {
            val name = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: uri.lastPathSegment.orEmpty()
            val data = context.contentResolver.openInputStream(uri)!!.use { it.readBytes() }
            keep(data, name.substringAfterLast('.', ""), name.substringBeforeLast('.'))
        } catch (failure: Exception) {
            error = failure.message ?: "That file didn’t open."
        }
    }

    LaunchedEffect(item.id, language.code, perfectMatch, onDevice, accountRevision, sourceChoice) {
        searching = true
        matches = emptyList()
        checkedFile = false
        sourceNote = null
        try {
            val context = plugins.subtitleMatchContext(item)
            if (!onDevice) {
                matches = OpenSubtitlesMatch.ranked(
                    plugins.searchSubtitles(item.id, language.code, perfectMatch),
                    context.fileName,
                )
                checkedFile = true
            } else {
                val chosen = if (sourceChoice == "all") sources.ready() else sources.ready().filter { it.name == sourceChoice }
                val outcome = searcher.search(item, language.code, context.hash, context.fileName, chosen)
                matches = outcome.matches
                checkedFile = outcome.checkedFile
                sourceNote = outcome.note
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (failure: Throwable) {
            error = failure.message ?: if (emby) "The subtitle search didn’t respond." else "The subtitle search didn’t respond."
        }
        searching = false
    }

    fun download(match: RemoteSubtitle) {
        if (downloadingId != null) return
        downloadingId = match.id
        scope.launch {
            try {
                if (onDevice) {
                    val file = searcher.download(match, item.seasonIndex, item.episodeIndex)
                    keep(file.data, file.format, match.title)
                } else {
                    plugins.downloadSubtitle(item.id, match.id)
                    saved = true
                    onSaved()
                }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (failure: Throwable) {
                error = failure.message ?: "That subtitle didn’t save."
            }
            downloadingId = null
        }
    }

    Column(Modifier.fillMaxSize()) {
        SheetBar(title = if (emby) "Find Subtitles" else "Add Subtitles", leading = "Close", onLeading = onClose)
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Column(Modifier.fillMaxWidth().clip(SheetGroupShape).background(SheetGroupFill)) {
                SheetPickerRow(
                    label = "Language",
                    value = language.name,
                    open = languageOpen,
                    options = SubtitleSearchLanguage.choices.map { it.code to it.name },
                    selected = language.code,
                    onToggle = { languageOpen = !languageOpen },
                    onChoose = { code ->
                        SubtitleSearchLanguage.choices.firstOrNull { it.code == code }?.let { language = it }
                        languageOpen = false
                    },
                )
                if (onDevice && readySources.size > 1) {
                    SheetGroupDivider()
                    SheetPickerRow(
                        label = "Sources",
                        value = if (sourceChoice == "all") "All Sources" else readySources.firstOrNull { it.name == sourceChoice }?.title ?: "All Sources",
                        open = sourceOpen,
                        options = listOf("all" to "All Sources") + readySources.map { it.name to it.title },
                        selected = sourceChoice,
                        onToggle = { sourceOpen = !sourceOpen },
                        onChoose = { choice ->
                            sourceChoice = choice
                            sourceOpen = false
                        },
                    )
                }
                if (serverAllowed) {
                    SheetGroupDivider()
                    SheetToggleRow("Save on the $serverName server", !onDevice, enabled = true) { onDevice = !it }
                }
                if (!onDevice) {
                    SheetGroupDivider()
                    SheetToggleRow("Perfect match only", perfectMatch, enabled = true) { perfectMatch = it }
                }
            }
            Text(
                if (onDevice) {
                    "Kept on this device only. Nothing changes on your server. Every source you turned on can be searched together. A hash match comes first, then the release name, then the most downloaded."
                } else if (emby) {
                    "Searches this Emby server’s subtitle providers and saves the file onto the server. Perfect match uses the file hash."
                } else {
                    stringResource(R.string.ui_downloads_from_open_subtitles_onto_this_jellyfin)
                },
                color = SubtitleCaption,
                fontFamily = ZelefinFont,
                fontSize = 13.sp,
                modifier = Modifier.padding(horizontal = 8.dp),
            )
            if (onDevice) {
                OpenSubtitlesAccountSection { accountRevision += 1 }
                Column(Modifier.fillMaxWidth().clip(SheetGroupShape).background(SheetGroupFill).padding(horizontal = 16.dp)) {
                    SettingsActionRow("Import a Subtitle File") { importer.launch(arrayOf("*/*")) }
                    kept.forEach { entry ->
                        SettingsActionRow("Remove ${entry.name}", destructive = true) {
                            DeviceSubtitles.remove(context, entry)
                            kept = DeviceSubtitles.entries(context, item)
                            onSaved()
                        }
                    }
                }
            }
            Text(
                stringResource(R.string.ui_results),
                color = SubtitleCaption,
                fontFamily = ZelefinFont,
                fontSize = 13.sp,
                modifier = Modifier.padding(start = 8.dp, top = 18.dp),
            )
            sourceNote?.let { note ->
                Text(
                    note,
                    color = SubtitleCaption,
                    fontFamily = ZelefinFont,
                    fontSize = 13.sp,
                    modifier = Modifier.padding(horizontal = 8.dp),
                )
            }
            if (checkedFile && !searching && matches.isNotEmpty() && matches.none { it.hashMatch }) {
                Text(
                    "None of these subtitles match this ${if (item.kind == app.zelefin.core.MediaKind.Movie) "movie" else "episode"}. They may be out of sync.",
                    color = SubtitleCaption,
                    fontFamily = ZelefinFont,
                    fontSize = 13.sp,
                    modifier = Modifier.padding(horizontal = 8.dp),
                )
            }
            Column(Modifier.fillMaxWidth().clip(SheetGroupShape).background(SheetGroupFill)) {
                when {
                    searching && matches.isEmpty() -> Box(Modifier.fillMaxWidth().padding(18.dp), contentAlignment = Alignment.Center) {
                        SkeletonList(4)
                    }
                    matches.isEmpty() -> Text(
                        if (onDevice && readySources.isEmpty()) "Add a subtitle source to search." else if (perfectMatch && !onDevice) "No hash match for this file in ${language.name}." else "No ${language.name} subtitles for this title.",
                        color = SubtitleCaption,
                        fontFamily = ZelefinFont,
                        fontSize = 16.sp,
                        modifier = Modifier.padding(16.dp),
                    )
                    else -> matches.forEachIndexed { index, match ->
                        if (index > 0) SheetGroupDivider()
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable(enabled = downloadingId == null) { download(match) }
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.Top,
                        ) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(match.title, color = Color.White, fontFamily = ZelefinFont, fontSize = 16.sp)
                                if (match.detail.isNotEmpty()) {
                                    Text(match.detail, color = SubtitleCaption, fontFamily = ZelefinFont, fontSize = 12.sp)
                                }
                            }
                            if (downloadingId == match.id) {
                                Box(Modifier.width(8.dp))
                                CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(20.dp))
                            }
                        }
                    }
                }
            }
        }
    }

    val haze = LocalZelefinHaze.current
    PresentZelefinOverlay(visible = (error != null || saved) && haze != null) {
        val hazeState = haze ?: return@PresentZelefinOverlay
        if (error != null) {
            ZelefinGlassAlert(
                hazeState = hazeState,
                title = "Subtitles",
                message = error.orEmpty(),
                onDismiss = { error = null },
            )
        } else {
            ZelefinGlassAlert(
                hazeState = hazeState,
                title = if (onDevice && shortWarning != null) "These subtitles may not match" else "Subtitles saved",
                message = if (onDevice) {
                    shortWarning ?: "Saved on this device only. Zelefin uses it whenever you play this title here."
                } else {
                    "$serverName stored the file on the server. The subtitle list on this title is updated."
                },
                onDismiss = {
                    saved = false
                    onClose()
                },
            )
        }
    }
}
