package app.zelefin.client.evey

import app.zelefin.client.plugins.DiscoverPage
import app.zelefin.client.plugins.DiscoverQuery
import app.zelefin.client.plugins.DiscoverSection
import app.zelefin.client.plugins.RequestCatalog
import app.zelefin.client.plugins.RequestService
import app.zelefin.client.plugins.RequestTitleDetails
import app.zelefin.client.plugins.SeerrDiscoverHome
import app.zelefin.client.plugins.SeerrRequestDraft
import app.zelefin.client.plugins.SeerrServiceDetails
import app.zelefin.client.plugins.SeerrServiceServer
import app.zelefin.client.plugins.SeerrStoredRequest
import app.zelefin.client.plugins.SeerrTitle
import app.zelefin.client.plugins.SeerrTvDetails
import app.zelefin.client.plugins.SeerrUser
import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.dbl
import app.zelefin.core.int
import app.zelefin.core.objects
import app.zelefin.core.str
import java.time.LocalDate
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Evey's own request system, dressed as the request service Search and Discover already draw.
 * It takes the place of Seerr and Ombi whenever an Evey account is signed in (iOS `EveyRequestClient`).
 */
class EveyRequestCatalog(private val api: EveyApi) : RequestCatalog {
    override val service = RequestService.Evey
    override val choosesDownloadServer = false

    /** Evey is asked for a show as a whole; it has no season list to pick from. */
    override val requestsWholeShows = true

    private fun key(kind: SeerrTitle.Kind, tmdbId: Int) = "${api.baseUrl}|${kind.raw}|$tmdbId"

    private fun title(raw: JsonObject, kind: SeerrTitle.Kind, requested: Set<String>): SeerrTitle? {
        val tmdbId = raw.str("providerId")?.toIntOrNull() ?: return null
        val name = raw.str("title") ?: return null
        found[key(kind, tmdbId)] = raw
        return SeerrTitle(
            tmdbId = tmdbId,
            kind = kind,
            name = name,
            year = raw.int("year")?.takeIf { it > 0 },
            overview = raw.str("overview"),
            posterUrl = raw.str("posterUrl"),
            availability = when {
                raw.bool("inLibrary") == true -> SeerrTitle.Availability.Available
                "${kind.raw}-$tmdbId" in requested -> SeerrTitle.Availability.Pending
                else -> SeerrTitle.Availability.Missing
            },
        )
    }

    private suspend fun myRequests(): List<JsonObject> = api.get("/api/v1/media-requests").objects("items")

    /** Requests still waiting or accepted, so a title isn't offered twice. A rejected one can be asked again. */
    private fun requestedKeys(requests: List<JsonObject>): Set<String> = requests
        .filter { it.str("status") != "rejected" }
        .mapNotNull { raw ->
            val type = raw.str("mediaType") ?: return@mapNotNull null
            val id = raw.str("providerId") ?: return@mapNotNull null
            "$type-$id"
        }
        .toSet()

    private suspend fun results(term: String, kind: SeerrTitle.Kind): List<JsonObject> =
        api.get("/api/v1/media-requests/search", listOf("mediaType" to kind.raw, "query" to term)).objects("results")

    override suspend fun search(term: String): List<SeerrTitle> = coroutineScope {
        val movies = async { results(term, SeerrTitle.Kind.Movie) }
        val shows = async { results(term, SeerrTitle.Kind.Tv) }
        val requested = requestedKeys(runCatching { myRequests() }.getOrDefault(emptyList()))
        val movieTitles = movies.await().mapNotNull { title(it, SeerrTitle.Kind.Movie, requested) }
        val showTitles = shows.await().mapNotNull { title(it, SeerrTitle.Kind.Tv, requested) }
        // Alternate the two, so neither buries the other.
        (0 until maxOf(movieTitles.size, showTitles.size)).flatMap {
            listOfNotNull(movieTitles.getOrNull(it), showTitles.getOrNull(it))
        }
    }

    private suspend fun recentRequests(): List<SeerrTitle> {
        val requests = myRequests()
        val requested = requestedKeys(requests)
        return requests.mapNotNull { raw ->
            val kind = SeerrTitle.Kind.entries.firstOrNull { it.raw == raw.str("mediaType") } ?: return@mapNotNull null
            title(raw, kind, requested)
        }
    }

    /** Evey offers no trending or popular lists to request from, only what was already asked for. */
    override suspend fun discoverHome(): List<DiscoverSection> =
        SeerrDiscoverHome(recentRequests = runCatching { recentRequests() }.getOrDefault(emptyList())).sections()

    override suspend fun discover(query: DiscoverQuery, page: Int): DiscoverPage {
        val titles = if (query == DiscoverQuery.Requests && page == 1) recentRequests() else emptyList()
        return DiscoverPage(titles = titles, page = page, totalPages = 1)
    }

    override suspend fun requestStatus(title: SeerrTitle): SeerrTitle {
        if (title.availability == SeerrTitle.Availability.Available) return title
        val requested = requestedKeys(myRequests())
        return if ("${title.kind.raw}-${title.tmdbId}" in requested) title.copy(availability = SeerrTitle.Availability.Pending) else title
    }

    override suspend fun currentUser(): SeerrUser = SeerrUser(username = api.get("/api/v1/users/me").str("username"), permissions = 0)

    override suspend fun titleDetails(title: SeerrTitle): RequestTitleDetails {
        val raw = found[key(title.kind, title.tmdbId)]
        return RequestTitleDetails(
            posterUrl = title.posterUrl,
            overview = title.overview,
            releaseDate = raw?.str("releaseDate")?.take(10)?.let { runCatching { LocalDate.parse(it) }.getOrNull() },
            voteAverage = raw?.dbl("rating"),
        )
    }

    override fun webUrl(title: SeerrTitle): String? = null

    override suspend fun request(title: SeerrTitle) = submit(title.kind, title.tmdbId)

    override suspend fun request(draft: SeerrRequestDraft) = submit(draft.kind, draft.tmdbId)

    private suspend fun submit(kind: SeerrTitle.Kind, tmdbId: Int) {
        val raw = found[key(kind, tmdbId)]
        val name = raw?.str("title") ?: throw ZelefinException.server("Search for this title again, then request it.")
        api.post(
            "/api/v1/media-requests",
            buildJsonObject {
                put("mediaType", kind.raw)
                put("provider", raw.str("provider") ?: "tmdb")
                put("providerId", tmdbId.toString())
                put("title", name)
                raw.int("year")?.let { put("year", it) }
                raw.str("posterUrl")?.let { put("posterUrl", it) }
                raw.str("overview")?.let { put("overview", it) }
                raw.str("releaseDate")?.let { put("releaseDate", it) }
                raw.dbl("rating")?.let { put("rating", it) }
            },
        )
    }

    // Managing requests stays on Evey's own admin pages.

    private fun adminOnly() = ZelefinException.server("Manage requests in Evey's admin pages.")

    override suspend fun radarrServers(): List<SeerrServiceServer> = emptyList()
    override suspend fun sonarrServers(): List<SeerrServiceServer> = emptyList()
    override suspend fun radarrDetails(id: Int): SeerrServiceDetails = throw adminOnly()
    override suspend fun sonarrDetails(id: Int): SeerrServiceDetails = throw adminOnly()
    override suspend fun tvDetails(id: Int): SeerrTvDetails = SeerrTvDetails(id = id, name = null, seasons = emptyList(), mediaInfo = null, relatedVideos = null)
    override suspend fun requestDetails(id: Int): SeerrStoredRequest = throw adminOnly()
    override suspend fun approveRequest(id: Int, draft: SeerrRequestDraft) = throw adminOnly()
    override suspend fun declineRequest(id: Int, kind: SeerrTitle.Kind) = throw adminOnly()

    private companion object {
        /** What search last said about each title. A request sends these details back, and the client is made fresh for every screen. */
        val found = ConcurrentHashMap<String, JsonObject>()
    }
}
