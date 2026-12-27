import CoreGraphics
import IslandCore
import Testing

struct ShareRulesTests {
    private let grid = ShareGrid(modules: (0..<37 * 37).map { $0 % 3 == 0 })

    @Test func theCodeKeepsItsEmptyBorder() {
        #expect(grid.side == 45)
        for i in 0..<45 { for b in 0..<4 { #expect(!grid.isDark(i, b) && !grid.isDark(b, i) && !grid.isDark(i, 44 - b) && !grid.isDark(44 - b, i)) } }
        #expect(grid.isDark(4, 4))
    }

    @Test func squaresTurnOnceAndOnlyForward() {
        var last = 0
        for step in 0...50 {
            let p = Double(step) / 50
            var n = 0
            for y in 0..<45 { for x in 0..<45 where grid.hasTurned(x, y, progress: p) { n += 1 } }
            #expect(n >= last)
            // What shows is close to what has been sent: the grid is the progress bar.
            #expect(abs(Double(n) / 2025 - p) < 0.09)
            last = n
        }
        #expect(last == 2025)
        #expect(!grid.hasTurned(20, 44, progress: 0))
    }

    @Test func timeLeftReadsNaturally() {
        #expect(ShareRules.timeLeft(elapsed: 0.2, progress: 0.5) == nil)
        #expect(ShareRules.timeLeft(elapsed: 4, progress: 0.5) == "4 s left")
        #expect(ShareRules.timeLeft(elapsed: 60, progress: 0.25) == "3 min left")
        #expect(ShareRules.timeLeft(elapsed: 3600, progress: 0.25) == "3 h 0 min left")
        #expect(ShareRules.timeLeft(elapsed: 4, progress: 1) == nil)
    }

    @Test func kinds() {
        #expect(ShareRules.kind(mimes: ["video/mp4"], isLink: false) == "a video")
        #expect(ShareRules.kind(mimes: ["a/b", "c/d"], isLink: false) == "2 files")
        #expect(ShareRules.kind(mimes: [], isLink: true) == "a link")
    }

    @Test func onlyStepsThatNeedThePersonHoldTheIslandOpen() {
        for (p, want) in [(ShareState.Phase.choose, true), (.scan, true), (.waiting, true), (.offer, true), (.sending, false), (.receiving, false), (.received, false), (.failed, false), (.sent, false)] {
            #expect(ShareState(phase: p, grid: .blank).holdsOpen == want)
        }
    }

    @Test func picturesMatchTheGrid() {
        #expect(ShareArt.base(grid, .code)?.width == 45 * 9)
        #expect(ShareArt.mask(grid, progress: 0.5)?.width == 45)
        #expect(ShareArt.mini(grid, base: .connected, picture: nil, progress: 0.5)?.width == 60)
    }
}
