import XCTest
import JellyfinAPI
@testable import Zelefin

final class PlaybackPipelineTests: XCTestCase {
    func testMP4DirectPlayUsesAppleNativeWhenNativePlayerIsOn() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/stream.mp4?static=true")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertEqual(PlaybackPipelineResolver.pipeline(url: url, method: .directPlay), .appleNative)
        XCTAssertFalse(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mp4",
                videoCodec: "h264"
            )
        )
    }

    func testHLSRemuxUsesAppleNative() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/master.m3u8?DeviceId=abc")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertEqual(PlaybackPipelineResolver.pipeline(url: url, method: .remux), .appleNative)
        XCTAssertEqual(PlaybackPipelineResolver.pipeline(url: url, method: .transcode), .appleNative)
        XCTAssertFalse(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(url: url, method: .remux)
        )
    }

    func testHLSRemuxUsesMPVWhenNativePlayerIsOff() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/master.m3u8?DeviceId=abc")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(url: url, method: .remux, usesNativePlayer: false),
            .mpv
        )
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(url: url, method: .transcode, usesNativePlayer: false),
            .mpv
        )
        XCTAssertFalse(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .remux,
                usesNativePlayer: false
            )
        )
    }

    func testFMP4HLSIsForcedWhenNativePlayerIsOff() {
        XCTAssertTrue(PlaybackPreferences.usesFMP4HLS(nativePlayer: false, preferFMP4: false))
        XCTAssertTrue(PlaybackPreferences.usesFMP4HLS(nativePlayer: false, preferFMP4: true))
        XCTAssertTrue(PlaybackPreferences.usesFMP4HLS(nativePlayer: true, preferFMP4: true))
        XCTAssertFalse(PlaybackPreferences.usesFMP4HLS(nativePlayer: true, preferFMP4: false))
    }

    func testMKVDirectPlayRemuxesForNativePlayer() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/stream.mkv?static=true")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertTrue(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mkv"
            )
        )
        XCTAssertEqual(PlaybackPipelineResolver.pipeline(url: url, method: .directPlay), .mpv)
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(url: url, method: .directPlay, usesNativePlayer: false),
            .mpv
        )
        XCTAssertFalse(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mkv",
                usesNativePlayer: false
            )
        )
    }

    func testMPEG4InMP4RemuxesForNativePlayer() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/stream.mp4?static=true")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertTrue(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mp4",
                videoCodec: "mpeg4"
            )
        )
        XCTAssertTrue(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mp4",
                videoCodec: "mpeg2video"
            )
        )
    }

    func testH264InMP4OpensNatively() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/stream.mp4?static=true")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(url: url, method: .directPlay, container: "mp4", videoCodec: "h264"),
            .appleNative
        )
        XCTAssertFalse(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mp4",
                videoCodec: "h264"
            )
        )
    }

    func testOriginalMKVUsesMPVAndNeedsRemuxForNativePlayer() {
        let url = URL(string: "https://media.example/Videos/abc/stream.mkv?static=true")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(
                url: url,
                method: .directPlay,
                container: "mkv",
                videoCodec: "hevc"
            ),
            .mpv
        )
        XCTAssertTrue(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "mkv",
                videoCodec: "hevc"
            )
        )
        XCTAssertFalse(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .remux,
                container: "hls",
                videoCodec: "hevc"
            )
        )
    }

    func testMPEGTSDirectPlayRemuxesForNativePlayer() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/stream.ts?static=true")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertTrue(
            PlaybackPipelineResolver.needsServerRemuxForNativePlayer(
                url: url,
                method: .directPlay,
                container: "ts"
            )
        )
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(url: url, method: .directPlay, usesNativePlayer: false),
            .mpv
        )
    }

    func testSidecarSubtitlesDisableNativePlayer() {
        XCTAssertTrue(PlaybackPipelineResolver.prefersNativePlayer(preference: true, hasSidecarSubtitles: false))
        XCTAssertFalse(PlaybackPipelineResolver.prefersNativePlayer(preference: true, hasSidecarSubtitles: true))
        XCTAssertFalse(PlaybackPipelineResolver.prefersNativePlayer(preference: false, hasSidecarSubtitles: false))
        let url = URL(string: "https://silo.example/api/v1/stream/abc")
        guard let url else {
            return XCTFail("URL")
        }
        XCTAssertEqual(
            PlaybackPipelineResolver.pipeline(url: url, method: .remux, usesNativePlayer: false),
            .mpv
        )
    }
}

final class PlaybackSettingsPolicyTests: XCTestCase {
    func testAutoQualityUsesTheDeviceCeiling() {
        XCTAssertEqual(PlaybackQuality.auto.bitsPerSecond, AVDeviceProfileFactory.maxBitrate)
        XCTAssertEqual(PlaybackQuality.mbps8.bitsPerSecond, 8_000_000)
        XCTAssertEqual(PlaybackQuality.resolved(8_000_000), .mbps8)
        XCTAssertEqual(PlaybackQuality.resolved(99), .auto)
    }

    func testSkipIntervalFallsBackToTen() {
        XCTAssertEqual(PlaybackSkipInterval.resolved(15), .fifteen)
        XCTAssertEqual(PlaybackSkipInterval.resolved(7), .ten)
    }

    func testPlaybackSpeedSnapsToAKnownOption() {
        XCTAssertEqual(AVKitPlaybackSpeed.resolved(nil), 1)
        XCTAssertEqual(AVKitPlaybackSpeed.resolved(1.25), 1.25)
        XCTAssertEqual(AVKitPlaybackSpeed.resolved(1.3), 1.25)
    }

    func testAutoSkipRespectsKindToggles() {
        // Intro and credits keep their original keys, so earlier choices carry over.
        XCTAssertEqual(PlaybackPreferences.autoSkipKey(for: .intro), PlaybackPreferences.autoSkipIntroKey)
        XCTAssertEqual(PlaybackPreferences.autoSkipKey(for: .outro), PlaybackPreferences.autoSkipCreditsKey)
        XCTAssertEqual(
            Set(SkipSegment.Kind.allCases.map(PlaybackPreferences.autoSkipKey(for:))).count,
            SkipSegment.Kind.allCases.count
        )
    }

    func testQualityIsWrittenIntoTheDeviceProfile() {
        let profile = AVDeviceProfileFactory.make(preferFMP4InHLS: true, maxBitrate: 8_000_000)
        XCTAssertEqual(profile.maxStreamingBitrate, 8_000_000)
        XCTAssertEqual(profile.maxStaticBitrate, 8_000_000)
    }

    func testChromeStaysVisibleWhileSettingsAreOpen() {
        XCTAssertTrue(
            PlaybackChromeIdlePolicy.shouldHide(
                controlsVisible: true,
                isPaused: false,
                isScrubbing: false,
                settingsOpen: false
            )
        )
        XCTAssertFalse(
            PlaybackChromeIdlePolicy.shouldHide(
                controlsVisible: true,
                isPaused: false,
                isScrubbing: false,
                settingsOpen: true
            )
        )
        XCTAssertFalse(
            PlaybackChromeIdlePolicy.shouldHide(
                controlsVisible: true,
                isPaused: true,
                isScrubbing: false,
                settingsOpen: false
            )
        )
        XCTAssertFalse(
            PlaybackChromeIdlePolicy.shouldHide(
                controlsVisible: true,
                isPaused: false,
                isScrubbing: true,
                settingsOpen: false
            )
        )
    }

    func testChromeStaysVisibleWhileBuffering() {
        XCTAssertFalse(
            PlaybackChromeIdlePolicy.shouldHide(
                controlsVisible: true,
                isPaused: false,
                isScrubbing: false,
                settingsOpen: false,
                isBuffering: true
            )
        )
    }

    func testStartingAudioKeepsTheEngineTrackInTheSameLanguage() {
        XCTAssertFalse(StartingAudioPolicy.shouldSwitch(engineLanguage: "eng", serverLanguage: "en"))
        XCTAssertFalse(StartingAudioPolicy.shouldSwitch(engineLanguage: nil, serverLanguage: "jpn"))
        XCTAssertFalse(StartingAudioPolicy.shouldSwitch(engineLanguage: "und", serverLanguage: "eng"))
        XCTAssertTrue(StartingAudioPolicy.shouldSwitch(engineLanguage: "eng", serverLanguage: "jpn"))
    }

    func testLaunchOptionsDisableSubtitlesWithMinusOne() {
        var options = PlaybackLaunchOptions(subtitlesDisabled: true)
        XCTAssertEqual(options.subtitleStreamIndex, -1)
        options.subtitlesDisabled = false
        options.subtitleIndex = 3
        XCTAssertEqual(options.subtitleStreamIndex, 3)
        XCTAssertEqual(options.resolvedQuality, PlaybackPreferences.selectedQuality)
        options.quality = .mbps8
        XCTAssertEqual(options.resolvedQuality, .mbps8)
        XCTAssertEqual(options.resolvedQuality.bitsPerSecond, 8_000_000)
    }

    func testNextEpisodeFollowsSeasonOrder() {
        let current = episode(id: "s1e2", season: 1, number: 2)
        let episodes = [
            episode(id: "s1e1", season: 1, number: 1),
            current,
            episode(id: "s1e3", season: 1, number: 3),
            episode(id: "s2e1", season: 2, number: 1),
        ]
        XCTAssertEqual(PlaybackEpisodeAdvance.next(after: current, in: episodes)?.id, "s1e3")
        XCTAssertEqual(
            PlaybackEpisodeAdvance.next(after: episode(id: "s1e3", season: 1, number: 3), in: episodes)?.id,
            "s2e1"
        )
        XCTAssertNil(PlaybackEpisodeAdvance.next(after: episode(id: "s2e1", season: 2, number: 1), in: episodes))
    }

    func testMoviesHaveNoNextEpisode() {
        let movie = MediaItem(
            id: "m1",
            name: "Dune",
            kind: .movie,
            overview: nil,
            year: 2024,
            runtime: 100,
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
            queueKind: .resume,
            videoRange: .sdr,
            audioFormat: .stereo
        )
        XCTAssertNil(PlaybackEpisodeAdvance.next(after: movie, in: [movie]))
    }

    private func episode(id: String, season: Int, number: Int) -> MediaItem {
        MediaItem(
            id: id,
            name: id,
            kind: .episode,
            overview: nil,
            year: 2024,
            runtime: 3600,
            officialRating: nil,
            genres: [],
            seriesName: "Silo",
            seasonIndex: season,
            episodeIndex: number,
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
            seriesID: "silo",
            imageItemID: nil,
            queueKind: .nextUp,
            videoRange: .sdr,
            audioFormat: .stereo
        )
    }
}

final class DirectPlayEngineTests: XCTestCase {
    func testAudioOnlyProbeRetriesThroughTheHTTPURL() {
        XCTAssertTrue(DirectPlayLoadPolicy.shouldReloadAsURL(isAudioOnlyBackend: true, expectsVideo: true))
        XCTAssertFalse(DirectPlayLoadPolicy.shouldReloadAsURL(isAudioOnlyBackend: false, expectsVideo: true))
        XCTAssertFalse(DirectPlayLoadPolicy.shouldReloadAsURL(isAudioOnlyBackend: true, expectsVideo: false))
    }

    func testHLSOpensAsAnHTTPURLInsteadOfByteRangeIO() {
        XCTAssertTrue(DirectPlayLoadPolicy.shouldOpenAsHTTPURL(method: .remux, isHLS: true))
        XCTAssertTrue(DirectPlayLoadPolicy.shouldOpenAsHTTPURL(method: .transcode, isHLS: true))
        XCTAssertTrue(DirectPlayLoadPolicy.shouldOpenAsHTTPURL(method: .directPlay, isHLS: true))
        XCTAssertFalse(DirectPlayLoadPolicy.shouldOpenAsHTTPURL(method: .directPlay, isHLS: false))
        XCTAssertTrue(DirectPlayLoadPolicy.shouldOpenAsHTTPURL(method: .directPlay, isHLS: false, isLive: true))
        XCTAssertTrue(
            DirectPlayLoadPolicy.shouldOpenAsHTTPURL(
                method: .directPlay,
                isHLS: false,
                hasKnownSize: false
            )
        )
        XCTAssertTrue(DirectPlayLoadPolicy.shouldOpenAsURL(
            url: URL(string: "https://jellyfin.example.com/Videos/1/stream.ts")!,
            method: .directPlay,
            isHLS: false,
            isLive: true
        ))
    }

    func testServerHLSUsesNativeRemotePlaylist() {
        XCTAssertTrue(
            DirectPlayLoadOptions.shouldUseNativeRemoteHLS(
                url: URL(string: "https://silo.example/api/v1/stream/abc/master.m3u8")!,
                container: "mp4"
            )
        )
        XCTAssertTrue(
            DirectPlayLoadOptions.shouldUseNativeRemoteHLS(
                url: URL(string: "https://silo.example/api/v1/stream/abc")!,
                container: "hls"
            )
        )
        XCTAssertFalse(
            DirectPlayLoadOptions.shouldUseNativeRemoteHLS(
                url: URL(string: "https://silo.example/api/v1/stream/abc")!,
                container: "mkv"
            )
        )
    }

    func testForegroundRestoreRunsAfterBackgroundNotControlCenter() {
        XCTAssertTrue(PlaybackForegroundRecovery.shouldRestore(wasBackgrounded: true, pictureInPictureActive: false))
        XCTAssertFalse(PlaybackForegroundRecovery.shouldRestore(wasBackgrounded: false, pictureInPictureActive: false))
        XCTAssertFalse(PlaybackForegroundRecovery.shouldRestore(wasBackgrounded: true, pictureInPictureActive: true))
    }

    func testPictureInPictureWaitsForAWindowedLayer() {
        XCTAssertTrue(PlaybackPictureInPicturePolicy.canCreateController(isSupported: true, layerIsInWindow: true))
        XCTAssertFalse(PlaybackPictureInPicturePolicy.canCreateController(isSupported: true, layerIsInWindow: false))
        XCTAssertFalse(PlaybackPictureInPicturePolicy.canCreateController(isSupported: false, layerIsInWindow: true))
    }

    func testPlaybackKeepsRunningWhenPictureInPictureStarts() {
        XCTAssertFalse(PlaybackPictureInPicturePolicy.shouldStopOnViewDismiss(pictureInPictureActive: true))
        XCTAssertTrue(PlaybackPictureInPicturePolicy.shouldStopOnViewDismiss(pictureInPictureActive: false))
    }

    func testAutoPictureInPictureRespectsPreference() {
        XCTAssertTrue(PlaybackPictureInPicturePolicy.shouldAutoStart(preferenceEnabled: true))
        XCTAssertFalse(PlaybackPictureInPicturePolicy.shouldAutoStart(preferenceEnabled: false))
    }

    func testAirPlayExternalVideoUsesPlayerFlag() {
        XCTAssertFalse(AirPlayRoutePolicy.isExternalVideoActive(nil))
    }

    func testAirPlayRemuxesWhenSubtitlesAreOn() {
        XCTAssertTrue(AirPlayHandoffPolicy.needsServerRemux(containerNeedsRemux: false, selectedSubtitleID: 3))
        XCTAssertTrue(AirPlayHandoffPolicy.needsServerRemux(containerNeedsRemux: true, selectedSubtitleID: nil))
        XCTAssertFalse(AirPlayHandoffPolicy.needsServerRemux(containerNeedsRemux: false, selectedSubtitleID: nil))
    }

    func testAirPlayExternalMetadataIncludesTitle() {
        let movie = MediaItem(
            id: "m1",
            name: "Dune",
            kind: .movie,
            overview: nil,
            year: 2021,
            runtime: 100,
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
            queueKind: .resume,
            videoRange: .sdr,
            audioFormat: .stereo
        )
        let items = AirPlayExternalMetadata.items(for: movie)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].identifier, .commonIdentifierTitle)
        XCTAssertEqual(items[0].stringValue, "Dune")
        XCTAssertEqual(items[1].identifier, .commonIdentifierArtist)
        XCTAssertEqual(items[1].stringValue, "2021")
    }

    func testDirectPlayResumeSeekStaysOnNativePath() {
        XCTAssertFalse(DirectPlaySeekPolicy.allowsAutomaticResumeSeek(.mpv))
        XCTAssertTrue(DirectPlaySeekPolicy.allowsAutomaticResumeSeek(.appleNative))
    }

    func testDirectPlayOpensAtSavedPlayhead() {
        XCTAssertEqual(
            PlaybackResumePolicy.clientStartPosition(method: .directPlay, startTime: 600),
            600
        )
        XCTAssertNil(PlaybackResumePolicy.clientStartPosition(method: .directPlay, startTime: 4))
        XCTAssertNil(PlaybackResumePolicy.clientStartPosition(method: .remux, startTime: 600))
        XCTAssertNil(PlaybackResumePolicy.clientStartPosition(method: .transcode, startTime: 600))
        XCTAssertEqual(
            PlaybackResumePolicy.clientStartPosition(
                method: .remux,
                startTime: 600,
                clientOwnsPlayhead: true
            ),
            600
        )
        XCTAssertNil(
            PlaybackResumePolicy.clientStartPosition(
                method: .remux,
                startTime: 4,
                clientOwnsPlayhead: true
            )
        )
    }

    func testDeferredSeekOnlyWhenDirectPlayStuckAtHead() {
        XCTAssertTrue(
            PlaybackResumePolicy.needsDeferredSeek(method: .directPlay, playhead: 0, plannedStart: 600)
        )
        XCTAssertFalse(
            PlaybackResumePolicy.needsDeferredSeek(method: .directPlay, playhead: 600, plannedStart: 600)
        )
        XCTAssertFalse(
            PlaybackResumePolicy.needsDeferredSeek(method: .remux, playhead: 0, plannedStart: 600)
        )
        XCTAssertTrue(
            PlaybackResumePolicy.needsDeferredSeek(
                method: .remux,
                playhead: 0,
                plannedStart: 600,
                clientOwnsPlayhead: true
            )
        )
        XCTAssertFalse(
            PlaybackResumePolicy.needsDeferredSeek(
                method: .remux,
                playhead: 600,
                plannedStart: 600,
                clientOwnsPlayhead: true
            )
        )
    }

    func testStreamURLDropsStartTimeTicksSoJellyfinSegmentsLoad() {
        let withTicks = URL(string: "https://jellyfin.local/Videos/1/master.m3u8?MediaSourceId=a&startTimeTicks=6000000000&api_key=k")!
        XCTAssertEqual(
            StreamResumeURL.strippingStartTimeTicks(withTicks).absoluteString,
            "https://jellyfin.local/Videos/1/master.m3u8?MediaSourceId=a&api_key=k"
        )

        let clean = URL(string: "https://jellyfin.local/Videos/1/master.m3u8?MediaSourceId=a")!
        XCTAssertEqual(StreamResumeURL.strippingStartTimeTicks(clean), clean)

        let onlyTicks = URL(string: "https://jellyfin.local/Videos/1/master.m3u8?StartTimeTicks=1")!
        XCTAssertEqual(
            StreamResumeURL.strippingStartTimeTicks(onlyTicks).absoluteString,
            "https://jellyfin.local/Videos/1/master.m3u8"
        )
    }

    func testHLSResumeIsClientSeekWhenPlanOwnsPlayhead() {
        XCTAssertEqual(
            PlaybackResumePolicy.clientStartPosition(method: .transcode, startTime: 600, clientOwnsPlayhead: true),
            600
        )
    }

    func testPlaybackStartReportKeepsSavedPlayhead() {
        XCTAssertEqual(
            PlaybackResumePolicy.reportStartPosition(playhead: 0, plannedStart: 600),
            600
        )
        XCTAssertEqual(
            PlaybackResumePolicy.reportStartPosition(playhead: 612, plannedStart: 600),
            612
        )
        XCTAssertEqual(
            PlaybackResumePolicy.reportStartPosition(playhead: 0, plannedStart: 2),
            0
        )
    }

}

final class HTTPRangeSupportTests: XCTestCase {
    func testRangeHeaderSpansTheHalfOpenWindow() {
        XCTAssertEqual(HTTPRangeSupport.rangeHeader(offset: 0, length: 1), "bytes=0-0")
        XCTAssertEqual(HTTPRangeSupport.rangeHeader(offset: 2048, length: 4096), "bytes=2048-6143")
    }

    func testContentRangeTotalIsParsed() {
        XCTAssertEqual(HTTPRangeSupport.parseContentRangeTotal("bytes 0-0/12345"), 12_345)
        XCTAssertEqual(HTTPRangeSupport.parseContentRangeTotal("bytes 2048-6143/34960244736"), 34_960_244_736)
        XCTAssertNil(HTTPRangeSupport.parseContentRangeTotal("bytes 0-0/*"))
        XCTAssertNil(HTTPRangeSupport.parseContentRangeTotal("garbage"))
    }

    func testReadAheadGrowsOnSequentialReads() {
        XCTAssertEqual(
            HTTPRangeSupport.nextChunkSize(position: 4096, lastFetchEnd: 4096, current: 4096, base: 4096, maxChunk: 32_768),
            8192
        )
        XCTAssertEqual(
            HTTPRangeSupport.nextChunkSize(position: 200_000, lastFetchEnd: 8192, current: 16_384, base: 4096, maxChunk: 32_768),
            4096
        )
    }

    func testFFmpegSizeQuerySurvivesForceFlag() {
        XCTAssertTrue(HTTPRangeSupport.reportsSize(HTTPRangeSupport.avSeekSize))
        XCTAssertTrue(HTTPRangeSupport.reportsSize(HTTPRangeSupport.avSeekSize | HTTPRangeSupport.avSeekForce))
        XCTAssertFalse(HTTPRangeSupport.reportsSize(SEEK_END))
        XCTAssertEqual(HTTPRangeSupport.seekWhence(SEEK_END | HTTPRangeSupport.avSeekForce), SEEK_END)
    }

    func testLibraryFileSizeWinsOverATruncatedHTTPProbe() {
        XCTAssertEqual(
            HTTPRangeSupport.preferredSize(known: 16_000_000_000, probed: 357_213_601),
            16_000_000_000
        )
        XCTAssertEqual(HTTPRangeSupport.preferredSize(known: nil, probed: 100), 100)
        XCTAssertNil(HTTPRangeSupport.preferredSize(known: 0, probed: nil))
    }

    func testRepositionedReadIsASeekFill() {
        XCTAssertTrue(HTTPRangeSupport.isSeekFill(position: 182_810_650, lastFetchEnd: 4096))
        XCTAssertTrue(HTTPRangeSupport.isSeekFill(position: 0, lastFetchEnd: -1))
    }

    func testSequentialReadIsNotASeekFill() {
        XCTAssertFalse(HTTPRangeSupport.isSeekFill(position: 4096, lastFetchEnd: 4096))
    }

    func testSeekFillFailsFastWithinTheRepositionBudget() {
        // A cold read after a seek must give up well under FFmpeg's ~8s Matroska window.
        XCTAssertEqual(
            HTTPRangeSupport.readTimeout(seekFill: true, sequentialTimeout: 30, seekFillTimeout: 6),
            6,
            accuracy: 0.001
        )
        // Never exceed the session's own (tighter) budget.
        XCTAssertEqual(
            HTTPRangeSupport.readTimeout(seekFill: true, sequentialTimeout: 4, seekFillTimeout: 6),
            4,
            accuracy: 0.001
        )
    }

    func testSequentialReadKeepsTheGenerousTimeout() {
        XCTAssertEqual(
            HTTPRangeSupport.readTimeout(seekFill: false, sequentialTimeout: 30, seekFillTimeout: 6),
            30,
            accuracy: 0.001
        )
    }
}

final class PlaybackHTTPHeadersTests: XCTestCase {
    func testStreamURLTokenIsSentAsEmbyHeaders() {
        let url = URL(string: "https://jellyfin.example.com/Videos/1/stream.mkv?static=true&api_key=secret")
        guard let url else {
            return XCTFail("URL")
        }
        let fields = PlaybackHTTPHeaders.fields(for: url)
        XCTAssertEqual(fields["X-Emby-Token"], "secret")
        XCTAssertEqual(fields["Authorization"], "MediaBrowser Token=\"secret\"")
    }

    func testFileURLsDoNotCarryGatewayHeaders() {
        let url = URL(fileURLWithPath: "/tmp/Zelefin/media.mkv")
        XCTAssertEqual(PlaybackHTTPHeaders.fields(for: url), [:])
    }
}

final class StreamContainerTests: XCTestCase {
    func testMatroskaMapsToMKV() {
        XCTAssertEqual(StreamContainer.pathExtension(fromContainer: "matroska"), "mkv")
        XCTAssertEqual(StreamContainer.pathExtension(fromContainer: "mkv"), "mkv")
    }

    func testMPEGTSMapsToTS() {
        XCTAssertEqual(StreamContainer.pathExtension(fromContainer: "mpegts"), "ts")
        XCTAssertEqual(StreamContainer.pathExtension(fromContainer: "mpegts,ts"), "ts")
    }

    func testMPEGProgramStreamMapsToMPG() {
        XCTAssertEqual(StreamContainer.pathExtension(fromContainer: "mpegps"), "mpg")
        XCTAssertEqual(StreamContainer.pathExtension(fromContainer: "mpg"), "mpg")
    }

    func testMissingContainerDefaultsToMKVForDirectPlay() {
        XCTAssertNil(StreamContainer.pathExtension(fromContainer: nil))
        XCTAssertEqual(StreamContainer.pathExtension(container: nil, path: nil), "mkv")
    }

    func testContainerFallsBackToFilePath() {
        XCTAssertEqual(
            StreamContainer.pathExtension(container: nil, path: "/mnt/media/Futurama/S01E01.mkv"),
            "mkv"
        )
    }

    func testFormatHintMapsExtensionsForDirectPlay() {
        let mkv = URL(string: "https://jellyfin.example.com/Videos/1/stream.mkv")
        let ts = URL(string: "https://jellyfin.example.com/Videos/1/stream.ts")
        let mpg = URL(string: "https://jellyfin.example.com/Videos/1/stream.mpg")
        let bare = URL(string: "https://jellyfin.example.com/Videos/1/stream")
        guard let mkv, let ts, let mpg, let bare else {
            return XCTFail("URL")
        }
        XCTAssertEqual(StreamContainer.formatHint(from: mkv), "matroska")
        XCTAssertEqual(StreamContainer.formatHint(from: ts), "mpegts")
        XCTAssertEqual(StreamContainer.formatHint(from: mpg), "mpeg")
        XCTAssertNil(StreamContainer.formatHint(from: bare))
    }
}

final class DeviceProfileTests: XCTestCase {
    func testDirectPlayAdvertisesMatroska() {
        XCTAssertTrue(AVDeviceProfileFactory.videoDirectPlayContainers.contains("mkv"))
        XCTAssertTrue(AVDeviceProfileFactory.videoDirectPlayContainers.contains("matroska"))
        XCTAssertTrue(AVDeviceProfileFactory.videoDirectPlayContainers.contains("mpegps"))
        XCTAssertTrue(AVDeviceProfileFactory.videoDirectPlayCodecs.contains("hevc"))
        XCTAssertTrue(AVDeviceProfileFactory.videoDirectPlayCodecs.contains("mpeg2video"))
        XCTAssertTrue(AVDeviceProfileFactory.audioDirectPlayCodecs.contains("eac3"))
        XCTAssertTrue(AVDeviceProfileFactory.audioDirectPlayCodecs.contains("dts"))
        XCTAssertTrue(AVDeviceProfileFactory.audioDirectPlayCodecs.contains("truehd"))
    }

    func testHLSTranscodeContainerFollowsFMP4Preference() {
        let fmp4 = AVDeviceProfileFactory.make(preferFMP4InHLS: true)
            .transcodingProfiles?
            .first { $0.type == .video }
        let mpegTS = AVDeviceProfileFactory.make(preferFMP4InHLS: false)
            .transcodingProfiles?
            .first { $0.type == .video }
        XCTAssertEqual(fmp4?.container, "mp4")
        XCTAssertEqual(mpegTS?.container, "ts")
    }
}

final class PlaybackMethodTests: XCTestCase {
    func testDirectPlayWinsWhenJellyfinAlsoReturnsATranscodeURL() {
        XCTAssertEqual(
            ItemMapper.playbackMethod(
                supportsDirectPlay: true,
                supportsDirectStream: true,
                transcodingURL: "/Videos/1/master.m3u8"
            ),
            .directPlay
        )
    }

    func testTranscodeURLIsUsedWhenDirectPlayIsNotSupported() {
        XCTAssertEqual(
            ItemMapper.playbackMethod(
                supportsDirectPlay: false,
                supportsDirectStream: true,
                transcodingURL: "/Videos/1/master.m3u8"
            ),
            .remux
        )
        XCTAssertEqual(
            ItemMapper.playbackMethod(
                supportsDirectPlay: false,
                supportsDirectStream: false,
                transcodingURL: "/Videos/1/master.m3u8"
            ),
            .transcode
        )
    }
}

final class PlaybackTimeFormattingTests: XCTestCase {
    func testElapsedUsesMinutesUntilAnHour() {
        XCTAssertEqual(PlaybackTimeFormatting.elapsed(0), "0:00")
        XCTAssertEqual(PlaybackTimeFormatting.elapsed(5), "0:05")
        XCTAssertEqual(PlaybackTimeFormatting.elapsed(125), "2:05")
    }

    func testElapsedIncludesHours() {
        XCTAssertEqual(PlaybackTimeFormatting.elapsed(3600), "1:00:00")
        XCTAssertEqual(PlaybackTimeFormatting.elapsed(3723), "1:02:03")
    }

    func testRemainingIsNegativeClock() {
        XCTAssertEqual(PlaybackTimeFormatting.remaining(125, duration: 3723), "-59:58")
        XCTAssertEqual(PlaybackTimeFormatting.remaining(0, duration: 3661), "-1:01:01")
    }
}

final class DirectPlayPictureLayoutTests: XCTestCase {
    func testUltrawidePictureLetterboxesInsideAnIPadFrame() {
        let video = DirectPlayPictureLayout.fittedRect(
            picture: CGSize(width: 3840, height: 1716),
            in: CGSize(width: 1180, height: 820)
        )
        XCTAssertEqual(video.minX, 0, accuracy: 0.5)
        XCTAssertEqual(video.width, 1180, accuracy: 0.5)
        XCTAssertEqual(video.height, 1180 * 1716 / 3840, accuracy: 0.5)
        XCTAssertGreaterThan(video.minY, 100)
        XCTAssertLessThan(video.maxY, 720)
    }

    func testSixteenByNineFillsTopToBottomOnSixteenByTen() {
        let video = DirectPlayPictureLayout.filledRect(
            picture: CGSize(width: 1920, height: 1080),
            in: CGSize(width: 1920, height: 1200)
        )
        XCTAssertEqual(video.minY, 0, accuracy: 0.5)
        XCTAssertEqual(video.height, 1200, accuracy: 0.5)
        XCTAssertLessThan(video.minX, 0)
        XCTAssertGreaterThan(video.width, 1920)
    }

    func testFourByThreeFillsSideToSideOnSixteenByNine() {
        let video = DirectPlayPictureLayout.filledRect(
            picture: CGSize(width: 1440, height: 1080),
            in: CGSize(width: 1920, height: 1080)
        )
        XCTAssertEqual(video.minX, 0, accuracy: 0.5)
        XCTAssertEqual(video.width, 1920, accuracy: 0.5)
        XCTAssertLessThan(video.minY, 0)
        XCTAssertGreaterThan(video.height, 1080)
    }

    func testAspectNameRecognizesCommonRatios() {
        XCTAssertEqual(PlaybackStats.aspectName(width: 1920, height: 1080), "16:9")
        XCTAssertEqual(PlaybackStats.aspectName(width: 1920, height: 1200), "16:10")
        XCTAssertEqual(PlaybackStats.aspectName(width: 1440, height: 1080), "4:3")
    }

    func testBitmapCueUsesCanvasMappingInsideThePicture() {
        let picture = CGRect(x: 40, y: 80, width: 1280, height: 720)
        let frame = DirectPlayPictureLayout.imageFrame(
            position: CGRect(x: 660.0 / 1920.0, y: 1100.0 / 1280.0, width: 600.0 / 1920.0, height: 100.0 / 1280.0),
            canvasSize: CGSize(width: 1920, height: 1280),
            in: picture
        )
        XCTAssertEqual(frame.width, 400, accuracy: 0.5)
        XCTAssertEqual(frame.minX, 480, accuracy: 0.5)
        XCTAssertEqual(frame.minY, 80 + 666.67, accuracy: 1.0)
    }

    func testSubtitleSyncSnapsAndTitles() {
        XCTAssertEqual(SubtitleAppearance.snappedSync(0.13), 0.25, accuracy: 0.001)
        XCTAssertEqual(SubtitleAppearance.snappedSync(12), 10, accuracy: 0.001)
        XCTAssertEqual(SubtitleAppearance.syncTitle(0), "In Sync")
    }

    func testStyledSubtitleRunsKeepSpacesBetweenWords() {
        XCTAssertEqual(
            DirectPlayPictureLayout.joinedRunText(["You", "know,", "you're", "not"]),
            "You know, you're not"
        )
        XCTAssertEqual(
            DirectPlayPictureLayout.joinedRunText(["hard ", "to", " track"]),
            "hard to track"
        )
    }

    func testSubtitleTextLayoutHonorsSizeAndLift() {
        let medium = DirectPlayPictureLayout.textLayout(pictureHeight: 720)
        let large = DirectPlayPictureLayout.textLayout(pictureHeight: 720, sizeScale: 1.28, lift: 0.5)
        XCTAssertGreaterThan(large.fontSize, medium.fontSize)
        XCTAssertGreaterThan(large.bottomMargin, medium.bottomMargin)
    }

}

final class ExternalSubtitleSidecarTests: XCTestCase {
    func testSubtitleExtensionMapsCodecs() {
        XCTAssertEqual(StreamURLBuilder.subtitleExtension(codec: "vtt"), "vtt")
        XCTAssertEqual(StreamURLBuilder.subtitleExtension(codec: "WebVTT"), "vtt")
        XCTAssertEqual(StreamURLBuilder.subtitleExtension(codec: "ass"), "ass")
        XCTAssertEqual(StreamURLBuilder.subtitleExtension(codec: "ssa"), "ssa")
        XCTAssertEqual(StreamURLBuilder.subtitleExtension(codec: "srt"), "srt")
        XCTAssertEqual(StreamURLBuilder.subtitleExtension(codec: nil), "srt")
    }

    func testSidecarStreamsAreExternal() {
        let sidecar = MediaStream(index: 3, isExternal: true, type: .subtitle)
        let remote = MediaStream(index: 4, isExternalURL: true, type: .subtitle)
        let embedded = MediaStream(index: 2, isExternal: false, type: .subtitle)
        let video = MediaStream(index: 0, isExternal: true, type: .video)
        XCTAssertTrue(StreamURLBuilder.isExternalSubtitle(sidecar))
        XCTAssertTrue(StreamURLBuilder.isExternalSubtitle(remote))
        XCTAssertFalse(StreamURLBuilder.isExternalSubtitle(embedded))
        XCTAssertFalse(StreamURLBuilder.isExternalSubtitle(video))
    }

    func testDirectPlayQueryCarriesLiveStreamId() {
        XCTAssertEqual(
            StreamURLBuilder.directPlayQuery(sourceID: "src", token: "tok", liveStreamID: nil),
            "static=true&mediaSourceId=src&api_key=tok"
        )
        XCTAssertEqual(
            StreamURLBuilder.directPlayQuery(sourceID: "src", token: nil, liveStreamID: "live+1"),
            "static=true&mediaSourceId=src&liveStreamId=live+1"
        )
    }
}

final class MPVTrackMatchTests: XCTestCase {
    func testJellyfinSubtitleIndexMapsExternalSidecarOrdinal() {
        let embedded = track(1, .subtitle, index: 2, language: "eng")
        let external = track(2, .subtitle, index: nil, language: "spa", external: true)
        let item = MediaItem(
            id: "1",
            name: "Test",
            kind: .movie,
            overview: nil,
            year: 2024,
            runtime: 100,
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
            queueKind: .resume,
            videoRange: .sdr,
            audioFormat: .stereo
        )
        let plan = PlaybackPlan(
            item: item,
            streamURL: URL(string: "https://example.com/a.mkv")!,
            playSessionID: nil,
            mediaSourceID: "src",
            method: .directPlay,
            container: "mkv",
            videoCodec: "hevc",
            videoRange: .sdr,
            audioFormat: .stereo,
            startTime: 0,
            byteSize: nil,
            extraHTTPHeaders: [:],
            audioTracks: [],
            subtitleTracks: [
                MediaTrack(id: 2, kind: .subtitle, language: "eng", title: "English", codec: "subrip", isSelected: true, isDefault: true),
                MediaTrack(id: 5, kind: .subtitle, language: "spa", title: "Spanish", codec: "subrip", isSelected: false, isDefault: false)
            ],
            externalSubtitles: [
                ExternalSubtitleSidecar(
                    url: URL(string: "https://example.com/sub.srt")!,
                    name: "Spanish",
                    language: "spa",
                    formatHint: "srt",
                    isForced: false,
                    isHearingImpaired: false,
                    streamIndex: 5
                )
            ]
        )
        XCTAssertEqual(
            MPVTrackMatch.jellyfinSubtitleIndex(for: embedded, in: plan, mpvTracks: [embedded, external]),
            2
        )
        XCTAssertEqual(
            MPVTrackMatch.jellyfinSubtitleIndex(for: external, in: plan, mpvTracks: [embedded, external]),
            5
        )
    }

    private func track(
        _ id: Int,
        _ kind: MPVPlayback.Track.Kind,
        index: Int?,
        language: String?,
        external: Bool = false
    ) -> MPVPlayback.Track {
        MPVPlayback.Track(
            id: id, kind: kind, streamIndex: index, language: language, title: nil, codec: "eac3",
            channels: 6, isExternal: external, isDefault: false, isForced: false
        )
    }

    func testJellyfinStreamIndexPicksTheExactTrack() {
        let tracks = [
            track(1, .audio, index: 1, language: "eng"),
            track(2, .audio, index: 2, language: "eng"),
            track(3, .audio, index: 3, language: "jpn"),
        ]
        XCTAssertEqual(MPVTrackMatch.track(for: 2, language: "eng", in: tracks, kind: .audio)?.id, 2)
    }

    func testSidecarSubtitleShiftsServerIndicesWithoutShiftingTheAudioPick() {
        // Server: 0 external .srt, 1 video, 2 German, 3 English. File: 0 video, 1 German, 2 English.
        let tracks = [
            track(1, .audio, index: 1, language: "ger"),
            track(2, .audio, index: 2, language: "eng"),
        ]
        let embedded = [1, 2, 3]
        XCTAssertEqual(
            MPVTrackMatch.track(for: 2, language: "ger", in: tracks, kind: .audio, embeddedStreamIndices: embedded)?.id,
            1
        )
        XCTAssertEqual(MPVTrackMatch.serverIndex(forFileStream: 2, embeddedStreamIndices: embedded), 3)
        XCTAssertEqual(MPVTrackMatch.serverIndex(forFileStream: 2, embeddedStreamIndices: []), 2)
    }

    func testLanguageIsTheFallbackForAServerStream() {
        let tracks = [track(1, .audio, index: 0, language: "jpn"), track(1, .subtitle, index: nil, language: "ger", external: true)]
        XCTAssertEqual(MPVTrackMatch.track(for: 13, language: "jpn", in: tracks, kind: .audio)?.id, 1)
        XCTAssertEqual(MPVTrackMatch.track(for: 30, language: "deu", in: tracks, kind: .subtitle)?.id, 1)
        XCTAssertNil(MPVTrackMatch.track(for: 30, language: "fra", in: tracks, kind: .subtitle))
    }

    func testBibliographicLanguageCodesResolve() {
        XCTAssertEqual(NativeLanguage.alpha2("ger"), "de")
        XCTAssertEqual(NativeLanguage.alpha2("cze"), "cs")
        XCTAssertEqual(NativeLanguage.alpha2("chi"), "zh")
        XCTAssertEqual(NativeLanguage.alpha2("jpn"), "ja")
        XCTAssertEqual(NativeLanguage.alpha2("en-US"), "en")
        XCTAssertNil(NativeLanguage.alpha2("und"))
    }

    func testMenuTitleNamesLanguageCodecAndChannels() {
        XCTAssertEqual(MPVTrackMatch.title(for: track(1, .audio, index: 1, language: "cze")), "Czech — E-AC-3 5.1")
    }
}

final class PlayerEngineChoiceTests: XCTestCase {
    private let defaults = UserDefaults.standard
    private let keys = [
        PlaybackPreferences.playerEngineKey,
        PlaybackPreferences.useNativeVideoPlayerKey,
        PlaybackPreferences.movedToMPVKey,
    ]
    private var saved: [String: Any] = [:]

    override func setUp() {
        saved = [:]
        for key in keys {
            saved[key] = defaults.object(forKey: key)
            defaults.removeObject(forKey: key)
        }
    }

    override func tearDown() {
        for key in keys {
            defaults.set(saved[key], forKey: key)
        }
    }

    func testMPVIsTheDefault() {
        XCTAssertEqual(PlaybackPreferences.playerEngine, .mpv)
        XCTAssertEqual(PlayerEngineChoice.allCases.first, .mpv)
    }

    func testEarlierChoicesMoveToMPVOnce() {
        defaults.set(true, forKey: PlaybackPreferences.useNativeVideoPlayerKey)
        defaults.set("aether", forKey: PlaybackPreferences.playerEngineKey)
        XCTAssertEqual(PlaybackPreferences.playerEngine, .mpv)
        XCTAssertFalse(PlaybackPreferences.useNativeVideoPlayer)
    }

    func testLegacyAetherUserDefaultsMapToMPVAfterMigration() {
        defaults.set(true, forKey: PlaybackPreferences.movedToMPVKey)
        defaults.set("aether", forKey: PlaybackPreferences.playerEngineKey)
        XCTAssertEqual(PlaybackPreferences.playerEngine, .mpv)
        XCTAssertEqual(
            defaults.string(forKey: PlaybackPreferences.playerEngineKey),
            PlayerEngineChoice.mpv.rawValue
        )
    }

    func testAPickAfterTheMoveSticks() {
        PlaybackPreferences.moveEveryoneToMPVOnce()
        defaults.set(PlayerEngineChoice.native.rawValue, forKey: PlaybackPreferences.playerEngineKey)
        PlaybackPreferences.moveEveryoneToMPVOnce()
        XCTAssertEqual(PlaybackPreferences.playerEngine, .native)
        XCTAssertTrue(PlaybackPreferences.useNativeVideoPlayer)
    }
}

final class SubtitleAppearanceMPVTests: XCTestCase {
    private let keys = [
        SubtitleAppearance.sizeKey, SubtitleAppearance.colorKey, SubtitleAppearance.backgroundKey,
        SubtitleAppearance.brightnessKey, SubtitleAppearance.positionKey, SubtitleAppearance.syncKey,
    ]
    private var saved: [String: Any] = [:]

    override func setUp() {
        saved = [:]
        for key in keys {
            saved[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    override func tearDown() {
        for key in keys { UserDefaults.standard.set(saved[key], forKey: key) }
    }

    private func value(_ name: String) -> String? {
        SubtitleAppearance.mpvProperties().first { $0.name == name }?.value
    }

    func testSizeColorPositionAndSyncReachMPV() {
        SubtitleAppearance.size = .extraLarge
        SubtitleAppearance.color = .yellow
        SubtitleAppearance.position = .raised
        SubtitleAppearance.syncSeconds = 0.5
        XCTAssertEqual(value("sub-scale"), "1.58")
        XCTAssertEqual(value("sub-color")?.prefix(3), "#FF")
        XCTAssertEqual(value("sub-pos"), "86")
        XCTAssertEqual(value("sub-delay"), "0.50")
        XCTAssertEqual(value("sub-ass-override"), "force")
    }

    func testSubtitlesRiseOnlyAsFarAsTheControlsCover() {
        let video = CGRect(x: 0, y: 0, width: 1000, height: 400)
        XCTAssertEqual(SubtitleAppearance.mpvSubtitlePosition(base: 100, video: video, ceiling: nil), 100)
        // Text bottom sits at 400 - 400 * 22/720 ≈ 387.8; a bar from 330 covers 57.8 points, about 15%.
        XCTAssertEqual(SubtitleAppearance.mpvSubtitlePosition(base: 100, video: video, ceiling: 330), 85)
        // A letterboxed picture whose subtitles end above the bar stays put.
        let letterboxed = CGRect(x: 0, y: 100, width: 1000, height: 200)
        XCTAssertEqual(SubtitleAppearance.mpvSubtitlePosition(base: 100, video: letterboxed, ceiling: 330), 100)
    }

    func testFillScreenKeepsSubtitleSizeAndClearsTheCrop() {
        let window = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let fourByThree = CGSize(width: 1440, height: 1080)
        let fitted = SubtitleAppearance.mpvFillSubtitle(
            userScale: 1, basePosition: 100, picture: fourByThree, window: window, fill: false, ceiling: nil
        )
        XCTAssertEqual(fitted.scale, 1)
        XCTAssertEqual(fitted.position, 100)

        let filled = SubtitleAppearance.mpvFillSubtitle(
            userScale: 1, basePosition: 100, picture: fourByThree, window: window, fill: true, ceiling: nil
        )
        XCTAssertEqual(filled.scale, 0.75, accuracy: 0.001)
        XCTAssertEqual(filled.position, 88)

        let sameAspect = SubtitleAppearance.mpvFillSubtitle(
            userScale: 1.28, basePosition: 100, picture: CGSize(width: 1920, height: 1080),
            window: window, fill: true, ceiling: nil
        )
        XCTAssertEqual(sameAspect.scale, 1.28, accuracy: 0.001)
        XCTAssertEqual(sameAspect.position, 100)

        let wide = SubtitleAppearance.mpvFillSubtitle(
            userScale: 1, basePosition: 100, picture: CGSize(width: 2400, height: 1000),
            window: window, fill: true, ceiling: nil
        )
        XCTAssertLessThan(wide.scale, 1)
        XCTAssertEqual(wide.position, 100)
    }

    func testPictureSubtitleCodecs() {
        for codec in ["hdmv_pgs_subtitle", "PGSSUB", "dvd_subtitle", "dvdsub", "dvb_subtitle", "xsub"] {
            XCTAssertTrue(SubtitleAppearance.isPictureCodec(codec), codec)
        }
        for codec in ["subrip", "ass", "webvtt", "mov_text", nil] as [String?] {
            XCTAssertFalse(SubtitleAppearance.isPictureCodec(codec), codec ?? "nil")
        }
    }

    func testBackgroundsMapToBorderAndBox() {
        SubtitleAppearance.background = .highlight
        XCTAssertEqual(value("sub-border-style"), "background-box")
        XCTAssertNotNil(value("sub-back-color"))
        SubtitleAppearance.background = .outline
        XCTAssertEqual(value("sub-border-style"), "outline-and-shadow")
        XCTAssertEqual(value("sub-border-size"), "2.5")
        SubtitleAppearance.background = .none
        XCTAssertEqual(value("sub-border-size"), "0")
        XCTAssertEqual(value("sub-shadow-offset"), "0")
    }

    func testMPVColorsAreAlphaFirstHex() {
        XCTAssertEqual(SubtitleAppearance.mpvColor(.black, alpha: 1), "#FF000000")
        XCTAssertEqual(SubtitleAppearance.mpvColor(.white, alpha: 0.5), "#80FFFFFF")
    }
}

final class SeriesTrackMemoryTests: XCTestCase {
    private func track(_ id: Int, _ kind: MediaTrack.Kind, _ language: String?, _ title: String, selected: Bool = false) -> MediaTrack {
        MediaTrack(id: id, kind: kind, language: language, title: title, codec: nil, isSelected: selected, isDefault: false)
    }

    func testSameLanguageAtADifferentIndexIsFound() {
        let tracks = [track(1, .audio, "eng", "English"), track(4, .audio, "jpn", "Japanese")]
        XCTAssertEqual(SeriesTrackMemory.match(TrackChoice(language: "ja"), in: tracks)?.id, 4)
        XCTAssertNil(SeriesTrackMemory.match(TrackChoice(language: "fre"), in: tracks))
    }

    func testTitleAndForcedNarrowTheMatch() {
        let audio = [track(1, .audio, "eng", "English 5.1"), track(2, .audio, "eng", "English Commentary")]
        XCTAssertEqual(SeriesTrackMemory.match(TrackChoice(language: "eng", title: "Commentary"), in: audio)?.id, 2)
        let subtitles = [track(5, .subtitle, "eng", "English"), track(6, .subtitle, "eng", "English Forced")]
        XCTAssertEqual(SeriesTrackMemory.match(TrackChoice(language: "en", isForced: true), in: subtitles)?.id, 6)
        XCTAssertEqual(SeriesTrackMemory.match(TrackChoice(language: "en"), in: subtitles)?.id, 5)
    }

    func testMemoryIsKeptPerAccountAndShow() {
        let account = "test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "zelefin.series-tracks.\(account).show") }
        SeriesTrackMemory.update(accountID: account, seriesID: "show") { $0.subtitlesOff = true }
        XCTAssertEqual(SeriesTrackMemory.saved(accountID: account, seriesID: "show")?.subtitlesOff, true)
        XCTAssertNil(SeriesTrackMemory.saved(accountID: account, seriesID: "other"))
    }
}
