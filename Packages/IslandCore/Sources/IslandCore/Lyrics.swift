import Foundation

/// One timed line of a song's lyrics.
public struct LyricLine: Sendable, Equatable {
    /// Seconds from the start of the track.
    public var time: TimeInterval
    /// Empty for an instrumental gap.
    public var text: String

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

/// What the player's lyrics area shows.
public enum LyricsState: Sendable, Equatable {
    /// Nothing asked for yet, or looking.
    case loading
    /// The song has no timed lyrics (or the lookup failed).
    case unavailable
    case synced([LyricLine])
}

/// The three lines on screen: the one just sung, the one being sung, the one coming.
public struct LyricsWindow: Sendable, Equatable {
    public var previous: String?
    public var current: String?
    public var next: String?
    /// Index into the lines of `current`; nil before the first line starts.
    public var index: Int?
}

public enum LyricsRules {
    /// Parse LRC text (`[01:23.45] words`). Handles several stamps on one line, drops tags like
    /// `[ar:Artist]`, applies `[offset:±ms]`, and returns lines sorted by time.
    public static func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offset: TimeInterval = 0
        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var stamps: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let t = stamp(tag) {
                    stamps.append(t)
                } else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
            }
            guard !stamps.isEmpty else { continue }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for t in stamps { lines.append(LyricLine(time: t, text: words)) }
        }
        // The offset tag says how much sooner (positive) the lyrics should appear.
        return lines.map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }.sorted { $0.time < $1.time }
    }

    /// "01:23.45", "1:23", "01:23:450"-style stamps; nil for anything else (metadata tags).
    static func stamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isNumber || $0 == "." } }) else { return nil }
        guard let minutes = Double(parts[0]) else { return nil }
        if parts.count == 3 {
            guard let seconds = Double(parts[1]), let fraction = Int(parts[2]) else { return nil }
            return minutes * 60 + seconds + Double(fraction) / pow(10, Double(parts[2].count))
        }
        guard let seconds = Double(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    /// The three lines to show at `position`. Before the first line, only `next` is set.
    public static func window(_ lines: [LyricLine], at position: TimeInterval) -> LyricsWindow {
        guard !lines.isEmpty else { return LyricsWindow() }
        // Last line that has started (binary search; lines are sorted).
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position { lo = mid + 1 } else { hi = mid }
        }
        let i = lo - 1
        return LyricsWindow(
            previous: i >= 1 ? lines[i - 1].text : nil,
            current: i >= 0 ? lines[i].text : nil,
            next: i + 1 < lines.count ? lines[i + 1].text : nil,
            index: i >= 0 ? i : nil
        )
    }

    /// Seconds at which the shown lines change after `position` (the view wakes only then).
    public static func changeTimes(_ lines: [LyricLine], after position: TimeInterval) -> [TimeInterval] {
        lines.map(\.time).filter { $0 > position }
    }

    // MARK: - Smooth following

    /// How long the scroll to a new line takes at most, in seconds.
    static let scrollDuration: TimeInterval = 0.5

    /// Index of the last line that has started at `position` (-1 before the first).
    public static func lineIndex(_ lines: [LyricLine], at position: TimeInterval) -> Int {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    /// A continuous scroll position: whole numbers when a line is settled in the middle, glides
    /// to the next number (eased) over the moments after that line starts.
    public static func scrollPosition(_ lines: [LyricLine], at position: TimeInterval) -> Double {
        let i = lineIndex(lines, at: position)
        guard i >= 0 else { return -1 }
        let gap = i > 0 ? lines[i].time - lines[i - 1].time : scrollDuration
        let dur = max(0.15, min(scrollDuration, gap * 0.6))
        let t = min(1, max(0, (position - lines[i].time) / dur))
        // Ease-out quint: quick start, long soft landing.
        let eased = 1 - pow(1 - t, 5)
        return Double(i - 1) + eased
    }

    /// How far through line `i` the singing is, 0...1, spread over its words by length: each
    /// word fills in turn. The line is considered sung over a span that fits its length, not
    /// the whole gap to the next line (so a long pause doesn't stretch the last word).
    public static func lineFill(_ lines: [LyricLine], index i: Int, at position: TimeInterval) -> Double {
        guard lines.indices.contains(i) else { return 0 }
        let line = lines[i]
        let chars = Double(line.text.count)
        guard chars > 0 else { return 0 }
        let gap = i + 1 < lines.count ? lines[i + 1].time - line.time : .infinity
        let span = min(gap * 0.92, max(0.8, chars * 0.075))
        return min(1, max(0, (position - line.time) / span))
    }

    /// Where the fill edge sits, as a fraction of the line's characters: it moves word by word,
    /// easing through each word so the highlight lands on word ends, not mid-word.
    public static func wordEdge(_ text: String, fill: Double) -> Double {
        let words = text.split(separator: " ", omittingEmptySubsequences: true)
        let total = Double(text.count)
        guard total > 0, !words.isEmpty, fill > 0 else { return 0 }
        guard fill < 1 else { return 1 }
        // Each word owns a share of the fill proportional to its length.
        let letters = words.reduce(0) { $0 + $1.count }
        var done = 0.0, charsBefore = 0.0
        for w in words {
            let share = Double(w.count) / Double(letters)
            let end = done + share
            if fill < end {
                let local = (fill - done) / share
                let eased = local * local * (3 - 2 * local)   // smoothstep inside the word
                return (charsBefore + Double(w.count) * eased) / total
            }
            done = end
            charsBefore += Double(w.count) + 1
        }
        return 1
    }
}
