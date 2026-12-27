import Foundation
import IslandCore
import Observation

/// User preferences, persisted in `UserDefaults`. Observed by the coordinator and the Settings window.
@MainActor
@Observable
public final class ZenithPreferences {
    public static let shared = ZenithPreferences()

    @ObservationIgnored private let defaults: UserDefaults

    public var expandTrigger: ExpandTrigger { didSet { save(expandTrigger.rawValue, "expandTrigger") } }
    public var displayMode: DisplayMode { didSet { save(displayMode.rawValue, "displayMode") } }
    public var showInFullScreen: Bool { didSet { save(showInFullScreen, "showInFullScreen") } }
    public var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    /// How long the pointer rests on the notch before the island opens ("Hover duration").
    public var hoverDelayMs: Int { didSet { save(hoverDelayMs, "hoverDelayMs") } }
    public var showSideBubbles: Bool { didSet { save(showSideBubbles, "showSideBubbles") } }
    /// A custom accent ("#RRGGBB"); empty follows the macOS accent colour.
    public var accentHex: String { didSet { save(accentHex, "accentHex") } }
    /// The custom accent, lifted to read on black (nil = the system accent).
    public var accentTint: ActivityTint? { ActivityTint(hex: accentHex)?.readableOnBlack }
    /// Animation speed: Smooth (tuned default), Fast, Instant.
    public var motionSpeed: MotionSpeed { didSet { save(motionSpeed.rawValue, "motionSpeed") } }
    /// How long alerts (charging, AirPods, track changes) stay before the island settles, in seconds.
    public var peekSeconds: Double { didSet { save(peekSeconds, "peekSeconds") } }
    /// The capsule in the menu bar. Hidden, Settings is still in the island's right-click menu,
    /// and opening Zenith again from Finder or Spotlight shows Settings.
    public var showMenuBarIcon: Bool { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }
    /// Step aside while Mission Control is open (needs Accessibility).
    public var hideInMissionControl: Bool { didSet { save(hideInMissionControl, "hideInMissionControl") } }
    /// Step aside while a game is in front (its App Store category is Games).
    public var hideWhileGaming: Bool { didSet { save(hideWhileGaming, "hideWhileGaming") } }
    /// The open island's surface: Black (default), Glass or Blur.
    public var islandMaterial: IslandMaterial { didSet { save(islandMaterial.rawValue, "islandMaterial") } }
    /// Battery, clock or date in the closed island while nothing is live.
    public var idleActivity: IdleActivity { didSet { save(idleActivity.rawValue, "idleActivity") } }
    public var isPaused: Bool { didSet { save(isPaused, "isPaused") } }
    /// Experimental: put the windows in their own SkyLight space (private API, kill-switched).
    public var pinnedSpace: Bool { didSet { save(pinnedSpace, "pinnedSpace") } }

    // Live activities (M2 · Pulse)
    /// Replace the macOS volume/brightness/keyboard-light HUDs (needs Accessibility).
    public var replaceSystemHUDs: Bool { didSet { save(replaceSystemHUDs, "replaceSystemHUDs") } }
    public var nowPlayingEnabled: Bool { didSet { save(nowPlayingEnabled, "nowPlayingEnabled") } }
    public var trackChangePeeks: Bool { didSet { save(trackChangePeeks, "trackChangePeeks") } }
    /// Hide "(Remastered 2011)", "- Radio Edit" etc. in titles.
    public var cleanMediaTitles: Bool { didSet { save(cleanMediaTitles, "cleanMediaTitles") } }
    // Calendar activity. Off until turned on: it asks for Calendar access.
    public var calendarEnabled: Bool { didSet { save(calendarEnabled, "calendarEnabled") } }
    /// Minutes before an event that its countdown appears.
    public var calendarLeadMinutes: Int { didSet { save(calendarLeadMinutes, "calendarLeadMinutes") } }
    public var calendarSound: Bool { didSet { save(calendarSound, "calendarSound") } }
    /// Calendar identifiers to leave out (empty = show all).
    public var hiddenCalendars: Set<String> { didSet { defaults.set(Array(hiddenCalendars), forKey: "hiddenCalendars") } }

    // HUD styles: one per kind, or one shared when linked.
    public var linkHUDStyles: Bool { didSet { save(linkHUDStyles, "linkHUDStyles") } }
    public var hudStyles: [LevelState.Kind: HUDStyle] {
        didSet {
            let encoded = Dictionary(uniqueKeysWithValues: hudStyles.map { ($0.key.rawValue, $0.value) })
            if let d = try? JSONEncoder().encode(encoded) { defaults.set(d, forKey: "hudStyles") }
        }
    }

    /// The style a HUD of `kind` uses (the volume style when linked).
    public func hudStyle(for kind: LevelState.Kind) -> HUDStyle {
        hudStyles[linkHUDStyles ? .volume : kind] ?? .default
    }

    /// Edit the style for `kind` (all kinds when linked).
    public func setHUDStyle(_ style: HUDStyle, for kind: LevelState.Kind) {
        if linkHUDStyles {
            for k in LevelState.Kind.allCases { hudStyles[k] = style }
        } else {
            hudStyles[kind] = style
        }
    }

    /// Bars follow the actual sound (Core Audio tap; asks for audio-capture permission).
    /// A volume slider under the player's controls.
    public var playerVolumeSlider: Bool { didSet { save(playerVolumeSlider, "playerVolumeSlider") } }
    /// Three lines of timed lyrics in the player (looked up on lrclib.net, so off until chosen).
    public var playerLyrics: Bool { didSet { save(playerLyrics, "playerLyrics") } }
    /// Spotify's upcoming songs in the player (needs the person's own Spotify app: Settings › Integrations).
    public var upNextEnabled: Bool { didSet { save(upNextEnabled, "upNextEnabled") } }
    /// The Client ID of that Spotify app (a public identifier, not a secret).
    public var spotifyClientID: String { didSet { save(spotifyClientID, "spotifyClientID") } }
    public var liveWaveform: Bool { didSet { save(liveWaveform, "liveWaveform") } }
    /// Hide the media activity while its own app is in front (you're already looking at it).
    public var hideMediaWhileSourceActive: Bool { didSet { save(hideMediaWhileSourceActive, "hideMediaWhileSourceActive") } }
    public var batteryEnabled: Bool { didSet { save(batteryEnabled, "batteryEnabled") } }
    /// Warn at this battery percentage (10% and 5% always warn).
    public var batteryLowThreshold: Int { didSet { save(batteryLowThreshold, "batteryLowThreshold") } }
    public var batterySounds: Bool { didSet { save(batterySounds, "batterySounds") } }
    /// Keep Awake also keeps the display on (off = only the Mac stays awake).
    public var keepAwakeDisplay: Bool { didSet { save(keepAwakeDisplay, "keepAwakeDisplay") } }
    /// Show the active Focus (needs Full Disk Access; off until turned on).
    public var focusEnabled: Bool { didSet { save(focusEnabled, "focusEnabled") } }
    /// Today's weather in the open panel (Open-Meteo; off until turned on).
    public var weatherEnabled: Bool { didSet { save(weatherEnabled, "weatherEnabled") } }
    /// The looked-up place ("Kolkata, India") and its coordinates. Empty until the user picks a city.
    public var weatherPlace: String { didSet { save(weatherPlace, "weatherPlace") } }
    public var weatherLatitude: Double { didSet { save(weatherLatitude, "weatherLatitude") } }
    public var weatherLongitude: Double { didSet { save(weatherLongitude, "weatherLongitude") } }
    /// Downloads in progress (Safari, Chrome, Firefox) in the island.
    public var downloadsEnabled: Bool { didSet { save(downloadsEnabled, "downloadsEnabled") } }
    /// A sound when a timer ends or a Pomodoro phase changes.
    public var timerSounds: Bool { didSet { save(timerSounds, "timerSounds") } }
    /// Pomodoro lengths (Classic 25/5/15 × 4 until changed in Settings › Utilities).
    public var pomodoroPlan: PomodoroPlan {
        didSet {
            save(pomodoroPlan.focus, "pomodoroFocus")
            save(pomodoroPlan.shortBreak, "pomodoroShortBreak")
            save(pomodoroPlan.longBreak, "pomodoroLongBreak")
            save(pomodoroPlan.rounds, "pomodoroRounds")
        }
    }
    /// The local Activity API socket (scripts, the `zenith` CLI, Claude Code hooks).
    public var activityAPIEnabled: Bool { didSet { save(activityAPIEnabled, "activityAPIEnabled") } }
    /// A sound when a Claude Code turn finishes.
    public var claudeDoneSound: Bool { didSet { save(claudeDoneSound, "claudeDoneSound") } }
    /// Xcode builds in the island (watches DerivedData; off until turned on).
    public var xcodeBuildsEnabled: Bool { didSet { save(xcodeBuildsEnabled, "xcodeBuildsEnabled") } }
    /// A sound when a Gradle or Xcode build finishes.
    public var buildSound: Bool { didSet { save(buildSound, "buildSound") } }
    /// A soft sound on the hour.
    public var hourlyChime: Bool { didSet { save(hourlyChime, "hourlyChime") } }
    public var privacyIndicatorEnabled: Bool { didSet { save(privacyIndicatorEnabled, "privacyIndicatorEnabled") } }
    /// Off until the user turns it on: it triggers the Bluetooth permission prompt (§9).
    /// Wired earphones and USB audio plugging in and out (no permission needed).
    public var wiredDevicesEnabled: Bool { didSet { save(wiredDevicesEnabled, "wiredDevicesEnabled") } }
    public var bluetoothDevicesEnabled: Bool { didSet { save(bluetoothDevicesEnabled, "bluetoothDevicesEnabled") } }
    /// Drag files onto the notch to keep them in the tray (the File Tray).
    public var fileTrayEnabled: Bool { didSet { save(fileTrayEnabled, "fileTrayEnabled") } }

    /// Send files to Android phones and receive them (Quick Share over Wi-Fi). Off until turned on: it asks for
    /// Local Network access.
    public var phoneSharing: Bool { didSet { save(phoneSharing, "phoneSharing") } }
    /// Phones see this Mac when they share. Off: only sending.
    public var phoneSharingVisible: Bool { didSet { save(phoneSharingVisible, "phoneSharingVisible") } }
    /// Where received files go (empty = Downloads).
    public var phoneSharingFolder: String { didSet { save(phoneSharingFolder, "phoneSharingFolder") } }
    public var phoneSharingFolderURL: URL {
        phoneSharingFolder.isEmpty ? URL.downloadsDirectory : URL(fileURLWithPath: phoneSharingFolder, isDirectory: true)
    }
    /// Received files also go in the tray.
    public var phoneSharingToTray: Bool { didSet { save(phoneSharingToTray, "phoneSharingToTray") } }
    /// The notch takes dropped files, to keep or to send.
    public var takesDrops: Bool { fileTrayEnabled || phoneSharing }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        expandTrigger = ExpandTrigger(rawValue: defaults.string(forKey: "expandTrigger") ?? "") ?? .hover
        displayMode = DisplayMode(rawValue: defaults.string(forKey: "displayMode") ?? "") ?? .mainScreen
        showInFullScreen = Self.bool(defaults, "showInFullScreen", false)
        hapticsEnabled = Self.bool(defaults, "hapticsEnabled", true)
        hoverDelayMs = defaults.object(forKey: "hoverDelayMs") as? Int ?? 30
        showSideBubbles = Self.bool(defaults, "showSideBubbles", true)
        accentHex = defaults.string(forKey: "accentHex") ?? ""
        motionSpeed = MotionSpeed(rawValue: defaults.string(forKey: "motionSpeed") ?? "") ?? .smooth
        peekSeconds = defaults.object(forKey: "peekSeconds") as? Double ?? 2.0
        showMenuBarIcon = Self.bool(defaults, "showMenuBarIcon", true)
        isPaused = Self.bool(defaults, "isPaused", false)
        islandMaterial = IslandMaterial(stored: defaults.string(forKey: "islandMaterial"))
        idleActivity = IdleActivity(rawValue: defaults.string(forKey: "idleActivity") ?? "") ?? .off
        hideInMissionControl = Self.bool(defaults, "hideInMissionControl", true)
        hideWhileGaming = Self.bool(defaults, "hideWhileGaming", true)
        pinnedSpace = Self.bool(defaults, "pinnedSpace", false)
        replaceSystemHUDs = Self.bool(defaults, "replaceSystemHUDs", true)
        nowPlayingEnabled = Self.bool(defaults, "nowPlayingEnabled", true)
        trackChangePeeks = Self.bool(defaults, "trackChangePeeks", true)
        cleanMediaTitles = Self.bool(defaults, "cleanMediaTitles", true)
        liveWaveform = Self.bool(defaults, "liveWaveform", false)
        upNextEnabled = Self.bool(defaults, "upNextEnabled", true)
        spotifyClientID = defaults.string(forKey: "spotifyClientID") ?? ""
        playerVolumeSlider = Self.bool(defaults, "playerVolumeSlider", true)
        playerLyrics = Self.bool(defaults, "playerLyrics", false)
        linkHUDStyles = Self.bool(defaults, "linkHUDStyles", true)
        calendarEnabled = Self.bool(defaults, "calendarEnabled", false)
        calendarLeadMinutes = defaults.object(forKey: "calendarLeadMinutes") as? Int ?? 10
        calendarSound = Self.bool(defaults, "calendarSound", false)
        hiddenCalendars = Set(defaults.stringArray(forKey: "hiddenCalendars") ?? [])
        if let d = defaults.data(forKey: "hudStyles"), let raw = try? JSONDecoder().decode([String: HUDStyle].self, from: d) {
            hudStyles = Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in LevelState.Kind(rawValue: k).map { ($0, v) } })
        } else {
            hudStyles = [:]
        }
        hideMediaWhileSourceActive = Self.bool(defaults, "hideMediaWhileSourceActive", false)
        batteryEnabled = Self.bool(defaults, "batteryEnabled", true)
        batteryLowThreshold = defaults.object(forKey: "batteryLowThreshold") as? Int ?? 20
        batterySounds = Self.bool(defaults, "batterySounds", false)
        keepAwakeDisplay = Self.bool(defaults, "keepAwakeDisplay", true)
        hourlyChime = Self.bool(defaults, "hourlyChime", false)
        downloadsEnabled = Self.bool(defaults, "downloadsEnabled", true)
        timerSounds = Self.bool(defaults, "timerSounds", true)
        let c = PomodoroPlan.classic
        pomodoroPlan = PomodoroPlan(focus: Self.int(defaults, "pomodoroFocus", c.focus),
                                    shortBreak: Self.int(defaults, "pomodoroShortBreak", c.shortBreak),
                                    longBreak: Self.int(defaults, "pomodoroLongBreak", c.longBreak),
                                    rounds: Self.int(defaults, "pomodoroRounds", c.rounds)).clamped
        activityAPIEnabled = Self.bool(defaults, "activityAPIEnabled", true)
        claudeDoneSound = Self.bool(defaults, "claudeDoneSound", false)
        xcodeBuildsEnabled = Self.bool(defaults, "xcodeBuildsEnabled", false)
        buildSound = Self.bool(defaults, "buildSound", false)
        focusEnabled = Self.bool(defaults, "focusEnabled", false)
        weatherEnabled = Self.bool(defaults, "weatherEnabled", false)
        weatherPlace = defaults.string(forKey: "weatherPlace") ?? ""
        weatherLatitude = defaults.double(forKey: "weatherLatitude")
        weatherLongitude = defaults.double(forKey: "weatherLongitude")
        privacyIndicatorEnabled = Self.bool(defaults, "privacyIndicatorEnabled", true)
        bluetoothDevicesEnabled = Self.bool(defaults, "bluetoothDevicesEnabled", false)
        wiredDevicesEnabled = Self.bool(defaults, "wiredDevicesEnabled", true)
        fileTrayEnabled = Self.bool(defaults, "fileTrayEnabled", true)
        phoneSharing = Self.bool(defaults, "phoneSharing", false)
        phoneSharingVisible = Self.bool(defaults, "phoneSharingVisible", true)
        phoneSharingFolder = defaults.string(forKey: "phoneSharingFolder") ?? ""
        phoneSharingToTray = Self.bool(defaults, "phoneSharingToTray", true)
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    /// `integer(forKey:)` also accepts "25" strings (launch arguments, `defaults write -string`).
    private static func int(_ d: UserDefaults, _ key: String, _ fallback: Int) -> Int {
        d.object(forKey: key) == nil ? fallback : d.integer(forKey: key)
    }

    /// `bool(forKey:)` also accepts "YES"/"1" strings (launch arguments, `defaults write -string`).
    private static func bool(_ d: UserDefaults, _ key: String, _ fallback: Bool) -> Bool {
        d.object(forKey: key) == nil ? fallback : d.bool(forKey: key)
    }
}
