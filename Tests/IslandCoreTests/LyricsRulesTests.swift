import XCTest
@testable import IslandCore

final class LyricsRulesTests: XCTestCase {
    func testParsesStampsAndSkipsTags() {
        let lrc = """
        [ar:Someone]
        [ti:A Song]
        [00:12.50] First line
        [00:05.00]Intro words
        [01:02.5][02:00]Chorus
        [03:00.000]
        no stamp here
        """
        let lines = LyricsRules.parseLRC(lrc)
        XCTAssertEqual(lines.map(\.text), ["Intro words", "First line", "Chorus", "Chorus", ""])
        XCTAssertEqual(lines.map(\.time), [5, 12.5, 62.5, 120, 180])
    }

    func testOffsetShiftsLinesEarlier() {
        let lines = LyricsRules.parseLRC("[offset:+500]\n[00:10.00]A\n[00:00.20]B")
        XCTAssertEqual(lines.map(\.time), [0, 9.5])
    }

    func testThreeDigitFractionAndNoFraction() {
        XCTAssertEqual(LyricsRules.parseLRC("[01:02.345]x").first?.time ?? 0, 62.345, accuracy: 0.0001)
        XCTAssertEqual(LyricsRules.parseLRC("[1:02]x").first?.time, 62)
    }

    func testWindowFollowsPosition() {
        let lines = ["a", "b", "c"].enumerated().map { LyricLine(time: Double($0.offset + 1) * 10, text: $0.element) }
        XCTAssertEqual(LyricsRules.window(lines, at: 3), LyricsWindow(previous: nil, current: nil, next: "a", index: nil))
        XCTAssertEqual(LyricsRules.window(lines, at: 10), LyricsWindow(previous: nil, current: "a", next: "b", index: 0))
        XCTAssertEqual(LyricsRules.window(lines, at: 25), LyricsWindow(previous: "a", current: "b", next: "c", index: 1))
        XCTAssertEqual(LyricsRules.window(lines, at: 99), LyricsWindow(previous: "b", current: "c", next: nil, index: 2))
        XCTAssertEqual(LyricsRules.window([], at: 5), LyricsWindow())
    }

    func testChangeTimesAreTheFutureLines() {
        let lines = [10.0, 20, 30].map { LyricLine(time: $0, text: "x") }
        XCTAssertEqual(LyricsRules.changeTimes(lines, after: 20), [30])
        XCTAssertEqual(LyricsRules.changeTimes(lines, after: 0), [10, 20, 30])
    }
}

final class LyricsSmoothingTests: XCTestCase {
    private let lines = [LyricLine(time: 1, text: "hello world"), LyricLine(time: 5, text: "second line"), LyricLine(time: 9, text: "third")]

    func testScrollPositionSettlesAndGlides() {
        XCTAssertEqual(LyricsRules.scrollPosition(lines, at: 0), -1)
        XCTAssertEqual(LyricsRules.scrollPosition(lines, at: 3), 0, accuracy: 0.0001)
        let mid = LyricsRules.scrollPosition(lines, at: 5.1)
        XCTAssertTrue(mid > 0 && mid < 1)
        XCTAssertEqual(LyricsRules.scrollPosition(lines, at: 6), 1, accuracy: 0.0001)
    }

    func testWordEdgeMovesMonotonically() {
        var last = -1.0
        for f in stride(from: 0.0, through: 1.0, by: 0.05) {
            let e = LyricsRules.wordEdge("hello world", fill: f)
            XCTAssertGreaterThanOrEqual(e, last)
            last = e
        }
        XCTAssertEqual(LyricsRules.wordEdge("hello world", fill: 1), 1)
    }

    func testLineFillClamps() {
        XCTAssertEqual(LyricsRules.lineFill(lines, index: 0, at: 0), 0)
        XCTAssertEqual(LyricsRules.lineFill(lines, index: 0, at: 4.5), 1)
    }
}
