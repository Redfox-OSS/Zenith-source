import ActivityAPI
import AppKit
import IslandCore
import IslandRender
import IslandUI
import Observation
import os
import Providers

/// Starts and stops the M2 · Pulse providers as their Settings toggles change. Each provider is
/// event-driven, so an enabled provider with nothing happening costs nothing.
@MainActor
final class PulseController {
    private let coordinator: IslandCoordinator
    private let prefs: ZenithPreferences
    private lazy var hud = HUDController(sink: coordinator)
    private lazy var nowPlaying = NowPlayingProvider(sink: coordinator)
    private lazy var spotifyQueue: SpotifyQueueProvider = {
        let q = SpotifyQueueProvider()
        q.auth.clientID = { [prefs] in prefs.spotifyClientID }
        q.onChange = { [coordinator] in coordinator.setUpNext($0) }
        return q
    }()
    private lazy var lyrics: LyricsProvider = {
        let l = LyricsProvider()
        l.onChange = { [coordinator] in coordinator.setLyrics($0) }
        return l
    }()
    private lazy var battery: BatteryProvider = {
        let b = BatteryProvider(sink: coordinator)
        b.lowThreshold = { [prefs] in prefs.batteryLowThreshold }
        b.playsSounds = { [prefs] in prefs.batterySounds }
        return b
    }()
    private lazy var privacy = PrivacyIndicatorProvider(sink: coordinator)
    private lazy var bluetooth = BluetoothDeviceProvider(sink: coordinator)
    private lazy var wired = WiredAudioProvider(sink: coordinator)
    private lazy var keepAwake: KeepAwakeProvider = {
        let k = KeepAwakeProvider(sink: coordinator)
        k.keepsDisplayOn = { [prefs] in prefs.keepAwakeDisplay }
        return k
    }()
    private let chime = HourlyChime()
    private lazy var timers: TimerProvider = {
        let t = TimerProvider(sink: coordinator)
        t.playsSounds = { [prefs] in prefs.timerSounds }
        t.plan = { [prefs] in prefs.pomodoroPlan }
        return t
    }()
    private lazy var downloads = DownloadsProvider(sink: coordinator)
    private lazy var api: ActivityServer = {
        let s = ActivityServer(sink: coordinator)
        s.claude.playsSound = { [prefs] in prefs.claudeDoneSound }
        s.onBuild = { [weak self] e in self?.gradleBuild(e) }
        return s
    }()
    private lazy var builds: BuildProvider = {
        let b = BuildProvider(sink: coordinator)
        b.playsSound = { [prefs] in prefs.buildSound }
        return b
    }()
    private lazy var xcodeBuilds = XcodeBuildWatcher(builds: builds)

    /// A Gradle build from Zenith's init script (Settings › Integrations › Gradle Builds).
    private func gradleBuild(_ e: GradleBuildEvent) {
        let key = "gradle:" + e.dir
        let app = e.fromIDE ? BuildProvider.androidStudio : nil
        Logger(subsystem: "dev.debz.zenith", category: "builds")
            .notice("builds: gradle \(e.ended ? (e.failed ? "failed" : "ended") : "started", privacy: .public) \(e.project)")
        if e.ended {
            builds.ended(key: key, outcome: e.failed ? .failed : .succeeded, tool: .gradle, project: e.project, app: app, sync: e.sync)
        } else {
            builds.started(key: key, tool: .gradle, project: e.project, detail: e.tasks, app: app, sync: e.sync)
        }
    }
    var apiRunning: Bool { api.isRunning }

    /// Settings › Integrations › Send a Test.
    func sendTestActivity() {
        let msg = ##"{"op":"upsert","id":"test","title":"Hello from the API","subtitle":"Ends in 8 seconds","symbol":"sparkles","trailing":"Test","tint":"#D97757","ttl":8}"##
        api.handle(Data(msg.utf8))
    }
    /// Made on first use: with phone sharing off it never exists.
    private lazy var share: ShareProvider = {
        let s = ShareProvider(sink: coordinator)
        s.present = { [coordinator] in coordinator.present(ShareProvider.activityID) }
        s.settle = { [coordinator] in coordinator.settle(ShareProvider.activityID) }
        s.isPointerOnCard = { [coordinator] in coordinator.isPointer(on: ShareProvider.activityID) }
        s.folder = { [prefs] in prefs.phoneSharingFolderURL }
        s.received = { [prefs] urls in if prefs.phoneSharingToTray, prefs.fileTrayEnabled, !urls.isEmpty { FileShelf.shared.add(urls) } }
        s.onNetworkChange = { NotificationCenter.default.post(name: .zenithStatusChanged, object: nil) }
        return s
    }()
    var shareBlocked: Bool { prefs.phoneSharing && share.networkBlocked == true }
    func sendToPhone(_ urls: [URL]) { share.send(urls) }
    /// Menu: choose files, then the code comes up in the island.
    func chooseFilesToSend() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true; p.canChooseDirectories = true; p.prompt = "Send"
        NSApp.activate()
        p.begin { [weak self] r in if r == .OK { let urls = p.urls; MainActor.assumeIsolated { self?.share.send(urls) } } }
    }
    #if DEBUG
    func previewShare(_ name: String, file: URL?) { share.preview(name, file: file) }
    #endif
    private lazy var idle = IdleActivityProvider(sink: coordinator)
    private lazy var focus = FocusProvider(sink: coordinator)
    private lazy var weather: WeatherProvider = {
        let w = WeatherProvider()
        w.onUpdate = { [coordinator] s in coordinator.setWeather(s) }
        return w
    }()
    private var weatherPlace: WeatherRules.Place? {
        prefs.weatherPlace.isEmpty ? nil
            : WeatherRules.Place(name: prefs.weatherPlace, latitude: prefs.weatherLatitude, longitude: prefs.weatherLongitude)
    }

    /// Settings: look up a typed city and keep it. Returns the place's name, or nil if not found.
    func setWeatherCity(_ city: String) async -> String? {
        guard let place = await WeatherProvider.lookUp(city) else { return nil }
        prefs.weatherLatitude = place.latitude
        prefs.weatherLongitude = place.longitude
        prefs.weatherPlace = place.name // observed: restarts the provider with the new place
        return place.name
    }
    /// Settings shows a Full Disk Access warning while this is true.
    var focusNeedsAccess: Bool { focus.state == .needsAccess }
    private lazy var calendar: CalendarProvider = {
        let c = CalendarProvider(sink: coordinator)
        c.onState = { [weak self] state in self?.coordinator.setCalendar(state) }
        return c
    }()
    private var applied: [String: Bool] = [:]
    private lazy var waveform = AudioWaveform { levels in
        if !WaveformBus.isLive { Logger(subsystem: "dev.debz.zenith", category: "waveform").info("Live waveform started") }
        WaveformBus.publish(levels)
    }
    private var mediaPlaying = false
    /// The tap was refused (audio-capture permission denied); Settings shows how to fix it.
    private(set) var waveformDenied = false

    init(coordinator: IslandCoordinator, prefs: ZenithPreferences) {
        self.coordinator = coordinator
        self.prefs = prefs
    }

    func start() {
        coordinator.onMediaAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggle: self.nowPlaying.send(.toggle)
            case .next: self.nowPlaying.send(.next)
            case .previous: self.nowPlaying.send(.previous)
            case .seek(let t): self.nowPlaying.seek(to: t)
            case .showOutputs: self.showOutputMenu()
            case .like: self.nowPlaying.send(.like)
            case .shuffle: self.nowPlaying.send(.shuffle)
            case .cycleRepeat: self.nowPlaying.send(.cycleRepeat)
            case .skip(let seconds): self.nowPlaying.send(.skip(seconds: seconds))
            case .setVolume(let v): self.setOutputVolume(v)
            case .playUpNext(let i): self.skipAhead(to: i)
            }
        }
        nowPlaying.onTrackChange = { [weak self] bundle in
            guard let self else { return }
            if bundle == PlayerScripting.spotify { self.spotifyQueue.refresh() } else { self.spotifyQueue.clear() }
        }
        nowPlaying.onTrackDetails = { [weak self] q in self?.lyrics.lookup(q) }
        nowPlaying.onPlayingChanged = { [weak self] playing in
            self?.mediaPlaying = playing
            self?.updateWaveform()
        }
        coordinator.onShareAction = { [weak self] a in self?.share.perform(a) }
        coordinator.onSendToPhone = { [weak self] urls in self?.share.send(urls) }
        apply(launch: true)
        observe()
    }

    /// A tap on Up next: press Next once per song in between, a beat apart so Spotify keeps up.
    private func skipAhead(to index: Int) {
        Task { @MainActor [weak self] in
            for n in 0...max(0, index) {
                if n > 0 { try? await Task.sleep(for: .milliseconds(180)) }
                self?.nowPlaying.send(.next)
            }
        }
    }

    var spotifyConnected: Bool { spotifyQueue.auth.isConnected }
    func connectSpotify() async -> String? {
        let error = await spotifyQueue.auth.connect()
        if error == nil, nowPlaying.sourceBundleID == PlayerScripting.spotify { spotifyQueue.refresh() }
        return error
    }
    func disconnectSpotify() {
        spotifyQueue.auth.disconnect()
        spotifyQueue.clear()
    }

    /// Now Playing items for the island's right-click menu (shuffle, repeat, speed, link, app).
    /// Only what the current player supports appears.
    func mediaMenuItems() -> [NSMenuItem] {
        guard prefs.nowPlayingEnabled, let activity = nowPlaying.lastActivity, let media = activity.media else { return [] }
        var items: [NSMenuItem] = [NSMenuItem.sectionHeader(title: activity.title)]
        let np = nowPlaying
        let caps = media.capabilities
        if caps.contains(.shuffle) {
            let i = ClosureMenuItem("Shuffle") { np.send(.shuffle) }
            i.state = media.shuffleOn == true ? .on : .off
            i.image = NSImage(systemSymbolName: "shuffle", accessibilityDescription: nil)
            items.append(i)
        }
        if caps.contains(.repeat) {
            let mode = media.repeatMode ?? .off
            if media.bundleID == PlayerScripting.spotify {
                // Spotify's script can only toggle repeat (no "one" mode).
                let i = ClosureMenuItem("Repeat") { np.send(.cycleRepeat) }
                i.state = mode == .off ? .off : .on
                i.image = NSImage(systemSymbolName: "repeat", accessibilityDescription: nil)
                items.append(i)
            } else {
                let sub = NSMenu()
                for (title, target) in [("Off", RepeatMode.off), ("All", .all), ("One", .one)] {
                    let i = ClosureMenuItem(title) { np.setRepeat(target) }
                    i.state = mode == target ? .on : .off
                    sub.addItem(i)
                }
                let item = NSMenuItem(title: "Repeat", action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: mode == .one ? "repeat.1" : "repeat", accessibilityDescription: nil)
                item.submenu = sub
                items.append(item)
            }
        }
        if caps.contains(.rate) {
            let speed = NSMenu()
            for r in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0] {
                let i = ClosureMenuItem(String(format: "%g×", r)) { np.send(.rate(r)) }
                i.state = abs(media.rate - r) < 0.01 ? .on : .off
                speed.addItem(i)
            }
            let item = NSMenuItem(title: "Playback Speed", action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "gauge.with.dots.needle.50percent", accessibilityDescription: nil)
            item.submenu = speed
            items.append(item)
        }
        if media.bundleID == PlayerScripting.spotify {
            let coordinator = self.coordinator
            let i = ClosureMenuItem("Copy Song Link") {
                Task { @MainActor in
                    // Confirm in the island either way: the copy is otherwise invisible.
                    guard let url = await PlayerScripting.spotifyLink() else {
                        coordinator.peek(Activity(id: "media.link", priority: .hud, title: "Spotify",
                                                  subtitle: "Allow in Automation", symbol: "exclamationmark.triangle.fill",
                                                  tint: .orange), duration: .milliseconds(2600))
                        return
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    coordinator.peek(Activity(id: "media.link", priority: .hud, title: "Song link", subtitle: "Copied",
                                              symbol: "link", tint: activity.tint), duration: .milliseconds(1600))
                }
            }
            i.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
            items.append(i)
        }
        if let id = media.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            let i = ClosureMenuItem("Open \(name)") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
            i.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
            items.append(i)
        }
        return items
    }

    /// The tap runs only while the setting is on and something is playing.
    private func updateWaveform() {
        let want = prefs.liveWaveform && prefs.nowPlayingEnabled && mediaPlaying
        if want, !waveform.isRunning {
            waveformDenied = !waveform.start()
            if waveformDenied { WaveformBus.end() }
        } else if !want, waveform.isRunning {
            waveform.stop()
            WaveformBus.end()
        }
    }

    /// The panel opened: refresh state that's read on demand (Spotify's shuffle/repeat).
    func panelOpened() {
        nowPlaying.refreshScriptedModes()
        if nowPlaying.sourceBundleID == PlayerScripting.spotify { spotifyQueue.refresh() }
        refreshVolume()
        coordinator.setBattery(BatteryProvider.read().map {
            BatteryLevel(percent: $0.percent, charging: $0.isCharging || ($0.isPluggedIn && !$0.isCharged), pluggedIn: $0.isPluggedIn)
        })
        if prefs.weatherEnabled { weather.refreshIfStale() }
    }
    private var lastWeatherPlace: WeatherRules.Place?

    private let systemVolume = SystemVolume()

    /// Read the default output's level for the player's slider (outputs switch, so never cached).
    private func refreshVolume() {
        guard prefs.playerVolumeSlider else { return }
        let v = systemVolume
        coordinator.setVolume(v.volume.map { OutputVolume(value: $0, muted: v.isMuted, settable: v.canSetVolume) })
    }

    /// The slider moved: set the level (and unmute), then reflect what the device actually took.
    private func setOutputVolume(_ value: Double) {
        let v = systemVolume
        guard v.canSetVolume else { return }
        if v.isMuted, value > 0 { v.isMuted = false }
        v.volume = value
        if value <= 0 { v.isMuted = true }
        refreshVolume()
    }

    /// The media panel's output button: a menu of speakers, headphones and AirPlay devices.
    private func showOutputMenu() {
        let menu = NSMenu()
        let current = AudioOutputs.defaultOutput
        for d in AudioOutputs.devices() {
            let item = ClosureMenuItem(d.name) { [weak self] in AudioOutputs.setDefaultOutput(d.id); self?.refreshVolume() }
            item.image = NSImage(systemSymbolName: d.symbol, accessibilityDescription: nil)
            item.state = d.id == current ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Sound Settings…") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
        })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Whether HUD replacement is on but waiting for Accessibility.
    var hudNeedsAccessibility: Bool { prefs.replaceSystemHUDs && !hud.isActive }

    func requestAccessibility() { hud.setEnabled(true, prompt: true) }

    private func observe() {
        withObservationTracking {
            _ = prefs.replaceSystemHUDs
            _ = prefs.nowPlayingEnabled
            _ = prefs.trackChangePeeks
            _ = prefs.cleanMediaTitles
            _ = prefs.upNextEnabled
            _ = prefs.playerLyrics
            _ = prefs.hideMediaWhileSourceActive
            _ = prefs.liveWaveform
            _ = prefs.calendarEnabled
            _ = prefs.calendarLeadMinutes
            _ = prefs.calendarSound
            _ = prefs.hiddenCalendars
            _ = prefs.batteryEnabled
            _ = prefs.privacyIndicatorEnabled
            _ = prefs.bluetoothDevicesEnabled
            _ = prefs.wiredDevicesEnabled
            _ = prefs.hourlyChime
            _ = prefs.idleActivity
            _ = prefs.downloadsEnabled
            _ = prefs.activityAPIEnabled
            _ = prefs.xcodeBuildsEnabled
            _ = prefs.focusEnabled
            _ = prefs.weatherEnabled
            _ = prefs.weatherPlace
            _ = prefs.phoneSharing
            _ = prefs.phoneSharingVisible
            _ = prefs.isPaused
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.apply(launch: false)
                self?.observe()
            }
        }
    }

    private func apply(launch: Bool) {
        // Turning HUDs on in Settings shows macOS's Accessibility prompt. At launch it's shown once
        // ever (the feature is on by default, and without the prompt nothing told you it needs
        // permission); after that the menu bar item and Settings button ask.
        let askAtLaunch = launch && !UserDefaults.standard.bool(forKey: "askedAccessibilityAtLaunch")
        toggle("hud", prefs.replaceSystemHUDs, on: { [hud] in
            if askAtLaunch { UserDefaults.standard.set(true, forKey: "askedAccessibilityAtLaunch") }
            hud.setEnabled(true, prompt: !launch || askAtLaunch)
        }, off: { [hud] in hud.setEnabled(false, prompt: false) })
        nowPlaying.peeksOnTrackChange = prefs.trackChangePeeks
        nowPlaying.cleansTitles = prefs.cleanMediaTitles
        spotifyQueue.enabled = prefs.upNextEnabled
        lyrics.enabled = prefs.playerLyrics
        if prefs.playerLyrics { lyrics.lookup(nowPlaying.currentLyricsQuery) }
        nowPlaying.hidesWhileSourceActive = prefs.hideMediaWhileSourceActive
        updateWaveform()
        toggle("nowPlaying", prefs.nowPlayingEnabled, on: nowPlaying.start, off: nowPlaying.stop)
        toggle("battery", prefs.batteryEnabled, on: battery.start, off: battery.stop)
        toggle("privacy", prefs.privacyIndicatorEnabled, on: privacy.start, off: privacy.stop)
        toggle("bluetooth", prefs.bluetoothDevicesEnabled, on: bluetooth.start, off: bluetooth.stop)
        toggle("wired", prefs.wiredDevicesEnabled, on: wired.start, off: wired.stop)
        toggle("chime", prefs.hourlyChime, on: chime.start, off: chime.stop)
        idle.set(prefs.idleActivity)
        toggle("downloads", prefs.downloadsEnabled, on: downloads.start, off: downloads.stop)
        toggle("api", prefs.activityAPIEnabled, on: api.start, off: { [api, builds] in
            api.stop()
            builds.endAll(.gradle)
        })
        toggle("xcodeBuilds", prefs.xcodeBuildsEnabled, on: xcodeBuilds.start, off: xcodeBuilds.stop)
        if prefs.phoneSharing { share.setVisible(prefs.phoneSharingVisible && !prefs.isPaused) }
        toggle("share", prefs.phoneSharing, on: { [weak self] in
            self?.share.start()
            FileShelf.shared.sendToPhone = { urls in self?.share.send(urls) }
        }, off: { [weak self] in
            self?.share.stop()
            FileShelf.shared.sendToPhone = nil
        })
        toggle("focus", prefs.focusEnabled, on: focus.start, off: focus.stop)
        // Restarted when the place changes, so a new city fetches at once.
        let place = weatherPlace
        if prefs.weatherEnabled, place != nil {
            if lastWeatherPlace != place { weather.stop(); weather.start(place: place) }
        } else if lastWeatherPlace != nil || prefs.weatherEnabled == false {
            weather.stop()
        }
        lastWeatherPlace = prefs.weatherEnabled ? place : nil
        calendar.leadMinutes = prefs.calendarLeadMinutes
        calendar.playsSoundOnStart = prefs.calendarSound
        calendar.excludedCalendars = prefs.hiddenCalendars
        // Turning Calendar on in Settings asks for access; launch never does.
        toggle("calendar", prefs.calendarEnabled, on: { [calendar] in calendar.start(requestAccess: !launch) }, off: calendar.stop)
    }

    private func toggle(_ key: String, _ value: Bool, on: () -> Void, off: () -> Void) {
        guard applied[key] != value else { return }
        let wasOn = applied[key] ?? false
        applied[key] = value
        if value { on() } else if wasOn { off() }
    }

    /// For Settings: the user's calendars, and whether access was refused.
    func calendarChoices() -> [CalendarChoice] {
        calendar.calendars().map { c in
            let rgb = c.color.usingColorSpace(.sRGB) ?? .systemRed
            return CalendarChoice(id: c.id, title: c.title,
                                  color: ActivityTint(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent)))
        }
    }

    var calendarDenied: Bool { CalendarProvider.isDenied }

    /// Settings came forward: Full Disk Access may have just been granted.
    func retryPermissions() { focus.retry() }

    /// An activity card's button was pressed.
    func performAction(for activityID: String) {
        if activityID == KeepAwakeProvider.activityID { keepAwake.stop() }
        timers.performAction(activityID)
        // API activities tell the clients that subscribed. Only `api.` ids touch `api`, so a timer's Stop never creates it.
        if activityID.hasPrefix(ActivityMessage.idPrefix) { api.performAction(activityID) }
    }

    /// An activity card's ×. Only Activity API activities have one; the server ends it and tells subscribers.
    func dismissActivity(_ activityID: String) {
        if activityID.hasPrefix(ActivityMessage.idPrefix) { api.dismiss(activityID) }
    }

    /// Debug/screenshot aid (`-ZenithKeepAwake <minutes>`, 0 = until turned off).
    func startKeepAwake(minutes: Int) { keepAwake.start(for: minutes > 0 ? .seconds(minutes * 60) : nil) }

    /// Opens Settings on the Utilities page (set by the app).
    var openUtilitiesSettings: (() -> Void)?

    /// Timer and Pomodoro submenus (menu bar and the island's right-click menu).
    func timerMenuItems() -> [NSMenuItem] {
        let t = timers
        let timerMenu = NSMenu()
        if t.isTimerRunning {
            timerMenu.addItem(ClosureMenuItem(t.isTimerPaused ? "Resume" : "Pause") { t.pauseOrResumeTimer() })
            timerMenu.addItem(ClosureMenuItem("Stop") { t.stopTimer() })
            timerMenu.addItem(.separator())
        }
        for m in [1, 3, 5, 10, 15, 25, 30, 45, 60] {
            timerMenu.addItem(ClosureMenuItem(m == 60 ? "1 Hour" : "\(m) Minute\(m == 1 ? "" : "s")") { t.startTimer(minutes: m) })
        }
        let timer = NSMenuItem(title: "Timer", action: nil, keyEquivalent: "")
        timer.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        timer.state = t.isTimerRunning ? .on : .off
        timer.submenu = timerMenu

        let pomoMenu = NSMenu()
        if let phase = t.phase {
            pomoMenu.addItem(NSMenuItem.sectionHeader(title: "\(phase.title) · \(phase.subtitle(in: t.phasePlan))"))
            pomoMenu.addItem(ClosureMenuItem(phase.isBreak ? "Skip Break" : "Skip to Break") { t.skipPhase() })
            pomoMenu.addItem(ClosureMenuItem("Stop") { t.stopPomodoro() })
        } else {
            let current = prefs.pomodoroPlan
            pomoMenu.addItem(ClosureMenuItem("Start \(current.focus)-Minute Focus") { t.startPomodoro() })
            pomoMenu.addItem(.separator())
            pomoMenu.addItem(NSMenuItem.sectionHeader(title: "Lengths"))
            // Picking a preset saves it as the plan and starts it; the checkmark is the saved plan.
            for (name, plan) in PomodoroPlan.presets {
                let item = ClosureMenuItem("Start \(name) (\(plan.focus) / \(plan.shortBreak) min)") { [prefs] in
                    prefs.pomodoroPlan = plan
                    t.startPomodoro()
                }
                item.state = plan == current ? .on : .off
                pomoMenu.addItem(item)
            }
            if let open = openUtilitiesSettings {
                let custom = ClosureMenuItem(current.presetName == nil ? "Custom (\(current.focus) / \(current.shortBreak) min)…" : "Custom Lengths…") { open() }
                custom.state = current.presetName == nil ? .on : .off
                pomoMenu.addItem(custom)
            }
        }
        let pomo = NSMenuItem(title: "Pomodoro", action: nil, keyEquivalent: "")
        pomo.image = NSImage(systemSymbolName: "brain.head.profile", accessibilityDescription: nil)
        pomo.state = t.phase != nil ? .on : .off
        pomo.submenu = pomoMenu
        return [timer, pomo]
    }

    /// Debug/screenshot aid.
    func startTimer(minutes: Int) { timers.startTimer(minutes: minutes) }
    func startPomodoro() { timers.startPomodoro() }

    /// Keep Awake submenu (menu bar and the island's right-click menu).
    func keepAwakeMenuItem() -> NSMenuItem {
        let menu = NSMenu()
        let k = keepAwake
        if k.isOn {
            let until = k.endsAt.map { "On until \($0.formatted(date: .omitted, time: .shortened))" } ?? "On until you turn it off"
            menu.addItem(NSMenuItem.sectionHeader(title: until))
        }
        let off = ClosureMenuItem("Off") { k.stop() }
        off.state = k.isOn ? .off : .on
        menu.addItem(off)
        let forever = ClosureMenuItem("Until You Turn It Off") { k.start(for: nil) }
        forever.state = k.isOn && k.endsAt == nil ? .on : .off
        menu.addItem(forever)
        menu.addItem(.separator())
        for (title, minutes) in [("For 15 Minutes", 15), ("For 1 Hour", 60), ("For 2 Hours", 120), ("For 5 Hours", 300)] {
            menu.addItem(ClosureMenuItem(title) { k.start(for: .seconds(minutes * 60)) })
        }
        let item = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
        item.state = k.isOn ? .on : .off
        item.submenu = menu
        return item
    }

    func stopAll() {
        if applied["share"] == true { share.stop() }
        idle.stop()
        timers.stopAll()
        downloads.stop()
        api.stop()
        keepAwake.stop()
        chime.stop()
        calendar.stop()
        waveform.stop()
        hud.setEnabled(false, prompt: false)
        nowPlaying.stop()
        spotifyQueue.clear()
        battery.stop()
        privacy.stop()
        bluetooth.stop()
        wired.stop()
    }
}
