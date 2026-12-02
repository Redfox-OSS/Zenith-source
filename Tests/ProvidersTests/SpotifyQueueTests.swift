import IslandCore
@testable import Providers
import XCTest

final class SpotifyQueueTests: XCTestCase {
    func testParsesTracksAndEpisodes() {
        let json = #"""
        {"currently_playing":{"name":"Now"},"queue":[
          {"name":"One","uri":"spotify:track:1","type":"track","artists":[{"name":"A"},{"name":"B"}]},
          {"name":"","uri":"spotify:track:x","artists":[]},
          {"name":"Ep 4","uri":"spotify:episode:4","type":"episode","show":{"name":"The Show"}},
          {"name":"One","uri":"spotify:track:1","artists":[{"name":"A"}]}
        ]}
        """#
        let t = SpotifyQueueParser.parse(Data(json.utf8))
        XCTAssertEqual(t.map(\.title), ["One", "Ep 4", "One"])
        XCTAssertEqual(t.map(\.artist), ["A, B", "The Show", "A"])
        XCTAssertEqual(Set(t.map(\.id)).count, 3, "a repeated song keeps a unique id")
    }

    func testLimitAndBadInput() {
        let items = (0..<9).map { #"{"name":"S\#($0)","uri":"u\#($0)","artists":[]}"# }.joined(separator: ",")
        XCTAssertEqual(SpotifyQueueParser.parse(Data(#"{"queue":[\#(items)]}"#.utf8), limit: 4).count, 4)
        XCTAssertTrue(SpotifyQueueParser.parse(Data("nope".utf8)).isEmpty)
        XCTAssertTrue(SpotifyQueueParser.parse(Data(#"{"queue":[]}"#.utf8)).isEmpty)
    }

    func testPKCEMatchesRFCVector() {
        XCTAssertEqual(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let v = PKCE.makeVerifier()
        XCTAssertEqual(v.count, 64)
        XCTAssertNotEqual(v, PKCE.makeVerifier())
    }

    func testCallbackParsing() {
        let ok = SpotifyAuthRules.parseCallback(requestLine: "GET /callback?code=abc&state=xyz HTTP/1.1")
        XCTAssertEqual(ok?.code, "abc")
        XCTAssertEqual(ok?.state, "xyz")
        XCTAssertEqual(SpotifyAuthRules.parseCallback(requestLine: "GET /callback?error=access_denied&state=s HTTP/1.1")?.error, "access_denied")
        XCTAssertNil(SpotifyAuthRules.parseCallback(requestLine: "GET /favicon.ico HTTP/1.1"))
        XCTAssertNil(SpotifyAuthRules.parseCallback(requestLine: "POST /callback?code=a HTTP/1.1"))
    }

    func testAuthorizeURL() throws {
        let url = try XCTUnwrap(SpotifyAuthRules.authorizeURL(clientID: "cid", challenge: "ch", state: "st"))
        let items = Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["redirect_uri"], SpotifyAuthRules.redirectURI)
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertEqual(items["client_id"], "cid")
        XCTAssertNil(items["client_secret"])
    }
}
