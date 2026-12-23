import XCTest
@testable import Zelefin

final class WidgetSessionsTests: XCTestCase {
    func testJellyfinListsOnlyWhatIsPlaying() throws {
        let json = """
        [{"Id":"a","UserName":"Sam","DeviceName":"TV",
          "NowPlayingItem":{"Name":"Pilot","SeriesName":"Show","ParentIndexNumber":1,"IndexNumber":2,"RunTimeTicks":600000000},
          "PlayState":{"PositionTicks":150000000,"IsPaused":true,"PlayMethod":"Transcode"}},
         {"Id":"b","UserName":"Idle","DeviceName":"Phone","PlayState":{}}]
        """
        let entries = try SessionsSnapshot.parse(Data(json.utf8), kind: .jellyfin)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.title, "Show")
        XCTAssertEqual(entries.first?.episode, "S1, E2")
        XCTAssertEqual(entries.first?.progress, 0.25)
        XCTAssertEqual(entries.first?.isPaused, true)
        XCTAssertEqual(entries.first?.isTranscoding, true)
    }

    func testEveySessions() throws {
        let json = """
        {"sessions":[{"sessionId":"a","username":"Sam","mediaTitle":"Movie","seriesTitle":"",
          "positionMs":"30000","durationMs":"120000","playMethod":"direct_play"}]}
        """
        let entry = try XCTUnwrap(SessionsSnapshot.parse(Data(json.utf8), kind: .evey).first)
        XCTAssertEqual(entry.title, "Movie")
        XCTAssertNil(entry.episode)
        XCTAssertEqual(entry.progress, 0.25)
        XCTAssertFalse(entry.isTranscoding)
    }
}
