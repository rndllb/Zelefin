import XCTest
import JellyfinAPI
@testable import Zelefin

final class SkipSegmentTests: XCTestCase {
    func testPromptShowsIntroThenOutro() {
        let intro = SkipSegment(kind: .intro, start: 10, end: 40)
        let outro = SkipSegment(kind: .outro, start: 1200, end: 1260)
        XCTAssertNil(SkipSegment.prompt(in: [intro, outro], at: 4))
        XCTAssertEqual(SkipSegment.prompt(in: [intro, outro], at: 12)?.kind, .intro)
        XCTAssertEqual(SkipSegment.prompt(in: [intro, outro], at: 12)?.title, "Skip Intro")
        XCTAssertEqual(SkipSegment.prompt(in: [intro, outro], at: 38)?.kind, .intro)
        XCTAssertNil(SkipSegment.prompt(in: [intro, outro], at: 40))
        XCTAssertEqual(SkipSegment.prompt(in: [intro, outro], at: 1210)?.kind, .outro)
        XCTAssertEqual(SkipSegment.prompt(in: [intro, outro], at: 1210)?.title, "Skip Credits")
    }

    func testRecapAndPreviewGetTheirOwnButtons() {
        let recap = SkipSegment(kind: .recap, start: 0, end: 75)
        let intro = SkipSegment(kind: .intro, start: 75, end: 110)
        let preview = SkipSegment(kind: .preview, start: 2580, end: 2640)
        XCTAssertEqual(SkipSegment.prompt(in: [intro, recap, preview], at: 5)?.title, "Skip Recap")
        XCTAssertEqual(SkipSegment.prompt(in: [intro, recap, preview], at: 80)?.title, "Skip Intro")
        XCTAssertEqual(SkipSegment.prompt(in: [intro, recap, preview], at: 2600)?.title, "Skip Preview")
    }

    func testTheIntroDBResponseBecomesSegments() throws {
        let body = Data("""
        {"tvdb_id":81189,"type":"tv","season":1,"episode":1,
         "recap":[{"start_ms":null,"end_ms":45000}],
         "intro":[{"start_ms":228566,"end_ms":246538}],
         "credits":[{"start_ms":3431000,"end_ms":null}],
         "preview":[{"start_ms":3440000,"end_ms":3441000}]}
        """.utf8)
        let segments = TheIntroDB.parse(body, runtime: 3480)
        XCTAssertEqual(segments.map(\.kind), [.recap, .intro, .outro])
        XCTAssertEqual(segments[0].start, 0)
        XCTAssertEqual(segments[1].start, 228.566, accuracy: 0.001)
        XCTAssertEqual(segments[2].end, 3480)
    }

    func testOpenEndedCreditsNeedARuntime() {
        let body = Data(#"{"credits":[{"start_ms":3431000,"end_ms":null}]}"#.utf8)
        XCTAssertTrue(TheIntroDB.parse(body, runtime: nil).isEmpty)
        XCTAssertTrue(TheIntroDB.parse(Data(#"{"error":"no submissions"}"#.utf8), runtime: 100).isEmpty)
    }

    func testTheIntroDBOnlyFillsKindsTheServerLacks() {
        let serverIntro = SkipSegment(kind: .intro, start: 60, end: 90)
        let community = [
            SkipSegment(kind: .recap, start: 0, end: 45),
            SkipSegment(kind: .intro, start: 50, end: 80),
            SkipSegment(kind: .outro, start: 1300, end: 1350),
        ]
        let merged = TheIntroDB.filling([serverIntro], from: community)
        XCTAssertEqual(merged.map(\.kind), [.recap, .intro, .outro])
        XCTAssertEqual(merged.first { $0.kind == .intro }?.start, 60)
        XCTAssertFalse(TheIntroDB.coversEveryKind(merged))
        XCTAssertTrue(TheIntroDB.coversEveryKind(merged + [SkipSegment(kind: .preview, start: 1350, end: 1380)]))
    }

    func testTheIntroDBStaysQuietUntilTheUsageLimitResets() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "TheIntroDBBlockTests"))
        defaults.removePersistentDomain(forName: "TheIntroDBBlockTests")
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(TheIntroDB.isBlocked(now: now, defaults: defaults))
        TheIntroDB.block(retryAfter: "13646", now: now, defaults: defaults)
        XCTAssertTrue(TheIntroDB.isBlocked(now: now.addingTimeInterval(13_000), defaults: defaults))
        XCTAssertFalse(TheIntroDB.isBlocked(now: now.addingTimeInterval(13_700), defaults: defaults))
        TheIntroDB.block(retryAfter: nil, now: now, defaults: defaults)
        XCTAssertTrue(TheIntroDB.isBlocked(now: now.addingTimeInterval(3_000), defaults: defaults))
        defaults.removePersistentDomain(forName: "TheIntroDBBlockTests")
    }

    func testTheIntroDBLookupURL() throws {
        let episode = TheIntroDB.Lookup(tvdbID: 81189, tmdbID: 1396, imdbID: "tt0903747", season: 1, episode: 2, durationMS: 2_901_920)
        let url = try XCTUnwrap(TheIntroDB.url(for: episode))
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(url.host, "api.theintrodb.org")
        XCTAssertEqual(items, ["tvdb_id": "81189", "tmdb_id": "1396", "imdb_id": "tt0903747", "season": "1", "episode": "2", "duration_ms": "2901920"])
        XCTAssertNil(TheIntroDB.url(for: .init()))
        let movie = try XCTUnwrap(TheIntroDB.url(for: .init(tmdbID: 603)))
        let movieItems = URLComponents(url: movie, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(movieItems.map(\.name), ["tmdb_id"])
    }

    func testProviderIDsReadTvdbAndImdb() {
        XCTAssertEqual(ProviderID.tvdb(from: ["Tvdb": "81189", "Imdb": "tt0903747"]), 81189)
        XCTAssertEqual(ProviderID.imdb(from: ["IMDb": "tt0903747"]), "tt0903747")
        XCTAssertNil(ProviderID.imdb(from: ["Imdb": "0903747"]))
        XCTAssertNil(ProviderID.tvdb(from: nil))
    }

    func testShortSegmentsAreIgnored() {
        let blip = SkipSegment(kind: .intro, start: 10, end: 11.5)
        XCTAssertNil(SkipSegment.prompt(in: [blip], at: 10.2))
    }

    func testPluginTimestampsMapCreditsToOutro() {
        let payload = IntroSkipperTimestampsResponse(
            introduction: IntroTimestampPayload(introStart: 8, introEnd: 42, valid: true),
            credits: IntroTimestampPayload(introStart: 1300, introEnd: 1360, valid: true)
        )
        let segments = payload.segments
        XCTAssertEqual(segments.map(\.kind), [.intro, .outro])
        XCTAssertEqual(segments[0].start, 8)
        XCTAssertEqual(segments[1].end, 1360)
    }

    func testInvalidPluginTimestampsAreDropped() {
        let payload = IntroTimestampPayload(introStart: 0, introEnd: 0, valid: true)
        XCTAssertNil(payload.segment(kind: .intro))
    }

    func testPluginPresenceReadsEnabledDisabledAndMissing() {
        let entries = [
            JellyfinPluginCatalog.Entry(name: "Intro Skipper", isEnabled: false),
            JellyfinPluginCatalog.Entry(name: "TheIntroDB", isEnabled: true),
            JellyfinPluginCatalog.Entry(name: "TheIntroDB", isEnabled: false),
        ]
        XCTAssertEqual(PluginPresence.of({ IntroSkipperPlugin.isInstalled(names: [$0]) }, in: entries), .disabled)
        XCTAssertEqual(PluginPresence.of({ TheIntroDBPlugin.isInstalled(names: [$0]) }, in: entries), .enabled)
        XCTAssertEqual(PluginPresence.of({ $0 == "Open Subtitles" }, in: entries), .notInstalled)
    }

    func testPluginPresenceProbeFillsInWhenCatalogIsEmpty() {
        let empty: [JellyfinPluginCatalog.Entry] = []
        XCTAssertEqual(
            PluginPresence.resolving(from: empty, matches: { IntroSkipperPlugin.isInstalled(names: [$0]) }, reachable: true),
            .enabled
        )
        XCTAssertEqual(
            PluginPresence.resolving(from: empty, matches: { IntroSkipperPlugin.isInstalled(names: [$0]) }, reachable: false),
            .notInstalled
        )
        let disabled = [JellyfinPluginCatalog.Entry(name: "Intro Skipper", isEnabled: false)]
        XCTAssertEqual(
            PluginPresence.resolving(from: disabled, matches: { IntroSkipperPlugin.isInstalled(names: [$0]) }, reachable: true),
            .disabled
        )
    }

    func testOnlyTheOtherSkipPluginIsGreyedOut() {
        XCTAssertTrue(SkipPluginChoice.isGreyedOut(.disabled, other: .enabled))
        XCTAssertTrue(SkipPluginChoice.isGreyedOut(.notInstalled, other: .enabled))
        XCTAssertFalse(SkipPluginChoice.isGreyedOut(.enabled, other: .disabled))
        XCTAssertFalse(SkipPluginChoice.isGreyedOut(.enabled, other: .enabled))
        XCTAssertFalse(SkipPluginChoice.isGreyedOut(.disabled, other: .notInstalled))
    }

    func testDetectsTheIntroDBPluginName() {
        XCTAssertTrue(TheIntroDBPlugin.isInstalled(names: ["TheIntroDB"]))
        XCTAssertTrue(TheIntroDBPlugin.isInstalled(names: ["The IntroDB"]))
        XCTAssertFalse(TheIntroDBPlugin.isInstalled(names: ["Intro Skipper"]))
        XCTAssertFalse(IntroSkipperPlugin.isInstalled(names: ["TheIntroDB"]))
    }

    func testDetectsIntroSkipperPluginNames() {
        XCTAssertTrue(IntroSkipperPlugin.isInstalled(names: ["Intro Skipper"]))
        XCTAssertTrue(IntroSkipperPlugin.isInstalled(names: ["introskipper"]))
        XCTAssertFalse(IntroSkipperPlugin.isInstalled(names: ["Playback Reporting", "Open Subtitles"]))
    }
}

final class OpenSubtitlesPluginTests: XCTestCase {
    func testDetectsOpenSubtitlesPluginNames() {
        XCTAssertTrue(OpenSubtitlesPlugin.isInstalled(names: ["Open Subtitles"]))
        XCTAssertTrue(OpenSubtitlesPlugin.isInstalled(names: ["OpenSubtitles"]))
        XCTAssertTrue(OpenSubtitlesPlugin.isInstalled(names: ["jellyfin-plugin-opensubtitles"]))
        XCTAssertFalse(OpenSubtitlesPlugin.isInstalled(names: ["Intro Skipper", "Playback Reporting"]))
    }

    func testMatchDropsMissingIDs() {
        XCTAssertNil(RemoteSubtitleMatch(RemoteSubtitleInfo(id: nil, name: "Release")))
        XCTAssertNil(RemoteSubtitleMatch(RemoteSubtitleInfo(id: "  ", name: "Release")))
    }

    func testMatchFormatsTitleAndFlags() {
        let match = RemoteSubtitleMatch(
            RemoteSubtitleInfo(
                downloadCount: 1240,
                format: "srt",
                id: "abc_srt-en-9",
                isForced: true,
                isHashMatch: true,
                isHearingImpaired: true,
                name: "Movie.2024.1080p",
                providerName: "Open Subtitles"
            )
        )
        XCTAssertEqual(match?.id, "abc_srt-en-9")
        XCTAssertEqual(match?.title, "Movie.2024.1080p")
        XCTAssertTrue(match?.isHashMatch == true)
        XCTAssertTrue(match?.detail.contains("Open Subtitles") == true)
        XCTAssertTrue(match?.detail.contains("SRT") == true)
        XCTAssertTrue(match?.detail.contains("Hash match") == true)
        XCTAssertTrue(match?.detail.contains("SDH") == true)
        XCTAssertTrue(match?.detail.contains("Forced") == true)
        XCTAssertTrue(match?.detail.contains("downloads") == true)
    }

    func testMovieHashUsesTheOpenSubtitlesChecksum() {
        let zeros = Data(count: OpenSubtitlesMatch.chunkSize)
        XCTAssertEqual(OpenSubtitlesMatch.movieHash(size: 131_072, head: zeros, tail: zeros), "0000000000020000")
        let head = Data((0..<OpenSubtitlesMatch.chunkSize).map { UInt8(($0 * 3 + 1) % 256) })
        let tail = Data((0..<OpenSubtitlesMatch.chunkSize).map { UInt8(($0 * 5 + 7) % 256) })
        XCTAssertEqual(OpenSubtitlesMatch.movieHash(size: 131_072, head: head, tail: tail), "1f20202020220000")
        XCTAssertNil(OpenSubtitlesMatch.movieHash(size: 1000, head: zeros, tail: zeros))
    }

    func testSubtitleSearchPutsTheFileMatchAndPopularReleasesFirst() {
        let file = "The Rookie - S01E01 - Pilot WEBDL-1080p.mkv"
        let hashed = RemoteSubtitleMatch(id: "hash", title: "The.Rookie.S01E01.WEBDL-1080p", detail: "Hash match", isHashMatch: true, downloadCount: 4)
        let web = RemoteSubtitleMatch(id: "web", title: "The.Rookie.S01E01.WEBDL-1080p", detail: "12 downloads", isHashMatch: false, downloadCount: 12)
        let popularHDTV = RemoteSubtitleMatch(id: "hdtv", title: "The.Rookie.S01E01.HDTV.x264-SVA", detail: "900 downloads", isHashMatch: false, downloadCount: 900)
        let otherHDTV = RemoteSubtitleMatch(id: "hdtv2", title: "The.Rookie.S01E01.HDTV.x264-OTHER", detail: "40 downloads", isHashMatch: false, downloadCount: 40)
        let ranked = OpenSubtitlesMatch.ranked([popularHDTV, otherHDTV, web, hashed], fileName: file)
        XCTAssertEqual(ranked.map(\.id), ["hash", "web", "hdtv", "hdtv2"])
        XCTAssertTrue(ranked[1].detail.contains("Likely match"))
        XCTAssertFalse(ranked[2].detail.contains("Likely match"))
    }

    func testSubtitleSourcesParseAndKeepTheEpisodeFile() throws {
        let subdl = Data("""
        {"status":true,"subtitles":[
          {"release_name":"Pack","name":"pack.zip","url":"/subtitle/pack.zip","full_season":true,"season":1,"episode":1,
           "unpack_files":[
             {"release_name":"The.Rookie.S01E01.WEBDL","name":"The.Rookie.S01E01.srt","episode":1,"season":1,"url":"/subtitle/1/e1"},
             {"release_name":"The.Rookie.S01E02.WEBDL","name":"The.Rookie.S01E02.srt","episode":2,"season":1,"url":"/subtitle/1/e2"}
           ]}
        ]}
        """.utf8)
        let subdlMatches = try SubDLClient.matches(in: subdl, season: 1, episode: 1)
        XCTAssertEqual(subdlMatches.map(\.title), ["The.Rookie.S01E01.WEBDL"])
        XCTAssertEqual(subdlMatches.first?.id, "subdl|/subtitle/1/e1")

        let subsource = Data("""
        {"data":[
          {"subtitleId":11,"releaseInfo":["The.Rookie.S01E01.WEBDL"],"downloads":9,"hearingImpaired":false},
          {"subtitleId":12,"releaseInfo":["The.Rookie.S01E02.HDTV"],"downloads":40,"hearingImpaired":false}
        ]}
        """.utf8)
        XCTAssertEqual(SubSourceClient.matches(in: subsource, season: 1, episode: 1).map(\.id), ["subsource|11"])

        let unresolved = Data("""
        {"episode":{"season":1,"number":1,"title":"N/A"},"matchingSubtitles":[
          {"subtitleId":"a","version":"HDTV","completed":true,"hearingImpaired":false,"downloadUri":"/subtitles/download/a","downloadCount":3}
        ]}
        """.utf8)
        XCTAssertTrue(SubvaultClient.matches(in: unresolved, season: 1, episode: 1).isEmpty)

        let resolved = Data("""
        {"episode":{"season":1,"number":1,"title":"Pilot"},"matchingSubtitles":[
          {"subtitleId":"a","version":"HDTV.AVS_SVA","completed":true,"hearingImpaired":false,"downloadUri":"/subtitles/download/a","downloadCount":311,"source":"Addic7ed","qualities":["720p"]}
        ]}
        """.utf8)
        let vault = SubvaultClient.matches(in: resolved, season: 1, episode: 1)
        XCTAssertEqual(vault.first?.title, "HDTV.AVS_SVA 720p")
        XCTAssertTrue(vault.first?.detail.contains("Subvault") == true)

        let shows: [[String: Any]] = [
            ["id": "wrong", "name": "Rookie", "seasons": [1]],
            ["id": "right", "name": "The Rookie", "seasons": [1, 2]],
        ]
        XCTAssertEqual(SubvaultClient.pickShow(shows, series: "The Rookie", season: 1), "right")
        XCTAssertEqual(SubtitleLanguage.subDL("pt"), "PT,BR_PT")
        XCTAssertEqual(SubtitleLanguage.subvault("pt"), ["Portuguese", "Portuguese (Brazilian)"])
    }

    func testSubtitleArchiveOpensAZipAndPrefersTheEpisode() throws {
        let zip = storedZip([
            "The.Rookie.S01E02.srt": Data("2\n00:00:01,000 --> 00:00:02,000\nLater\n".utf8),
            "The.Rookie.S01E01.srt": Data("1\n00:00:01,000 --> 00:00:02,000\nPilot\n".utf8),
        ])
        let file = try SubtitleArchive.subtitle(in: zip, season: 1, episode: 1)
        XCTAssertEqual(file.format, "srt")
        XCTAssertTrue(String(decoding: file.data, as: UTF8.self).contains("Pilot"))
    }

    func testLanguageListIncludesEnglish() {
        XCTAssertTrue(SubtitleSearchLanguage.choices.contains(where: { $0.code == "en" }))
        XCTAssertEqual(SubtitleSearchLanguage.preferred.code.isEmpty, false)
    }

    func testRemoteSubtitlesOnlyOnMoviesAndEpisodes() {
        XCTAssertTrue(item(kind: .movie).supportsRemoteSubtitles)
        XCTAssertTrue(item(kind: .episode).supportsRemoteSubtitles)
        XCTAssertFalse(item(kind: .series).supportsRemoteSubtitles)
        XCTAssertFalse(item(kind: .season).supportsRemoteSubtitles)
    }

    func testAddSubtitlesWhenPluginExists() {
        XCTAssertTrue(
            RemoteSubtitleOffer.shouldShowAddSubtitles(
                canManageSubtitles: true,
                pluginAvailable: true,
                supportsRemote: true
            )
        )
        XCTAssertFalse(
            RemoteSubtitleOffer.shouldShowAddSubtitles(
                canManageSubtitles: false,
                pluginAvailable: true,
                supportsRemote: true
            )
        )
        XCTAssertFalse(
            RemoteSubtitleOffer.shouldShowAddSubtitles(
                canManageSubtitles: true,
                pluginAvailable: false,
                supportsRemote: true
            )
        )
        XCTAssertFalse(
            RemoteSubtitleOffer.shouldShowAddSubtitles(
                canManageSubtitles: true,
                pluginAvailable: true,
                supportsRemote: false
            )
        )
    }

    func testEditSubtitlesPermissionMatchesJellyfinPolicy() {
        XCTAssertTrue(RemoteSubtitleOffer.canManageSubtitles(isAdministrator: true, enableSubtitleManagement: false))
        XCTAssertTrue(RemoteSubtitleOffer.canManageSubtitles(isAdministrator: false, enableSubtitleManagement: true))
        XCTAssertFalse(RemoteSubtitleOffer.canManageSubtitles(isAdministrator: false, enableSubtitleManagement: false))
    }

    func testOpenSubtitlesVisibleWhenPluginCatalogIsHidden() {
        XCTAssertTrue(
            RemoteSubtitleOffer.pluginAvailable(
                listed: true,
                catalogNames: ["Open Subtitles"],
                canManageSubtitles: true,
                canListPlugins: true
            )
        )
        XCTAssertFalse(
            RemoteSubtitleOffer.pluginAvailable(
                listed: false,
                catalogNames: ["Intro Skipper"],
                canManageSubtitles: true,
                canListPlugins: true
            )
        )
        XCTAssertFalse(
            RemoteSubtitleOffer.pluginAvailable(
                listed: false,
                catalogNames: [],
                canManageSubtitles: true,
                canListPlugins: true
            )
        )
        XCTAssertTrue(
            RemoteSubtitleOffer.pluginAvailable(
                listed: false,
                catalogNames: [],
                canManageSubtitles: true,
                canListPlugins: false
            )
        )
        XCTAssertFalse(
            RemoteSubtitleOffer.pluginAvailable(
                listed: false,
                catalogNames: [],
                canManageSubtitles: false,
                canListPlugins: false
            )
        )
    }

    func testDetailRefreshesMovieOrMatchingEpisode() {
        XCTAssertTrue(
            SubtitleCatalogRefresh.shouldRefreshDetail(
                detailItemID: "movie-1",
                episodeIDs: [],
                savedItemID: "movie-1"
            )
        )
        XCTAssertTrue(
            SubtitleCatalogRefresh.shouldRefreshDetail(
                detailItemID: "show-1",
                episodeIDs: ["ep-1", "ep-2"],
                savedItemID: "ep-2"
            )
        )
        XCTAssertFalse(
            SubtitleCatalogRefresh.shouldRefreshDetail(
                detailItemID: "movie-1",
                episodeIDs: [],
                savedItemID: "movie-2"
            )
        )
    }

    private func item(kind: MediaKind) -> MediaItem {
        MediaItem(
            id: "1",
            name: "Title",
            kind: kind,
            overview: nil,
            year: 2024,
            runtime: nil,
            officialRating: nil,
            genres: [],
            seriesName: nil,
            seasonIndex: nil,
            episodeIndex: nil,
            playbackPosition: 0,
            unplayedCount: nil,
            isPlayed: false,
            primaryImageTag: nil,
            thumbImageTag: nil,
            backdropImageTag: nil,
            backdropImageTags: [],
            logoImageTag: nil,
            parentBackdropItemID: nil,
            parentThumbItemID: nil,
            parentThumbImageTag: nil,
            parentLogoItemID: nil,
            parentLogoImageTag: nil,
            seriesThumbImageTag: nil,
            seriesID: nil,
            imageItemID: nil,
            queueKind: .nextUp,
            videoRange: .sdr,
            audioFormat: .unknown
        )
    }
}

final class SeerrTitleTests: XCTestCase {
    func testAvailabilityMapsSeerrStatus() {
        XCTAssertEqual(SeerrTitle.Availability(status: 5), .available)
        XCTAssertEqual(SeerrTitle.Availability(status: 2), .pending)
        XCTAssertEqual(SeerrTitle.Availability(status: 3), .processing)
        XCTAssertEqual(SeerrTitle.Availability(status: nil), .missing)
        XCTAssertTrue(SeerrTitle.Availability(status: 5).isOnServer)
        XCTAssertTrue(SeerrTitle.Availability(status: 4).isOnServer)
        XCTAssertTrue(SeerrTitle.Availability(status: 2).isRequested)
        XCTAssertTrue(SeerrTitle.Availability(status: nil).buttonTitle == "Request")
    }

    func testSearchResultIgnoresPeople() {
        let person = SeerrSearchResult(
            id: 1,
            mediaType: "person",
            title: nil,
            name: "Actor",
            releaseDate: nil,
            firstAirDate: nil,
            overview: nil,
            posterPath: nil,
            mediaInfo: nil
        )
        XCTAssertNil(SeerrClient.title(from: person))
    }

    func testSearchResultMapsMovie() {
        let movie = SeerrSearchResult(
            id: 27205,
            mediaType: "movie",
            title: "Inception",
            name: nil,
            releaseDate: "2010-07-16",
            firstAirDate: nil,
            overview: "A thief.",
            posterPath: "/poster.jpg",
            mediaInfo: SeerrMediaInfo(status: nil)
        )
        let title = SeerrClient.title(from: movie)
        XCTAssertEqual(title?.name, "Inception")
        XCTAssertEqual(title?.year, 2010)
        XCTAssertEqual(title?.kind, .movie)
        XCTAssertTrue(title?.canRequest == true)
        XCTAssertEqual(title?.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w342/poster.jpg")
    }

    func testJellyfinCatalogMatchesTmdbIDs() {
        let catalog = JellyfinTmdbCatalog(movieIDs: [27205], seriesIDs: [1396])
        let movie = SeerrTitle(
            tmdbID: 27205,
            kind: .movie,
            name: "Inception",
            year: 2010,
            overview: nil,
            posterURL: nil,
            availability: .missing
        )
        let other = SeerrTitle(
            tmdbID: 1,
            kind: .movie,
            name: "Unknown",
            year: nil,
            overview: nil,
            posterURL: nil,
            availability: .missing
        )
        XCTAssertTrue(movie.isInJellyfin(catalog: catalog))
        XCTAssertFalse(other.isInJellyfin(catalog: catalog))
        XCTAssertTrue(
            SeerrTitle(
                tmdbID: 10,
                kind: .movie,
                name: "On Server",
                year: nil,
                overview: nil,
                posterURL: nil,
                availability: .available
            ).isInJellyfin(catalog: JellyfinTmdbCatalog())
        )
    }

    func testReadsTmdbProviderIDCaseInsensitively() {
        XCTAssertEqual(JellyfinTmdbCatalog.tmdbID(from: ["Tmdb": "27205"]), 27205)
        XCTAssertEqual(JellyfinTmdbCatalog.tmdbID(from: ["tmdb": "1396"]), 1396)
        XCTAssertEqual(JellyfinTmdbCatalog.tmdbID(from: ["TheMovieDb": "550"]), 550)
        XCTAssertNil(JellyfinTmdbCatalog.tmdbID(from: ["Imdb": "tt1375666"]))
    }

    func testReadsImdbProviderID() {
        XCTAssertEqual(JellyfinTmdbCatalog.imdbID(from: ["Imdb": "tt1375666"]), "tt1375666")
        XCTAssertEqual(JellyfinTmdbCatalog.imdbID(from: ["imdb": "1375666"]), "tt1375666")
        XCTAssertNil(JellyfinTmdbCatalog.imdbID(from: ["Tmdb": "27205"]))
    }

    func testDecodesSeerrRelatedVideos() throws {
        let json = Data("""
        {
          "id": 1396,
          "relatedVideos": [
            {
              "url": "https://youtube.com/watch?v=YoHD9XEInc0",
              "site": "YouTube",
              "key": "YoHD9XEInc0",
              "name": "Official Trailer",
              "size": 1080,
              "type": "Trailer"
            }
          ]
        }
        """.utf8)
        let details = try JSONDecoder().decode(SeerrTvDetails.self, from: json)
        XCTAssertEqual(details.relatedVideos?.count, 1)
        XCTAssertEqual(details.relatedVideos?.first?.key, "YoHD9XEInc0")
    }

    func testCookieParsesConnectSid() {
        let cookie = SeerrCookie.parse(
            setCookie: "connect.sid=s%3Aabc.signature; Path=/; HttpOnly; SameSite=Lax"
        )
        XCTAssertEqual(cookie?.name, "connect.sid")
        XCTAssertEqual(cookie?.value, "s:abc.signature")
    }

    func testCookieHeaderUsesSession() {
        let session = SeerrSession(cookieName: "connect.sid", cookieValue: "s:abc.signature", displayName: "Avery")
        let header = SeerrCookie.header(session: session, url: URL(string: "https://seerr.example.com")!)
        XCTAssertTrue(header.contains("connect.sid="))
        XCTAssertTrue(header.contains("abc.signature"))
    }

    func testJellyfinBodyIsUsernameAndPasswordOnly() {
        let body = SeerrClient.jellyfinBody(username: "Avery", password: "secret")
        XCTAssertEqual(body["username"] as? String, "Avery")
        XCTAssertEqual(body["password"] as? String, "secret")
        XCTAssertNil(body["hostname"])
        XCTAssertNil(body["accessToken"])
    }

    func testUserDisplayPrefersUsername() {
        let user = SeerrUser(
            id: 1,
            email: "hey@itsme.com",
            username: "Avery",
            displayName: nil,
            jellyfinUsername: "jelly",
            plexUsername: nil
        )
        XCTAssertEqual(user.displayLabel, "Avery")
    }

    func testPreferredCookiePicksConnectSid() {
        let other = HTTPCookie(properties: [
            .domain: "seerr.example.com",
            .path: "/",
            .name: "other",
            .value: "nope"
        ])!
        let sid = HTTPCookie(properties: [
            .domain: "seerr.example.com",
            .path: "/",
            .name: "connect.sid",
            .value: "s:abc.signature"
        ])!
        let cookie = SeerrCookie.preferred(from: [other, sid])
        XCTAssertEqual(cookie?.name, "connect.sid")
        XCTAssertEqual(cookie?.value, "s:abc.signature")
    }
}

final class SeerrRequestTests: XCTestCase {
    func testPreferredServerUsesMatchingDefault() {
        let hd = SeerrServiceServer(id: 1, name: "HD", is4k: false, isDefault: true, activeDirectory: "/tv")
        let uhd = SeerrServiceServer(id: 2, name: "UHD", is4k: true, isDefault: true, activeDirectory: "/tv-4k")
        let extraHD = SeerrServiceServer(id: 3, name: "Backup", is4k: false, isDefault: false)
        XCTAssertEqual(SeerrRequestDefaults.preferredServer(from: [hd, uhd, extraHD], is4k: false)?.id, 1)
        XCTAssertEqual(SeerrRequestDefaults.preferredServer(from: [hd, uhd, extraHD], is4k: true)?.id, 2)
    }

    func testPreferredServerFallsBackToFirstMatchingQuality() {
        let hd = SeerrServiceServer(id: 1, name: "HD", is4k: false, isDefault: false)
        let uhd = SeerrServiceServer(id: 2, name: "UHD", is4k: true, isDefault: false)
        XCTAssertEqual(SeerrRequestDefaults.preferredServer(from: [uhd, hd], is4k: false)?.id, 1)
        XCTAssertEqual(SeerrRequestDefaults.preferredServer(from: [hd], is4k: true)?.id, 1)
    }

    func testMovieDraftOmitsSeasonsAndUsesDefaults() {
        let draft = SeerrRequestDraft(
            kind: .movie,
            tmdbID: 27205,
            is4k: false,
            serverID: 1,
            profileID: 6,
            rootFolder: "/movies"
        )
        let body = draft.jsonObject
        XCTAssertEqual(body["mediaType"] as? String, "movie")
        XCTAssertEqual(body["mediaId"] as? Int, 27205)
        XCTAssertEqual(body["is4k"] as? Bool, false)
        XCTAssertEqual(body["serverId"] as? Int, 1)
        XCTAssertEqual(body["profileId"] as? Int, 6)
        XCTAssertEqual(body["rootFolder"] as? String, "/movies")
        XCTAssertNil(body["seasons"])
        XCTAssertNil(body["languageProfileId"])
    }

    func testTVDraftSendsSelectedSeasons() {
        let draft = SeerrRequestDraft(
            kind: .tv,
            tmdbID: 1396,
            seasons: .numbers([1, 2, 5]),
            is4k: true,
            serverID: 2,
            profileID: 8,
            rootFolder: "/tv-4k",
            languageProfileID: 1
        )
        let body = draft.jsonObject
        XCTAssertEqual(body["mediaType"] as? String, "tv")
        XCTAssertEqual(body["seasons"] as? [Int], [1, 2, 5])
        XCTAssertEqual(body["is4k"] as? Bool, true)
        XCTAssertEqual(body["languageProfileId"] as? Int, 1)
    }

    func testTVDraftCanRequestAllSeasons() {
        let draft = SeerrRequestDraft(kind: .tv, tmdbID: 1396, seasons: .all)
        XCTAssertEqual(draft.jsonObject["seasons"] as? String, "all")
    }

    func testOccupiedSeasonUses4KStatus() {
        let season = SeerrMediaSeason(seasonNumber: 2, status: 5, status4k: 1)
        XCTAssertTrue(season.isOccupied(is4k: false))
        XCTAssertFalse(season.isOccupied(is4k: true))
    }

    func testPartialTitlesCanBeRequested() {
        XCTAssertTrue(SeerrTitle.Availability(status: 4).canRequest)
        XCTAssertEqual(SeerrTitle.Availability(status: 4).buttonTitle, "Request More")
        XCTAssertFalse(SeerrTitle.Availability(status: 5).canRequest)
    }

    func testServiceDetailsDecodeProfilesAndDrive() throws {
        let json = """
        {
          "server": {
            "id": 0,
            "name": "Radarr",
            "is4k": false,
            "isDefault": true,
            "activeProfileId": 6,
            "activeDirectory": "/mnt/movies"
          },
          "profiles": [{ "id": 6, "name": "HD-1080p" }, { "id": 8, "name": "Ultra-HD" }],
          "rootFolders": [{ "id": 1, "path": "/mnt/movies", "freeSpace": 500000000000 }]
        }
        """.data(using: .utf8)!
        let details = try JSONDecoder().decode(SeerrServiceDetails.self, from: json)
        XCTAssertEqual(details.server.activeProfileId, 6)
        XCTAssertEqual(details.server.activeDirectory, "/mnt/movies")
        XCTAssertEqual(details.profiles.map(\.name), ["HD-1080p", "Ultra-HD"])
        XCTAssertEqual(details.rootFolders.first?.path, "/mnt/movies")
        XCTAssertTrue(details.rootFolders.first?.pickerTitle.contains("free") == true)
        XCTAssertEqual(
            SeerrRequestDefaults.preferredServer(from: [details.server], is4k: false)?.activeDirectory,
            "/mnt/movies"
        )
    }
}

final class SeerrDiscoverTests: XCTestCase {
    func testDiscoverPathsMatchSeerr() {
        XCTAssertEqual(SeerrDiscoverQuery.trending.path, "api/v1/discover/trending")
        XCTAssertEqual(SeerrDiscoverQuery.popularMovies.path, "api/v1/discover/movies")
        XCTAssertEqual(SeerrDiscoverQuery.upcomingMovies.path, "api/v1/discover/movies/upcoming")
        XCTAssertEqual(SeerrDiscoverQuery.popularTV.path, "api/v1/discover/tv")
        XCTAssertEqual(SeerrDiscoverQuery.upcomingTV.path, "api/v1/discover/tv/upcoming")
        XCTAssertEqual(SeerrDiscoverQuery.movieGenre(id: 28, name: "Action").path, "api/v1/discover/movies/genre/28")
        XCTAssertEqual(SeerrDiscoverQuery.tvGenre(id: 18, name: "Drama").path, "api/v1/discover/tv/genre/18")
        XCTAssertEqual(SeerrDiscoverQuery.studio(id: 2, name: "Disney").path, "api/v1/discover/movies/studio/2")
        XCTAssertEqual(SeerrDiscoverQuery.network(id: 213, name: "Netflix").path, "api/v1/discover/tv/network/213")
        XCTAssertEqual(SeerrDiscoverQuery.requests.path, "api/v1/request")
    }

    func testMovieDetailsWithoutMediaTypeStillMap() {
        let payload = SeerrSearchResult(
            id: 550,
            mediaType: nil,
            title: "Fight Club",
            name: nil,
            releaseDate: "1999-10-15",
            firstAirDate: nil,
            overview: nil,
            posterPath: "/poster.jpg",
            mediaInfo: nil
        )
        let title = SeerrClient.title(from: payload, defaultKind: .movie)
        XCTAssertEqual(title?.kind, .movie)
        XCTAssertEqual(title?.name, "Fight Club")
        XCTAssertEqual(title?.year, 1999)
    }

    func testGenreSliderUsesFirstBackdrop() throws {
        let json = """
        [{ "id": 28, "name": "Action", "backdrops": ["/a.jpg", "/b.jpg"] }]
        """.data(using: .utf8)!
        let genres = try JSONDecoder().decode([SeerrGenreSliderItem].self, from: json)
        XCTAssertEqual(genres.first?.name, "Action")
        XCTAssertEqual(genres.first?.imageURL?.absoluteString, "https://image.tmdb.org/t/p/w780/a.jpg")
    }

    func testRequestListReadsTMDBAndType() throws {
        let json = """
        {
          "pageInfo": { "page": 1, "pages": 3, "results": 40 },
          "results": [{
            "id": 9,
            "media": { "tmdbId": 1396, "mediaType": "tv", "status": 2 }
          }]
        }
        """.data(using: .utf8)!
        let page = try JSONDecoder().decode(SeerrRequestListResponse.self, from: json)
        XCTAssertEqual(page.pageInfo?.pages, 3)
        XCTAssertEqual(page.results.first?.media.tmdbId, 1396)
        XCTAssertEqual(page.results.first?.media.mediaType, "tv")
    }

    func testRequestListReadsRequester() throws {
        let json = """
        {
          "pageInfo": { "page": 1, "pages": 1, "results": 1 },
          "results": [{
            "id": 9,
            "media": { "tmdbId": 27205, "mediaType": "movie", "status": 2 },
            "requestedBy": {
              "id": 1,
              "email": "randall@example.com",
              "username": "Avery",
              "jellyfinUsername": "Avery"
            }
          }]
        }
        """.data(using: .utf8)!
        let page = try JSONDecoder().decode(SeerrRequestListResponse.self, from: json)
        XCTAssertEqual(page.results.first?.requestedBy?.requestLabel, "Avery")
        XCTAssertEqual(page.results.first?.id, 9)
    }

    func testRequestLabelPrefersUsernameOverEmail() {
        let user = SeerrUser(
            id: 1,
            email: "hide@example.com",
            username: "Alex",
            displayName: nil,
            jellyfinUsername: nil,
            plexUsername: nil
        )
        XCTAssertEqual(user.requestLabel, "Alex")
        XCTAssertNil(SeerrUser().requestLabel)
    }

    func testStudiosAndNetworksMatchSeerr() {
        XCTAssertEqual(SeerrCompany.studios.first?.name, "Disney")
        XCTAssertEqual(SeerrCompany.studios.first?.id, 2)
        XCTAssertEqual(SeerrCompany.networks.first?.name, "Netflix")
        XCTAssertEqual(SeerrCompany.networks.first?.id, 213)
        XCTAssertEqual(SeerrCompany.studios.first?.query.path, "api/v1/discover/movies/studio/2")
        XCTAssertEqual(SeerrCompany.networks.first?.query.path, "api/v1/discover/tv/network/213")
    }

    func testHomeHidesUntilRowsLoad() {
        XCTAssertTrue(SeerrDiscoverHome().isEmpty)
        var home = SeerrDiscoverHome()
        home.trending = [
            SeerrTitle(tmdbID: 1, kind: .movie, name: "Dune", year: 2021, overview: nil, posterURL: nil, availability: .missing)
        ]
        XCTAssertFalse(home.isEmpty)
        home.markRequested(home.trending[0])
        XCTAssertEqual(home.trending[0].availability, .pending)
    }
}

final class SeerrSessionPersistenceTests: XCTestCase {
    func testRelaunchDoesNotClearSeerr() {
        XCTAssertFalse(PluginSettings.shouldClearSession(switchingFrom: nil, to: "ada", ownerAccountID: nil))
        XCTAssertFalse(PluginSettings.shouldClearSession(switchingFrom: "ada", to: "ada", ownerAccountID: "ada"))
    }

    func testUpdateKeepsSeerrForTheSameUser() {
        XCTAssertFalse(PluginSettings.shouldClearSession(switchingFrom: nil, to: "ada", ownerAccountID: "ada"))
    }

    func testSwitchingJellyfinUserClearsSeerr() {
        XCTAssertTrue(PluginSettings.shouldClearSession(switchingFrom: "ada", to: "bob", ownerAccountID: "ada"))
    }

    func testSigningInAsADifferentUserAfterSignOutClearsSeerr() {
        XCTAssertTrue(PluginSettings.shouldClearSession(switchingFrom: nil, to: "bob", ownerAccountID: "ada"))
    }

    func testUnauthorizedIsDistinctFromAServerError() {
        XCTAssertTrue(ZelefinError.seerrUnauthorized.isSeerrUnauthorized)
        XCTAssertFalse(ZelefinError.server("Seerr is unreachable.").isSeerrUnauthorized)
    }
}

final class PlaybackLanguageTests: XCTestCase {
    func testMatchesEnglishVariants() {
        XCTAssertTrue(PlaybackLanguage.matches("eng", preference: "en"))
        XCTAssertTrue(PlaybackLanguage.matches("en-US", preference: "en"))
        XCTAssertTrue(PlaybackLanguage.matches("en", preference: "eng"))
        XCTAssertFalse(PlaybackLanguage.matches("ja", preference: "en"))
    }

    func testSubtitleOffUsesDisabledIndex() {
        let tracks = [
            MediaTrack(id: 2, kind: .subtitle, language: "en", title: "English", codec: "srt", isSelected: true, isDefault: true)
        ]
        XCTAssertEqual(PlaybackLanguage.subtitleIndex(in: tracks, preference: PlaybackLanguage.offCode), -1)
        XCTAssertEqual(PlaybackLanguage.subtitleIndex(in: tracks, preference: "en"), 2)
    }

    func testAlwaysTurnsSubtitlesOnWithoutPreferredLanguage() {
        let tracks = [
            MediaTrack(id: 2, kind: .subtitle, language: "eng", title: "English", codec: "srt", isSelected: false, isDefault: false),
            MediaTrack(id: 3, kind: .subtitle, language: "spa", title: "Spanish", codec: "srt", isSelected: false, isDefault: false)
        ]
        XCTAssertEqual(
            PlaybackLanguage.startingSubtitleIndex(
                in: tracks,
                serverIndex: nil,
                mode: .always,
                preferredLanguage: "",
                audioLanguage: "eng",
                preferSDH: false,
                deviceLanguage: "en"
            ),
            2
        )
        XCTAssertNil(
            PlaybackLanguage.startingSubtitleIndex(
                in: tracks,
                serverIndex: nil,
                mode: .default,
                preferredLanguage: "",
                audioLanguage: "eng",
                preferSDH: false,
                deviceLanguage: "en"
            )
        )
        XCTAssertNil(
            PlaybackLanguage.startingSubtitleIndex(
                in: tracks,
                serverIndex: nil,
                mode: .always,
                preferredLanguage: "",
                audioLanguage: "eng",
                preferSDH: false,
                deviceLanguage: "en",
                forcedByUser: true
            )
        )
    }

    func testAudioPrefersMatchingLanguage() {
        let tracks = [
            MediaTrack(id: 1, kind: .audio, language: "ja", title: "Japanese", codec: "aac", isSelected: true, isDefault: true),
            MediaTrack(id: 2, kind: .audio, language: "en", title: "English", codec: "aac", isSelected: false, isDefault: false)
        ]
        XCTAssertEqual(PlaybackLanguage.audioIndex(in: tracks, preference: "en"), 2)
        XCTAssertEqual(PlaybackLanguage.audioIndex(in: tracks, preference: PlaybackLanguage.automaticCode), 1)
    }
}

final class ZelefinPluginCatalogTests: XCTestCase {
    func testInsertsRepositoryOnce() {
        let first = ZelefinPluginCatalog.insertingCatalog(into: [])
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.url, ZelefinPluginCatalog.repositoryURL)
        XCTAssertEqual(ZelefinPluginCatalog.insertingCatalog(into: first).count, 1)
    }

    func testRepositoryURLMatchIgnoresTrailingSlash() {
        XCTAssertTrue(ZelefinPluginCatalog.urlsMatch(
            ZelefinPluginCatalog.repositoryURL + "/",
            ZelefinPluginCatalog.repositoryURL
        ))
    }
}

final class FirstRunSetupStoreTests: XCTestCase {
    func testMarksAccountComplete() {
        let id = "test.example|\(UUID().uuidString)"
        XCTAssertFalse(FirstRunSetupStore.hasCompleted(accountID: id))
        FirstRunSetupStore.markCompleted(accountID: id)
        XCTAssertTrue(FirstRunSetupStore.hasCompleted(accountID: id))
        UserDefaults.standard.removeObject(forKey: "zelefin.setup.completed." + id)
    }
}

final class ZelefinLogTests: XCTestCase {
    func testSecretsNeverReachTheLog() {
        let line = ZelefinLog.redact(
            #"GET host/Videos/1/stream?api_key=abc123&Static=true X-Emby-Token=tok9 Authorization: Bearer eyJhbGciOi.x.y MediaBrowser Client="Zelefin", Token="sekret" {"Username":"Avery","Pw":"pw-4471","password":"hunter2"}"#
        )
        for secret in ["abc123", "tok9", "eyJhbGciOi", "sekret", "pw-4471", "hunter2"] {
            XCTAssertFalse(line.contains(secret), "\(secret) leaked: \(line)")
        }
        XCTAssertTrue(line.contains("Static=true"))
        XCTAssertTrue(line.contains("Avery"))
    }

    func testLinesParseIntoTheirParts() {
        let line = LogLine(index: 0, raw: "2026-11-01 08:41:03.120 WARN [Network] GET host/Items → 404")
        XCTAssertEqual(line.level, .warning)
        XCTAssertEqual(line.category, "Network")
        XCTAssertEqual(line.message, "GET host/Items → 404")
        XCTAssertEqual(line.time, "11-01 08:41:03")
    }
}

final class RequestTitleDetailsTests: XCTestCase {
    func testTMDBLogoPrefersTheBestEnglishOne() throws {
        let json = """
        {"logos": [
          {"file_path": "/fr.png", "iso_639_1": "fr", "vote_average": 9},
          {"file_path": "/mark.png", "iso_639_1": null, "vote_average": 8},
          {"file_path": "/en-low.png", "iso_639_1": "en", "vote_average": 3},
          {"file_path": "/en-high.png", "iso_639_1": "en", "vote_average": 5.5}
        ]}
        """.data(using: .utf8)!
        let logos = try JSONDecoder().decode(TMDBImages.self, from: json).logos ?? []
        XCTAssertEqual(TMDBLogos.best(logos)?.filePath, "/en-high.png")
        XCTAssertEqual(TMDBLogos.best(logos.filter { $0.language != "en" })?.filePath, "/mark.png")
        XCTAssertNil(TMDBLogos.best([]))
    }

    func testReleaseDaysReadAsTheSameLocalDay() throws {
        let date = try XCTUnwrap(RequestTitleDetails.date("2021-09-15T00:00:00Z"))
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        XCTAssertEqual(parts.year, 2021)
        XCTAssertEqual(parts.month, 9)
        XCTAssertEqual(parts.day, 15)
        XCTAssertNil(RequestTitleDetails.date("0001-01-01T00:00:00Z"))
        XCTAssertNil(RequestTitleDetails.date(nil))
    }

    func testFactsFollowTheLibraryPageOrder() {
        let details = RequestTitleDetails(
            runtimeMinutes: 155,
            seasonCount: 2,
            studio: "HBO",
            studioLabel: "Network",
            voteAverage: 7.205,
            creators: ["Diane Ademu-John"]
        )
        XCTAssertEqual(details.facts.map(\.label), ["Run Time", "Seasons", "Created By", "Network", "TMDB Rating"])
        XCTAssertEqual(details.facts.first?.value, "2 hr 35 min")
        XCTAssertEqual(details.facts.last?.value, "7.2 / 10")
    }

    func testTrailersComeBeforeOtherVideosAndOnlyFromYouTube() {
        let videos = [
            RequestVideo(key: "a", name: "Behind the Scenes", type: "Featurette", site: "YouTube"),
            RequestVideo(key: "b", name: "Final Trailer", type: "Trailer", site: "YouTube"),
            RequestVideo(key: "c", name: "Elsewhere", type: "Trailer", site: "Vimeo")
        ].compactMap { $0 }
        XCTAssertEqual(RequestTitleDetails(videos: videos).trailers.map(\.key), ["b", "a"])
        XCTAssertEqual(videos.first?.watchURL?.absoluteString, "https://www.youtube.com/watch?v=a")
    }
}

final class JellyfinTmdbCatalogItemTests: XCTestCase {
    func testDiscoverTitlesFindTheirLibraryItem() {
        let catalog = JellyfinTmdbCatalog(movieItems: [438631: "dune-movie"], seriesItems: [1399: "got-series"])
        let dune = SeerrTitle(tmdbID: 438631, kind: .movie, name: "Dune", availability: .available)
        let got = SeerrTitle(tmdbID: 1399, kind: .tv, name: "Game of Thrones", availability: .available)
        let sameIDWrongKind = SeerrTitle(tmdbID: 1399, kind: .movie, name: "Other", availability: .missing)
        XCTAssertEqual(catalog.itemID(for: dune), "dune-movie")
        XCTAssertEqual(catalog.itemID(for: got), "got-series")
        XCTAssertNil(catalog.itemID(for: sameIDWrongKind))
        XCTAssertTrue(catalog.contains(got))
    }
}

final class MediaVersionTests: XCTestCase {
    func testChoosingAnotherVersionForgetsTrackPicks() {
        var options = PlaybackLaunchOptions(audioIndex: 2, subtitleIndex: 5, subtitlesDisabled: true, mediaSourceID: "a")
        options.chooseVersion("a")
        XCTAssertEqual(options.audioIndex, 2)
        options.chooseVersion("b")
        XCTAssertEqual(options.mediaSourceID, "b")
        XCTAssertNil(options.audioIndex)
        XCTAssertNil(options.subtitleIndex)
        XCTAssertTrue(options.subtitlesDisabled)
    }

    func testAddonSourcesAreNamedByRelease() {
        let streams = [
            MediaStream(codec: "hevc", height: 2160, type: .video, videoRangeType: .dovi, width: 3840),
            MediaStream(channels: 6, codec: "eac3", displayTitle: "English - Dolby Digital Plus + Dolby Atmos", language: "eng", type: .audio),
            MediaStream(channels: 6, codec: "ac3", language: "fre", type: .audio)
        ]
        let versions = ItemMapper.versions(from: [
            MediaSourceInfo(id: "a", mediaStreams: streams, name: "[RD+] Torrentio\n4k", path: "/remux/x/VisionQuest.S01E01.2160p.DV", size: 5_300_000_000),
            MediaSourceInfo(id: "b", name: "[RD download] Torrentio\n4k", path: "/remux/6c1043dd-54c8-5ab3-b094-86f8dd58b6b0")
        ])
        XCTAssertEqual(versions.map(\.title), ["VisionQuest.S01E01.2160p.DV", "[RD download] Torrentio · 4k"])
        XCTAssertEqual(versions[0].detail, "[RD+] Torrentio · 5.3 GB · 4K HEVC · Dolby Vision · Atmos · English, French")
        XCTAssertNil(versions[1].detail)
    }

    func testLibraryVersionsKeepTheirNames() {
        let versions = ItemMapper.versions(from: [
            MediaSourceInfo(id: "a", name: "2160p", path: "/movies/Dune - 2160p.mkv"),
            MediaSourceInfo(id: "b", name: "1080p", path: "/movies/Dune - 1080p.mkv"),
            MediaSourceInfo(id: "c", path: "/movies/Dune - Directors Cut.mkv"),
            MediaSourceInfo(container: "mkv", id: "d")
        ])
        XCTAssertEqual(versions.map(\.title), ["2160p", "1080p", "Dune - Directors Cut", "MKV"])
    }
}

/// A zip of stored entries, enough to exercise the subtitle unpacker.
private func storedZip(_ files: [String: Data]) -> Data {
    var local = Data()
    var central = Data()
    for (name, payload) in files.sorted(by: { $0.key < $1.key }) {
        let nameData = Data(name.utf8)
        let offset = UInt32(local.count)
        local.append(contentsOf: [0x50, 0x4b, 0x03, 0x04, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        local.append(contentsOf: [0, 0, 0, 0])
        local.append(le32(UInt32(payload.count)))
        local.append(le32(UInt32(payload.count)))
        local.append(le16(UInt16(nameData.count)))
        local.append(contentsOf: [0, 0])
        local.append(nameData)
        local.append(payload)
        central.append(contentsOf: [0x50, 0x4b, 0x01, 0x02, 20, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        central.append(contentsOf: [0, 0, 0, 0])
        central.append(le32(UInt32(payload.count)))
        central.append(le32(UInt32(payload.count)))
        central.append(le16(UInt16(nameData.count)))
        central.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        central.append(le32(offset))
        central.append(nameData)
    }
    var end = Data([0x50, 0x4b, 0x05, 0x06, 0, 0, 0, 0])
    end.append(le16(UInt16(files.count)))
    end.append(le16(UInt16(files.count)))
    end.append(le32(UInt32(central.count)))
    end.append(le32(UInt32(local.count)))
    end.append(contentsOf: [0, 0])
    return local + central + end
}

private func le16(_ value: UInt16) -> Data {
    Data([UInt8(value & 0xff), UInt8(value >> 8)])
}

private func le32(_ value: UInt32) -> Data {
    Data([
        UInt8(value & 0xff),
        UInt8((value >> 8) & 0xff),
        UInt8((value >> 16) & 0xff),
        UInt8((value >> 24) & 0xff),
    ])
}
