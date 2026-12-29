package app.zelefin.client.plugins

import android.content.Context
import app.zelefin.core.MediaItem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

data class DeviceSubtitleOutcome(
    val matches: List<RemoteSubtitle>,
    val checkedFile: Boolean,
    val note: String?,
)

/** On-device subtitle search across every source the person turned on. */
class DeviceSubtitleSearch(context: Context) {
    private val app = context.applicationContext
    private val store = SubtitleProviderStore(app)
    private val openSubtitles = OpenSubtitlesAccount(app)
    private val providers = SubtitleProviders(app)

    suspend fun search(
        item: MediaItem,
        language: String,
        movieHash: String?,
        fileName: String?,
        chosen: List<SubtitleProvider>,
    ): DeviceSubtitleOutcome = coroutineScope {
        val sources = chosen.filter(store::isReady)
        if (sources.isEmpty()) return@coroutineScope DeviceSubtitleOutcome(emptyList(), false, null)
        val results = sources.map { provider ->
            async {
                try {
                    provider to Result.success(results(provider, item, language, movieHash, fileName))
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (failure: Throwable) {
                    provider to Result.failure(failure)
                }
            }
        }.awaitAll()
        val collected = mutableListOf<RemoteSubtitle>()
        val failures = mutableListOf<String>()
        var checkedFile = false
        for ((provider, result) in results) {
            result.fold(
                onSuccess = { matches ->
                    collected += matches
                    if (provider == SubtitleProvider.OpenSubtitles && movieHash != null) checkedFile = true
                },
                onFailure = { failures += "${provider.title}: ${it.message ?: "didn't answer."}" },
            )
        }
        DeviceSubtitleOutcome(
            OpenSubtitlesMatch.ranked(collected, fileName).take(40),
            checkedFile,
            failures.takeIf { it.isNotEmpty() }?.joinToString(" "),
        )
    }

    suspend fun download(match: RemoteSubtitle, season: Int?, episode: Int?): SubtitleFile {
        if (match.id.startsWith("opensubtitles|")) {
            return SubtitleFile(openSubtitles.download(match.id.substringAfter("|")), "srt")
        }
        return providers.download(match, season, episode)
    }

    private suspend fun results(
        provider: SubtitleProvider,
        item: MediaItem,
        language: String,
        movieHash: String?,
        fileName: String?,
    ): List<RemoteSubtitle> = when (provider) {
        SubtitleProvider.OpenSubtitles -> openSubtitles.search(item, language, movieHash, fileName).map { match ->
            match.copy(id = "opensubtitles|${match.id}", providerName = match.providerName ?: "OpenSubtitles")
        }
        else -> providers.search(provider, item, language)
    }
}
