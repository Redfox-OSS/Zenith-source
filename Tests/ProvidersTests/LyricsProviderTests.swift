import IslandCore
@testable import Providers
import XCTest

final class LyricsProviderTests: XCTestCase {
    func testQueryNeedsTitleAndArtistButNotLength() {
        var s = NowPlayingState(isPlaying: true, title: "T", artist: "A", album: "Al", duration: 200)
        XCTAssertEqual(LyricsQuery(s), LyricsQuery(title: "T", artist: "A", album: "Al", duration: 200))
        s.duration = nil
        XCTAssertEqual(LyricsQuery(s), LyricsQuery(title: "T", artist: "A", album: "Al", duration: nil))
        s.duration = 200
        s.artist = nil
        XCTAssertNil(LyricsQuery(s))
    }

    func testSyncedFromRecord() {
        let rec: [String: Any] = ["syncedLyrics": "[00:01.00]hi", "instrumental": false]
        XCTAssertEqual(LyricsResponse.synced(from: rec), [LyricLine(time: 1, text: "hi")])
        XCTAssertNil(LyricsResponse.synced(from: ["syncedLyrics": NSNull(), "plainLyrics": "hi"]))
        XCTAssertNil(LyricsResponse.synced(from: ["syncedLyrics": "[00:01.00]hi", "instrumental": true]))
    }

    func testBestMatchWantsTimedLyricsAndMatchingLength() {
        let list: [[String: Any]] = [
            ["duration": 300, "syncedLyrics": "[00:01.00]wrong length"],
            ["duration": 200, "syncedLyrics": NSNull()],
            ["duration": 201.5, "syncedLyrics": "[00:02.00]right"],
        ]
        XCTAssertEqual(LyricsResponse.bestMatch(in: list, duration: 200), [LyricLine(time: 2, text: "right")])
        XCTAssertNil(LyricsResponse.bestMatch(in: list, duration: 100))
        // No length known (browser-based players): the first record with timed lyrics.
        XCTAssertEqual(LyricsResponse.bestMatch(in: list, duration: nil), [LyricLine(time: 1, text: "wrong length")])
    }

    func testRequestURLKeepsTheSongIntact() throws {
        let items = [("track_name", "Rock & Roll? A+B"), ("artist_name", "A/B")]
        let url = try XCTUnwrap(LyricsProvider.url("get", items))
        XCTAssertEqual(url.host, "lrclib.net")
        let back = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map { [$0.name, $0.value ?? ""] }
        XCTAssertEqual(back, items.map { [$0.0, $0.1] })
        XCTAssertFalse(url.absoluteString.contains("+"), "a plus would be read as a space")
    }
}
