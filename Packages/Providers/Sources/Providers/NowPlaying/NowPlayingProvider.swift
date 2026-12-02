import AppKit
import Darwin
import IslandCore
import os

public enum MediaCommand: String, Sendable {
    case toggle, play, pause, next, previous
}

/// Extra controls, each sent the way the current player supports it.
public enum MediaExtra: Sendable, Equatable {
    case like
    case shuffle
    case cycleRepeat
    case rate(Double)
    case skip(seconds: Double)
}

/// Now Playing (PLAN.md §3.2). Runs the helper in Apple's perl, turns its event stream into the
/// island's media activity, and sends transport commands back. The helper is idle while nothing
/// changes; if it dies it restarts with backoff, and after repeated failures Zenith falls back to
/// Music/Spotify's own broadcasts.
@MainActor
public final class NowPlayingProvider {
    public static let activityID = "media.nowplaying"

    private weak var sink: ActivitySink?
    private var process: Process?
    private var input: FileHandle?
    private var failures = 0
    private var restartTask: Task<Void, Never>?
    private var pausedTimeout: Task<Void, Never>?
    private var running = false
    private var fallback: MusicAppFallback?
    private let log = Logger(subsystem: "dev.debz.zenith", category: "nowplaying")

    private var state: NowPlayingState?
    private var artwork: ActivityImage?
    private var tint: ActivityTint?
    private var pendingArtwork: (id: String, data: Data)?
    private var lastTrackKey: String?
    private var lastLyricsQuery: LyricsQuery?
    private var receivedFirstState = false

    /// Peek when the track changes while playing.
    public var peeksOnTrackChange = true
    /// Drop "(Remastered 2011)", "- Radio Edit" and the like from titles (the "hide title extras" setting).
    public var cleansTitles = false
    /// Hide the activity while the playing app is frontmost (you're already looking at it).
    public var hidesWhileSourceActive = false {
        didSet {
            guard hidesWhileSourceActive != oldValue else { return }
            observeFrontmost(hidesWhileSourceActive)
            if let s = state { lastEmitted = nil; apply(s) }
        }
    }
    private var frontmostObserver: NSObjectProtocol?
    private var sourceIsFrontmost = false

    private func observeFrontmost(_ on: Bool) {
        if let o = frontmostObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        frontmostObserver = nil
        sourceIsFrontmost = false
        guard on else { return }
        frontmostObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self else { return }
                let front = id != nil && id == self.state?.bundleID
                guard front != self.sourceIsFrontmost else { return }
                self.sourceIsFrontmost = front
                if let s = self.state { self.lastEmitted = nil; self.apply(s) }
            }
        }
        sourceIsFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == state?.bundleID
    }

    public init(sink: ActivitySink) { self.sink = sink }

    public func start() {
        guard !running else { return }
        running = true
        failures = 0
        spawn()
    }

    public func stop() {
        running = false
        noneTask?.cancel()
        noneTask = nil
        lastEmitted = nil
        restartTask?.cancel()
        pausedTimeout?.cancel()
        fallback?.stop()
        fallback = nil
        terminate()
        sink?.end(Self.activityID)
        state = nil
        reportedPlaying = false
        onTrackChange?(nil)
        lastLyricsQuery = nil
        onTrackDetails?(nil)
    }

    public func send(_ command: MediaCommand) {
        if let fallback { fallback.send(command); return }
        write("\(command.rawValue)\n")
        // Optimistic: flip the glyph now; the helper's echo confirms it a few ms later.
        if var s = state, command == .toggle || command == .play || command == .pause {
            let position = MediaState(isPlaying: s.isPlaying, elapsed: s.elapsed, elapsedAt: s.elapsedAt, rate: s.rate ?? 1).position(at: .now)
            s.isPlaying = command == .toggle ? !s.isPlaying : command == .play
            s.elapsed = position
            s.elapsedAt = .now
            apply(s)
        }
    }

    public func seek(to seconds: TimeInterval) {
        write("seek \(max(0, seconds))\n")
    }

    /// Called when playback starts or stops (drives the live waveform tap).
    public var onPlayingChanged: (@MainActor (Bool) -> Void)?
    private var reportedPlaying = false {
        didSet { if reportedPlaying != oldValue { onPlayingChanged?(reportedPlaying) } }
    }

    /// The track changed (or playback ended: nil). Carries the player's bundle id.
    public var onTrackChange: (@MainActor (String?) -> Void)?
    /// What the lyrics lookup needs, sent with each track change (nil when nothing is playing or the
    /// player doesn't say which song it is).
    public var onTrackDetails: (@MainActor (LyricsQuery?) -> Void)?
    /// The current song, for a lookup started after it began (the setting was just turned on).
    public var currentLyricsQuery: LyricsQuery? { state.flatMap(LyricsQuery.init) }

    /// The media activity as last shown (for menus).
    public private(set) var lastActivity: Activity?

    /// Spotify's shuffle/repeat, read over Apple Events (it doesn't publish them to MediaRemote).
    private var scriptedModes: (shuffle: Bool, repeating: Bool)?
    static let automationKey = "automationGranted.spotify"

    /// Re-read Spotify's modes, but only once the user has allowed Automation (never prompts).
    public func refreshScriptedModes() {
        guard state?.bundleID == PlayerScripting.spotify, UserDefaults.standard.bool(forKey: Self.automationKey) else { return }
        Task { @MainActor [weak self] in
            guard let modes = await PlayerScripting.spotifyModes(), let self else { return }
            self.applyScriptedModes(modes)
        }
    }

    private func applyScriptedModes(_ modes: (shuffle: Bool, repeating: Bool)) {
        UserDefaults.standard.set(true, forKey: Self.automationKey)
        guard scriptedModes?.shuffle != modes.shuffle || scriptedModes?.repeating != modes.repeating else { return }
        scriptedModes = modes
        if let s = state { lastEmitted = nil; apply(s) }
    }

    /// After a scripted toggle: read the new modes back (this is a user action, so a prompt is fine).
    private func confirmScriptedModes() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let modes = await PlayerScripting.spotifyModes() else { return }
            self?.applyScriptedModes(modes)
        }
    }

    /// Set a specific repeat mode (the menu's Off / All / One), where the player allows it.
    public func setRepeat(_ mode: RepeatMode) {
        if state?.commands?.contains(25) == true {
            write("repeatmode \(mode.mediaRemote)\n")
        } else if (lastActivity?.media?.repeatMode ?? .off) != mode {
            send(.cycleRepeat) // advance-only players: step until it matches (one step per click)
        }
    }

    /// Repeat cycles off → all → one → off, like Music.
    nonisolated static func nextRepeat(_ m: RepeatMode?) -> RepeatMode {
        switch m ?? .off {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    /// The current player's bundle id (for app-specific menu items).
    public var sourceBundleID: String? { state?.bundleID }
    public var capabilities: MediaCapabilities { MediaCapabilities(commands: state?.commands ?? [4, 5, 24]) }

    /// Shuffle, repeat, like, speed, skip: through MediaRemote where the player supports it,
    /// otherwise through the player's own scripting (Spotify), which asks for Automation once.
    public func send(_ extra: MediaExtra) {
        let caps = capabilities
        let bundle = state?.bundleID
        switch extra {
        case .like where caps.contains(.like):
            write("cmd 21\n")
        case .like:
            if bundle == PlayerScripting.music { PlayerScripting.run(PlayerScripting.musicToggleFavorite) }
        case .shuffle where caps.contains(.shuffle) && state?.commands != nil:
            // Advance (6) if offered, else set the mode (26): off ↔ songs.
            if state?.commands?.contains(6) == true { write("cmd 6\n") }
            else { write("shufflemode \(lastActivity?.media?.shuffleOn == true ? 1 : 3)\n") }
        case .shuffle:
            if bundle == PlayerScripting.spotify {
                PlayerScripting.run("tell application \"Spotify\" to set shuffling to not shuffling")
                confirmScriptedModes()
            }
        case .cycleRepeat where caps.contains(.repeat) && state?.commands != nil:
            if state?.commands?.contains(7) == true { write("cmd 7\n") }
            else { write("repeatmode \(Self.nextRepeat(lastActivity?.media?.repeatMode).mediaRemote)\n") }
        case .cycleRepeat:
            if bundle == PlayerScripting.spotify {
                PlayerScripting.run("tell application \"Spotify\" to set repeating to not repeating")
                confirmScriptedModes()
            }
        case .rate(let r):
            write("rate \(r)\n")
        case .skip(let s):
            write("skip \(s)\n")
        }
    }

    // MARK: - Helper process

    private func helperPaths() -> HelperPaths? {
        // Both ship in Contents/Resources (ad-hoc signed with the app).
        guard let script = Bundle.main.path(forResource: "nowplaying", ofType: "pl"),
              let lib = Bundle.main.path(forResource: "libZenithNowPlaying", ofType: "dylib") else { return nil }
        return Quarantine.prepare(HelperPaths(script: script, library: lib))
    }

    private func spawn() {
        guard running else { return }
        guard let paths = helperPaths() else {
            log.error("Now Playing helper missing; using the Music/Spotify fallback")
            startFallback()
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [paths.script, paths.library, "zenith_nowplaying_stream"]
        let out = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardInput = inp
        p.standardError = FileHandle.nullDevice
        let splitter = LineSplitter { [weak self] line in
            Task { @MainActor [weak self] in self?.receive(line) }
        }
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { splitter.feed(d) }
        }
        p.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            Task { @MainActor [weak self] in self?.helperExited(status: status) }
        }
        do {
            try p.run()
            process = p
            input = inp.fileHandleForWriting
        } catch {
            log.error("Couldn't start perl: \(error.localizedDescription, privacy: .public)")
            helperExited(status: -1)
        }
    }

    private func terminate() {
        try? input?.close() // the helper exits when stdin closes
        input = nil
        if let p = process, p.isRunning { p.terminate() }
        process = nil
    }

    private func write(_ s: String) {
        guard let input, let d = s.data(using: .utf8) else { return }
        do { try input.write(contentsOf: d) } catch { log.error("Now Playing helper write failed") }
    }

    private func helperExited(status: Int32) {
        process = nil
        input = nil
        guard running else { return }
        failures += 1
        log.error("Now Playing helper exited (\(status)); failure \(self.failures)")
        if failures >= 4 { startFallback(); return }
        let delay = Duration.seconds(1 << min(failures, 5))
        restartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.spawn()
        }
    }

    private func startFallback() {
        guard fallback == nil else { return }
        let f = MusicAppFallback { [weak self] s in self?.apply(s) }
        f.start()
        fallback = f
    }

    // MARK: - Messages

    private func receive(_ line: Data) {
        guard let msg = NowPlayingMessage(line: line) else { return }
        switch msg {
        case .ready:
            failures = 0
        case .error(let m):
            log.error("Now Playing helper: \(m, privacy: .public)")
        case .none:
            // Sources flap (a web page looping a short clip reports "nothing" between loops). End
            // the activity only if nothing comes back within a few seconds, so the island doesn't
            // grow and shrink every loop.
            receivedFirstState = true
            guard state != nil, noneTask == nil else { return }
            noneTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.noneGrace)
                guard let self, !Task.isCancelled else { return }
                self.noneTask = nil
                self.state = nil
                self.artwork = nil
                self.tint = nil
                self.lastEmitted = nil
                self.lastActivity = nil
                self.scriptedModes = nil
                self.reportedPlaying = false
                self.pausedTimeout?.cancel()
                self.sink?.end(Self.activityID)
                self.onTrackChange?(nil)
                self.lastLyricsQuery = nil
                self.onTrackDetails?(nil)
            }
        case .artwork(let id, let data):
            pendingArtwork = (id, data)
        case .state(let s):
            apply(s)
        }
    }

    static let noneGrace: Duration = .seconds(3)
    private var noneTask: Task<Void, Never>?
    private var lastEmitted: NowPlayingState?

    /// True when `new` says nothing the island doesn't already show: same track, state, art and
    /// rate, and a position that matches extrapolating the previous one. Browsers re-report the
    /// position every few seconds; redrawing for each would cost CPU for nothing.
    nonisolated static func isRedundant(_ new: NowPlayingState, after old: NowPlayingState?) -> Bool {
        guard let old, old.trackKey == new.trackKey, old.isPlaying == new.isPlaying, old.artworkID == new.artworkID,
              old.duration == new.duration, old.rate == new.rate, old.bundleID == new.bundleID,
              old.commands == new.commands, old.shuffleMode == new.shuffleMode, old.repeatMode == new.repeatMode,
              old.liked == new.liked, old.explicit == new.explicit else { return false }
        let projected = MediaState(isPlaying: old.isPlaying, duration: old.duration, elapsed: old.elapsed, elapsedAt: old.elapsedAt,
                                   rate: (old.rate ?? 0) > 0 ? old.rate! : 1).position(at: new.elapsedAt)
        guard let p = projected, let e = new.elapsed else { return projected == nil && new.elapsed == nil }
        return abs(p - e) < 1.5
    }

    private func apply(_ s: NowPlayingState) {
        noneTask?.cancel()
        noneTask = nil
        if Self.isRedundant(s, after: lastEmitted), pendingArtwork == nil || s.artworkID == nil || artwork?.id == s.artworkID {
            state = s
            return
        }
        if let id = s.artworkID, artwork?.id != id, let pending = pendingArtwork, pending.id == id {
            if let img = Artwork.decode(pending.data) {
                artwork = ActivityImage(id: id, image: img)
                tint = Artwork.accent(of: img)
            }
            pendingArtwork = nil
        }
        let trackChanged = s.trackKey != lastTrackKey
        if trackChanged, s.artworkID == nil, state?.trackKey != s.trackKey {
            // New track without artwork yet: don't show the old track's art.
            artwork = nil
            tint = nil
        }
        state = s
        guard s.title != nil else { sink?.end(Self.activityID); return }
        if hidesWhileSourceActive {
            sourceIsFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == s.bundleID
            if sourceIsFrontmost {
                lastEmitted = nil
                lastTrackKey = s.trackKey
                sink?.end(Self.activityID)
                return
            }
        }
        lastEmitted = s
        let activity = makeActivity(s)
        lastActivity = activity
        reportedPlaying = s.isPlaying
        sink?.upsert(activity)

        // The song, once the player has said enough to find it (its length may arrive after its name).
        let query = LyricsQuery(s)
        if query != lastLyricsQuery { lastLyricsQuery = query; onTrackDetails?(query) }

        if trackChanged {
            lastTrackKey = s.trackKey
            onTrackChange?(s.bundleID)
            if receivedFirstState, s.isPlaying, peeksOnTrackChange {
                sink?.peek(activity, duration: .milliseconds(2500))
            }
        }
        receivedFirstState = true

        // Paused media stays for a while (so the panel can resume it), then gets out of the way.
        pausedTimeout?.cancel()
        if !s.isPlaying {
            pausedTimeout = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(600))
                guard !Task.isCancelled else { return }
                self?.sink?.end(Self.activityID)
            }
        }
    }

    private func makeActivity(_ s: NowPlayingState) -> Activity {
        let subtitle = [s.artist, s.album].compactMap { $0 }.joined(separator: " · ")
        var caps = MediaCapabilities(commands: s.commands ?? [4, 5, 24])
        // Spotify publishes no shuffle/repeat commands through MediaRemote but scripts them.
        if s.bundleID == PlayerScripting.spotify { caps.formUnion([.shuffle, .repeat]) }
        if s.bundleID == PlayerScripting.music { caps.insert(.like) }
        let media = MediaState(isPlaying: s.isPlaying, duration: s.duration, elapsed: s.elapsed, elapsedAt: s.elapsedAt,
                               rate: (s.rate ?? 0) > 0 ? s.rate! : 1, bundleID: s.bundleID, canControl: fallback?.canControl ?? true,
                               capabilities: caps,
                               shuffleOn: s.shuffleMode.map { $0 > 1 } ?? (s.bundleID == PlayerScripting.spotify ? scriptedModes?.shuffle : nil),
                               repeatMode: s.repeatMode.flatMap(RepeatMode.init(mediaRemote:))
                                   ?? (s.bundleID == PlayerScripting.spotify ? scriptedModes.map { $0.repeating ? .all : .off } : nil),
                               liked: s.liked, isExplicit: s.explicit)
        let title = cleansTitles ? TitleCleaner.clean(s.title ?? "") : (s.title ?? "")
        return Activity(id: Self.activityID, priority: s.isPlaying ? .media : .ambient, title: title,
                        subtitle: subtitle.isEmpty ? nil : subtitle, symbol: "music.note",
                        updatedAt: .now, tint: tint, artwork: artwork, media: media)
    }
}

/// Splits a byte stream into lines. Only touched from one FileHandle's handler queue.
final class LineSplitter: @unchecked Sendable {
    private var buffer = Data()
    private let onLine: @Sendable (Data) -> Void

    init(onLine: @escaping @Sendable (Data) -> Void) { self.onLine = onLine }

    func feed(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if !line.isEmpty { onLine(Data(line)) }
        }
        if buffer.count > 8 << 20 { buffer.removeAll() } // runaway guard
    }
}

/// ADR 0002: a quarantined library makes macOS refuse it and offer "Move to Bin". Strip the flag
/// before every spawn; if the bundle is read-only (run from the DMG), use a verified copy instead.
enum Quarantine {
    static let attribute = "com.apple.quarantine"

    static func isQuarantined(_ path: String) -> Bool { getxattr(path, attribute, nil, 0, 0, 0) >= 0 }

    static func strip(_ path: String) -> Bool {
        guard isQuarantined(path) else { return true }
        return removexattr(path, attribute, 0) == 0
    }

    static func prepare<P>(_ p: P) -> P? where P: QuarantinePaths {
        if strip(p.script), strip(p.library) { return p }
        // Read-only bundle: copy both files into Application Support and strip the copies.
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = support.appendingPathComponent("Zenith/helper", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("nowplaying.pl").path
        let lib = dir.appendingPathComponent("libZenithNowPlaying.dylib").path
        for (src, dst) in [(p.script, script), (p.library, lib)] {
            try? fm.removeItem(atPath: dst)
            guard (try? fm.copyItem(atPath: src, toPath: dst)) != nil, strip(dst),
                  fm.contentsEqual(atPath: src, andPath: dst) else { return nil }
        }
        return P(script: script, library: lib)
    }
}

protocol QuarantinePaths {
    var script: String { get }
    var library: String { get }
    init(script: String, library: String)
}

struct HelperPaths: QuarantinePaths {
    let script: String
    let library: String
}
