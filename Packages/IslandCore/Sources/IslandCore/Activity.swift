import CoreGraphics
import Foundation

/// Priority classes from PLAN.md §6.2: critical alert > HUD > call > timer-ending > media > ambient.
/// `idle` is below everything: it owns the island only when nothing else is live, and never
/// becomes a side bubble.
public enum ActivityPriority: Int, Sendable, Comparable, CaseIterable, Codable {
    case idle = -1
    case ambient = 0, media, timerEnding, call, hud, critical

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// A live activity as the island sees it. Providers (M2) and the Activity API (M5) produce these.
public struct Activity: Identifiable, Sendable, Equatable {
    public var id: String
    public var priority: ActivityPriority
    public var title: String
    public var subtitle: String?
    /// SF Symbol for the compact leading ear and side bubbles.
    public var symbol: String
    /// Compact trailing ear: short text (e.g. "4:12") or a symbol.
    public var trailingText: String?
    public var trailingSymbol: String?
    /// 0…1, drawn as a ring/bar where relevant.
    public var progress: Double?
    /// Last meaningful change; recency breaks priority ties.
    public var updatedAt: Date
    /// Contextual accent for glyphs, bars and rings (album art colour, battery green…). nil = system accent.
    public var tint: ActivityTint?
    /// Square artwork (album art) shown instead of the glyph where there's room.
    public var artwork: ActivityImage?
    /// Present for Now Playing: drives the bars, the scrubber and the transport controls.
    public var media: MediaState?
    /// Present for level HUDs (volume, brightness, keyboard backlight): drawn as a bar with a value.
    public var level: LevelState?
    /// Present for calendar activities (the panel shows time, place and a Join button).
    public var calendarEvent: CalendarEvent?
    /// Present for a file going to or coming from a phone (the panel shows the code, progress and choices).
    public var share: ShareState?
    /// A button on the open card ("Turn Off", "Stop"). Pressing it calls the coordinator's
    /// `onActivityAction` with this activity's id.
    public var actionTitle: String?
    /// The app behind the activity (bundle id). Clicking the open card brings it forward.
    public var appBundleID: String?
    /// The open card shows a × on hover that ends it (Activity API activities: the person can always remove what
    /// a script put there).
    public var dismissible = false

    public init(id: String, priority: ActivityPriority, title: String, subtitle: String? = nil, symbol: String,
                trailingText: String? = nil, trailingSymbol: String? = nil, progress: Double? = nil, updatedAt: Date = .now,
                tint: ActivityTint? = nil, artwork: ActivityImage? = nil, media: MediaState? = nil, level: LevelState? = nil,
                calendarEvent: CalendarEvent? = nil) {
        self.id = id
        self.priority = priority
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.trailingText = trailingText
        self.trailingSymbol = trailingSymbol
        self.progress = progress
        self.updatedAt = updatedAt
        self.tint = tint
        self.artwork = artwork
        self.media = media
        self.level = level
        self.calendarEvent = calendarEvent
    }
}

/// An sRGB colour that can cross actors and be compared (SwiftUI/AppKit colours can't, cheaply).
public struct ActivityTint: Sendable, Equatable, Hashable, Codable {
    public var red: Double, green: Double, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }

    public static let green = ActivityTint(red: 0.20, green: 0.84, blue: 0.29)   // systemGreen (dark)
    public static let orange = ActivityTint(red: 1.00, green: 0.62, blue: 0.04)  // systemOrange (dark)
    public static let red = ActivityTint(red: 1.00, green: 0.27, blue: 0.23)     // systemRed (dark)
    public static let yellow = ActivityTint(red: 1.00, green: 0.84, blue: 0.04)  // systemYellow (dark)
    public static let sky = ActivityTint(red: 0.25, green: 0.62, blue: 1.00)     // systemBlue, lifted for 4.5:1 on black

    /// "#RRGGBB" (how a custom accent is stored).
    public var hex: String {
        func c(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(red), c(green), c(blue))
    }

    public init?(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue)
    }

    /// Contrast against pure black (the island).
    public var contrastOnBlack: Double { (luminance + 0.05) / 0.05 }

    /// The same hue mixed toward white just enough to reach 4.5:1 on black, so any colour the user
    /// picks still reads as text and glyphs in the island. Light enough colours are left alone.
    public var readableOnBlack: ActivityTint {
        var t = 0.0
        var out = self
        while out.contrastOnBlack < 4.5, t < 1 {
            t += 0.02
            out = ActivityTint(red: red + (1 - red) * t, green: green + (1 - green) * t, blue: blue + (1 - blue) * t)
        }
        return out
    }
}

/// Artwork compared by identity, not by pixels, so re-arbitrating never hashes megabytes.
public struct ActivityImage: Sendable, Equatable {
    public let id: String
    public let image: CGImage

    public init(id: String, image: CGImage) {
        self.id = id
        self.image = image
    }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Now Playing state. Elapsed time is extrapolated from `elapsedAt` while playing, so nothing ticks.
public struct MediaState: Sendable, Equatable {
    public var isPlaying: Bool
    public var duration: TimeInterval?
    public var elapsed: TimeInterval?
    /// When `elapsed` was sampled.
    public var elapsedAt: Date
    public var rate: Double
    /// Bundle identifier of the app that's playing (for its icon and "open app").
    public var bundleID: String?
    /// False when the source can't be controlled (fallback path without Automation permission).
    public var canControl: Bool
    /// What the player supports beyond play/pause (from its MediaRemote command list).
    public var capabilities: MediaCapabilities
    /// Player-published state, where it publishes it (Apple Music does; Spotify doesn't).
    public var shuffleOn: Bool?
    public var repeatMode: RepeatMode?
    public var liked: Bool?
    public var isExplicit: Bool

    public init(isPlaying: Bool, duration: TimeInterval? = nil, elapsed: TimeInterval? = nil, elapsedAt: Date = .now,
                rate: Double = 1, bundleID: String? = nil, canControl: Bool = true,
                capabilities: MediaCapabilities = [.nextPrevious, .seek], shuffleOn: Bool? = nil, repeatMode: RepeatMode? = nil,
                liked: Bool? = nil, isExplicit: Bool = false) {
        self.isPlaying = isPlaying
        self.duration = duration
        self.elapsed = elapsed
        self.elapsedAt = elapsedAt
        self.rate = rate
        self.bundleID = bundleID
        self.canControl = canControl
        self.capabilities = capabilities
        self.shuffleOn = shuffleOn
        self.repeatMode = repeatMode
        self.liked = liked
        self.isExplicit = isExplicit
    }

    /// Playback position at `date`, clamped to the track.
    public func position(at date: Date) -> TimeInterval? {
        guard let elapsed else { return nil }
        var p = elapsed
        if isPlaying { p += max(0, date.timeIntervalSince(elapsedAt)) * rate }
        if let duration, duration > 0 { p = min(p, duration) }
        return max(0, p)
    }
}

/// Controls a player supports, derived from its MediaRemote command ids (see `init(commands:)`).
public struct MediaCapabilities: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let nextPrevious = MediaCapabilities(rawValue: 1 << 0)
    public static let seek = MediaCapabilities(rawValue: 1 << 1)
    public static let shuffle = MediaCapabilities(rawValue: 1 << 2)
    public static let `repeat` = MediaCapabilities(rawValue: 1 << 3)
    public static let like = MediaCapabilities(rawValue: 1 << 4)
    public static let rate = MediaCapabilities(rawValue: 1 << 5)
    /// Skip ±15/30 s (podcasts, audiobooks).
    public static let skipInterval = MediaCapabilities(rawValue: 1 << 6)

    /// MRMediaRemoteCommand ids: 4/5 next/previous, 6/26 shuffle, 7/25 repeat, 17/18 skip
    /// interval, 19 rate, 21 like, 24 seek to position.
    public init(commands: [Int]) {
        var c: MediaCapabilities = []
        let s = Set(commands)
        if s.contains(4) || s.contains(5) { c.insert(.nextPrevious) }
        if s.contains(24) { c.insert(.seek) }
        if s.contains(6) || s.contains(26) { c.insert(.shuffle) }
        if s.contains(7) || s.contains(25) { c.insert(.repeat) }
        if s.contains(21) { c.insert(.like) }
        if s.contains(19) { c.insert(.rate) }
        if s.contains(17) || s.contains(18) { c.insert(.skipInterval) }
        self = c
    }
}

public enum RepeatMode: Int, Sendable, Equatable, CaseIterable {
    case off = 0, one = 1, all = 2

    /// MediaRemote's encoding: 1 off, 2 one, 3 all (0 = unknown).
    /// MediaRemote's encoding of this mode.
    public var mediaRemote: Int {
        switch self {
        case .off: 1
        case .one: 2
        case .all: 3
        }
    }

    public init?(mediaRemote v: Int) {
        switch v {
        case 1: self = .off
        case 2: self = .one
        case 3: self = .all
        default: return nil
        }
    }
}

/// A level HUD's value. `muted`/`unavailable` change the glyph and dim the bar.
public struct LevelState: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable, CaseIterable, Codable { case volume, brightness, keyboard }
    public var kind: Kind
    public var value: Double
    public var muted: Bool
    /// Output device for volume ("AirPods Pro"), the display or keyboard otherwise.
    public var deviceName: String?
    /// Volume in dB as the device reports it (nil when it doesn't).
    public var decibels: Double?
    /// A press past either end: −1 at 0%, +1 at 100%. `bumpCount` changes on every such press,
    /// so the view can replay its overshoot bounce.
    public var bump: Int
    public var bumpCount: Int

    public init(kind: Kind, value: Double, muted: Bool = false, deviceName: String? = nil, decibels: Double? = nil,
                bump: Int = 0, bumpCount: Int = 0) {
        self.kind = kind
        self.value = value
        self.muted = muted
        self.deviceName = deviceName
        self.decibels = decibels
        self.bump = bump
        self.bumpCount = bumpCount
    }

    /// SF Symbol that matches the level, the way macOS picks its own HUD glyphs.
    public var symbol: String {
        switch kind {
        case .volume:
            if muted || value <= 0 { return "speaker.slash.fill" }
            if value < 0.34 { return "speaker.wave.1.fill" }
            if value < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .brightness:
            return value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .keyboard:
            return value <= 0 ? "light.min" : "light.max"
        }
    }

    /// Short label for the HUD's left ear.
    public var shortTitle: String {
        switch kind {
        case .volume: "Sound"
        case .brightness: "Display"
        case .keyboard: "Keyboard"
        }
    }

    public var title: String {
        switch kind {
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .keyboard: "Keyboard Brightness"
        }
    }
}

/// How a level HUD looks (HUD style options). Codable, stored per HUD kind in preferences.
public struct HUDStyle: Sendable, Equatable, Codable, Hashable {
    public enum Color: String, Sendable, Codable, CaseIterable { case white, accent, colored }
    public enum Label: String, Sendable, Codable, CaseIterable { case title, device, none }
    public enum Value: String, Sendable, Codable, CaseIterable { case none, percent, decibels }

    public var color: Color = .white
    public var glow = false
    public var gradient = false
    public var label: Label = .title
    public var value: Value = .none
    /// Stretch-and-bounce when you press past 0% or 100%.
    public var overshoot = true

    public init(color: Color = .white, glow: Bool = false, gradient: Bool = false, label: Label = .title,
                value: Value = .none, overshoot: Bool = true) {
        self.color = color
        self.glow = glow
        self.gradient = gradient
        self.label = label
        self.value = value
        self.overshoot = overshoot
    }

    public static let `default` = HUDStyle()

    /// The value text for a level, or nil when the style shows none (or dB isn't available).
    public func valueText(for level: LevelState) -> String? {
        switch value {
        case .none: return nil
        case .percent: return "\(Int((min(1, max(0, level.value)) * 100).rounded()))%"
        case .decibels:
            let percent = "\(Int((min(1, max(0, level.value)) * 100).rounded()))%"
            guard level.kind == .volume else { return percent }
            if level.muted { return "−∞ dB" }
            // Many USB/HDMI/AirPlay outputs report no dB: show percent rather than an empty slot.
            guard let db = level.decibels, db.isFinite else { return percent }
            return String(format: "%.0f dB", db).replacingOccurrences(of: "-", with: "\u{2212}")
        }
    }

    /// The left-ear text: the HUD's name, the device, or nothing.
    public func labelText(for level: LevelState) -> String? {
        switch label {
        case .title: level.shortTitle
        case .device: level.deviceName ?? level.shortTitle
        case .none: nil
        }
    }
}

/// Where providers send what they see. The coordinator implements it; tests use a fake.
@MainActor
public protocol ActivitySink: AnyObject {
    func upsert(_ activity: Activity)
    func end(_ id: String)
    /// Transient alert (queued behind other peeks).
    func peek(_ activity: Activity, duration: Duration)
    /// A level HUD: shown at once, updated in place on repeat presses, timer restarted.
    func showLevel(_ activity: Activity)
    /// Whether a HUD would actually be visible right now (not paused, hidden or in full screen).
    /// Media-key replacement passes keys through to macOS when this is false.
    var canShowHUD: Bool { get }
}

public struct ArbiterResult: Sendable, Equatable {
    /// Owns the island (compact ears).
    public var primary: Activity?
    /// The primary activity unless it's only the idle filler (the open panel shows Home instead).
    public var livePrimary: Activity? { primary?.priority == .idle ? nil : primary }
    /// Up to `maxBubbles` secondary activities shown as side bubbles.
    public var bubbles: [Activity]
    /// Everything else, in order; they move up as others end.
    public var waiting: [Activity]

    public static let empty = ArbiterResult(primary: nil, bubbles: [], waiting: [])
}

/// Decides which activity is primary, which become side bubbles and which wait (PLAN.md §6.2).
/// Pure, so every rule is unit-tested.
///
/// Order:
/// 1. Critical alerts always win (newest first). Nothing a user does can bury one.
/// 2. The activity the user swiped to (`focused`) comes next.
/// 3. Then pinned activities, newest first.
/// 4. Then by priority class, then recency.
/// Activities the user dismissed are hidden until they update again (`updatedAt` > dismissal time).
public enum ActivityArbiter {
    public static let maxBubbles = 2

    public static func arbitrate(
        _ activities: [Activity],
        pinned: Set<String> = [],
        focused: String? = nil,
        dismissed: [String: Date] = [:],
        maxBubbles: Int = maxBubbles
    ) -> ArbiterResult {
        let visible = activities.filter { a in
            guard let at = dismissed[a.id] else { return true }
            return a.updatedAt > at || a.priority == .critical
        }
        // Idle activities fill an otherwise empty island; they never queue behind live ones.
        let live = visible.filter { $0.priority != .idle }
        if live.isEmpty, let idle = order(visible, pinned: [], focused: nil).first {
            return ArbiterResult(primary: idle, bubbles: [], waiting: [])
        }
        let ordered = order(live, pinned: pinned, focused: focused)
        guard let first = ordered.first else { return .empty }
        let rest = Array(ordered.dropFirst())
        return ArbiterResult(primary: first, bubbles: Array(rest.prefix(maxBubbles)), waiting: Array(rest.dropFirst(maxBubbles)))
    }

    public static func order(_ activities: [Activity], pinned: Set<String>, focused: String?) -> [Activity] {
        func tier(_ a: Activity) -> Int {
            if a.priority == .critical { return 3 }
            if a.id == focused { return 2 }
            if pinned.contains(a.id) { return 1 }
            return 0
        }
        return activities.sorted { a, b in
            let ta = tier(a), tb = tier(b)
            if ta != tb { return ta > tb }
            if a.priority != b.priority { return a.priority > b.priority }
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            return a.id < b.id // stable, deterministic
        }
    }

    /// The activity a horizontal swipe should focus, or `nil` at either end (the caller rubber-bands).
    /// Steps through the *unfocused* order, so repeated swipes walk the whole list instead of
    /// ping-ponging between two activities. Critical alerts can't be swiped away.
    public static func cycle(
        _ activities: [Activity],
        pinned: Set<String> = [],
        dismissed: [String: Date] = [:],
        current: String?,
        forward: Bool
    ) -> String? {
        let visible = activities.filter { a in
            guard a.priority != .idle else { return false }
            guard let at = dismissed[a.id] else { return true }
            return a.updatedAt > at || a.priority == .critical
        }
        let base = order(visible, pinned: pinned, focused: nil)
        guard base.first?.priority != .critical,
              let i = base.firstIndex(where: { $0.id == current }) else { return nil }
        let j = forward ? i + 1 : i - 1
        return base.indices.contains(j) ? base[j].id : nil
    }
}
