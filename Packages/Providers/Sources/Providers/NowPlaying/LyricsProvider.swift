import Foundation
import IslandCore
import os

/// What to look up: the song the player reports.
public struct LyricsQuery: Sendable, Hashable {
    public var title: String
    public var artist: String
    public var album: String?
    /// Nil when the player doesn't report a length (browser-based players like BitChord often don't);
    /// the lookup then takes the best title and artist match.
    public var duration: TimeInterval?

    public init(title: String, artist: String, album: String?, duration: TimeInterval?) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }

    /// Nil when the player doesn't say enough to find a song (a video, a stream).
    public init?(_ s: NowPlayingState) {
        guard let title = s.title, let artist = s.artist, !title.isEmpty, !artist.isEmpty else { return nil }
        self.init(title: title, artist: artist, album: s.album, duration: s.duration.flatMap { $0 > 0 ? $0 : nil })
    }
}

public enum LyricsResponse {
    /// The timed lyrics out of an LRCLIB record, if it has any.
    public static func synced(from object: [String: Any]) -> [LyricLine]? {
        guard (object["instrumental"] as? Bool) != true, let text = object["syncedLyrics"] as? String else { return nil }
        let lines = LyricsRules.parseLRC(text)
        return lines.isEmpty ? nil : lines
    }

    /// From a search result list: the first record with timed lyrics whose length is within 3 s.
    /// Without a length to compare, the first record with timed lyrics.
    public static func bestMatch(in results: [[String: Any]], duration: TimeInterval?) -> [LyricLine]? {
        for r in results {
            if let duration {
                let d = (r["duration"] as? NSNumber)?.doubleValue ?? 0
                guard abs(d - duration) <= 3 else { continue }
            }
            if let lines = synced(from: r) { return lines }
        }
        return nil
    }
}

/// Timed lyrics for the player (ADR 0018), from LRCLIB (https://lrclib.net, free, no account).
/// One request when the song changes while the setting is on; none otherwise. Answers are kept in
/// memory so going back to a song costs nothing. Only the song's title, artist, album and length
/// leave the Mac.
@MainActor
public final class LyricsProvider {
    public var onChange: (@MainActor (LyricsState) -> Void)?
    /// The lookup is switched off by the setting; turning it off clears what's shown.
    public var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if !enabled { task?.cancel(); task = nil; current = nil; onChange?(.loading) }
        }
    }

    private var task: Task<Void, Never>?
    private var current: LyricsQuery?
    private var cache: [LyricsQuery: LyricsState] = [:]
    private var order: [LyricsQuery] = []
    private let session: URLSession
    private let log = Logger(subsystem: "dev.debz.zenith", category: "lyrics")

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.httpAdditionalHeaders = ["User-Agent": "Zenith (https://github.com/Redfox-OSS/Zenith)"]
        session = URLSession(configuration: config)
    }

    /// The song changed (nil: nothing is playing).
    public func lookup(_ query: LyricsQuery?) {
        guard enabled else { return }
        if query != nil, query == current { return }
        task?.cancel()
        task = nil
        current = query
        guard let query else { onChange?(.unavailable); return }
        if let hit = cache[query] { onChange?(hit); return }
        onChange?(.loading)
        task = Task { @MainActor [weak self] in
            let lines = await Self.fetch(query, session: self?.session)
            guard let self, !Task.isCancelled, self.current == query else { return }
            // A failed request is not remembered, so it is tried again next time.
            let state: LyricsState = lines.map { .synced($0) } ?? .unavailable
            if lines != nil { self.remember(query, state) }
            self.onChange?(state)
        }
    }

    private func remember(_ q: LyricsQuery, _ s: LyricsState) {
        cache[q] = s
        order.append(q)
        if order.count > 30 { cache[order.removeFirst()] = nil }
    }

    // MARK: - Network

    nonisolated static func url(_ path: String, _ items: [(String, String)]) -> URL? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")
        c?.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        // A "+" in a title must not be read as a space by the server.
        let query = c?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c?.percentEncodedQuery = query
        return c?.url
    }

    private static func fetch(_ q: LyricsQuery, session: URLSession?) async -> [LyricLine]? {
        guard let session else { return nil }
        var exact: [(String, String)] = [("track_name", q.title), ("artist_name", q.artist)]
        if let album = q.album { exact.append(("album_name", album)) }
        // LRCLIB's exact lookup needs the length; without it only the search below can answer.
        if let d = q.duration { exact.append(("duration", String(Int(d.rounded())))) }
        if q.duration != nil, let url = url("get", exact), let obj = await json(url, session) as? [String: Any], let lines = LyricsResponse.synced(from: obj) {
            return lines
        }
        // Titles and albums differ between catalogues; search by title and artist and match the length.
        guard let url = url("search", [("track_name", q.title), ("artist_name", q.artist)]),
              let list = await json(url, session) as? [[String: Any]] else { return nil }
        return LyricsResponse.bestMatch(in: list, duration: q.duration)
    }

    private static func json(_ url: URL, _ session: URLSession) async -> Any? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}
