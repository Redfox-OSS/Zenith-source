import AppKit
import Carbon.HIToolbox
import IslandCore
import IslandUI
import Platform

/// Owns every island: one per display (or one that follows you), the shared activity list and its
/// arbitration, the peek queue, global shortcuts, and the rules for when islands hide.
/// Everything is event-driven; at rest nothing here runs.
@MainActor
public final class IslandCoordinator: ScreenIslandDelegate, ActivitySink {
    public let preferences: ZenithPreferences
    public private(set) var arbiterResult: ArbiterResult = .empty
    public var menuProvider: (() -> NSMenu)?
    public var onOpenSettings: (() -> Void)?
    /// Transport buttons and the scrubber in the media panel.
    public var onMediaAction: ((MediaAction) -> Void)?
    public var onStateChange: ((IslandState) -> Void)?
    /// An activity card's action button (e.g. Keep Awake's Turn Off), by activity id.
    public var onActivityAction: ((String) -> Void)?
    /// A choice on the phone sharing card, and files to send to a phone.
    public var onShareAction: ((ShareAction) -> Void)?
    public var onSendToPhone: (([URL]) -> Void)?
    /// An activity card's × (dismissible activities: those from the Activity API), by activity id.
    public var onActivityDismiss: ((String) -> Void)?

    private var islands: [UInt32: ScreenIsland] = [:]
    private var activities: [String: Activity] = [:]
    private var pinned: Set<String> = []
    private var dismissed: [String: Date] = [:]
    private var focused: String?

    private var peeks = PeekQueue()
    private var peekTask: Task<Void, Never>?
    private var peekRemaining: Duration = .zero
    private var peekShownAt: ContinuousClock.Instant?
    private var peekHovered = false

    private var toggleKey: HotKeyCenter.Token?
    private var escapeKey: HotKeyCenter.Token?
    private var observers: [NSObjectProtocol] = []
    private var skyLight: SkyLightSpace?
    private var activeDisplay: UInt32?
    private var allowsCapture = false
    private let dragWatcher = DragWatcher()
    private var outline = false

    public init(preferences: ZenithPreferences = .shared) {
        self.preferences = preferences
    }

    public func start() {
        rebuildIslands()
        observeSystem()
        observePreferences()
        setupFileTray()
        toggleKey = HotKeyCenter.shared.register(keyCode: kVK_Space, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggleFromKeyboard()
        }
    }

    // MARK: - Activities (the M2 providers and M5 Activity API call these)

    public func upsert(_ activity: Activity) {
        activities[activity.id] = activity
        rearbitrate()
    }

    public func end(_ id: String) {
        activities[id] = nil
        dismissed[id] = nil
        pinned.remove(id)
        if focused == id { focused = nil }
        rearbitrate()
    }

    public func endAll() {
        activities.removeAll()
        dismissed.removeAll()
        focused = nil
        rearbitrate()
    }

    public func setPinned(_ id: String, _ on: Bool) {
        if on { pinned.insert(id) } else { pinned.remove(id) }
        rearbitrate()
    }

    /// Transient alert (Peek). Auto-dismisses after `duration` (1.2–2.5 s); hover pauses it.
    public func peek(_ activity: Activity, duration: Duration = .milliseconds(1800)) {
        guard !preferences.isPaused else { return }
        // Callers pass durations tuned for the 2 s default; the user's peek duration scales them.
        let scaled = duration * (preferences.peekSeconds / 2.0)
        handlePeek(peeks.enqueue(.init(activity: activity, duration: scaled, isLevel: false)))
    }

    /// Level HUD (volume, brightness, keyboard). Shown at once and updated in place on repeat
    /// presses. If the panel is open, the level shows inside it instead of morphing the island.
    public func showLevel(_ activity: Activity) {
        var activity = activity
        if let l = activity.level, l.kind == .volume {
            setVolume(OutputVolume(value: l.value, muted: l.muted, settable: true))
        }
        // Accent is contextual (PLAN §5.3): while music plays, the volume bar takes the album's colour.
        if activity.level?.kind == .volume, let primary = arbiterResult.primary, primary.media != nil {
            activity.tint = primary.tint
        }
        if let open = islands.values.first(where: { $0.machine.state == .expanded }) {
            open.showInlineLevel(activity)
            return
        }
        handlePeek(peeks.enqueue(.init(activity: activity, duration: Self.levelDuration, isLevel: true)))
    }

    static let levelDuration: Duration = .milliseconds(1500)

    /// The month's events for the idle panel, on every island.
    public private(set) var calendar: CalendarPanelState = .off
    public func setCalendar(_ state: CalendarPanelState) {
        calendar = state
        for i in islands.values { i.content.model.calendar = state }
    }

    /// Today's weather for the open panel, on every island (nil hides it).
    public private(set) var weather: WeatherSnapshot?
    public func setWeather(_ w: WeatherSnapshot?) {
        weather = w
        for i in islands.values { i.content.model.weather = w }
    }

    /// The battery for the open panel's corner, on every island.
    public private(set) var battery: BatteryLevel?
    public func setBattery(_ b: BatteryLevel?) {
        guard b != battery else { return }
        battery = b
        for i in islands.values { i.content.model.battery = b }
    }

    /// The output's volume for the player's slider, on every island.
    public private(set) var volume: OutputVolume?
    public func setVolume(_ v: OutputVolume?) {
        guard v != volume else { return }
        volume = v
        for i in islands.values { i.content.model.volume = v }
    }

    /// Spotify's upcoming songs for the player card, on every island.
    public private(set) var upNext: [UpNextTrack] = []
    public func setUpNext(_ t: [UpNextTrack]) {
        guard t != upNext else { return }
        upNext = t
        for i in islands.values { i.content.model.upNext = t }
    }

    /// The playing song's lyrics for the player card, on every island.
    public private(set) var lyrics: LyricsState = .loading
    public func setLyrics(_ l: LyricsState) {
        guard l != lyrics else { return }
        lyrics = l
        for i in islands.values { i.content.model.lyrics = l; i.lyricsChanged() }
    }

    /// HUDs are visible unless Zenith is paused, hidden for a while, or hidden by a full-screen app.
    public var canShowHUD: Bool {
        guard !preferences.isPaused, hiddenUntil == nil, !islands.isEmpty else { return false }
        return islands.values.contains { !$0.isSuppressed }
    }

    private func rearbitrate() {
        arbiterResult = ActivityArbiter.arbitrate(Array(activities.values), pinned: pinned, focused: focused, dismissed: dismissed)
        for island in islands.values { island.activitiesChanged(arbiterResult, showBubbles: preferences.showSideBubbles) }
    }

    private func handlePeek(_ action: PeekQueue.Action) {
        switch action {
        case .none:
            break
        case .show(let e), .update(let e):
            for island in visibleIslands { island.showPeek(e.activity) }
            peekRemaining = e.duration
            if !peekHovered { startPeekTimer() }
        }
    }

    private func startPeekTimer() {
        peekTask?.cancel()
        peekShownAt = .now
        let remaining = peekRemaining
        peekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: remaining)
            guard let self, !Task.isCancelled else { return }
            self.peekTask = nil
            let next = self.peeks.finish()
            for island in self.islands.values { island.endPeek() }
            if let next {
                try? await Task.sleep(for: .milliseconds(250))
                guard self.peeks.current == next else { return }
                self.handlePeek(.show(next))
            }
        }
    }

    // MARK: - ScreenIslandDelegate

    public func island(_ island: ScreenIsland, didTransition t: IslandTransition) {
        if t.to == .expanded { keyboardSession = t.origin == .keyboard }
        if t.to != .expanded { keyboardSession = false; pointerInExpanded = false }
        updateEscapeKey()
        if t.from == .peek, t.to == .expanded { peekTask?.cancel(); peekTask = nil; peeks.clear(); peekHovered = false }
        onStateChange?(t.to)
        if t.to != .expanded { releaseFullScreenForDrag() }
    }

    public func island(_ island: ScreenIsland, canCycleForward forward: Bool) -> Bool {
        ActivityArbiter.cycle(Array(activities.values), pinned: pinned, dismissed: dismissed, current: arbiterResult.primary?.id, forward: forward) != nil
    }

    public func island(_ island: ScreenIsland, cycleForward forward: Bool) {
        guard let next = ActivityArbiter.cycle(Array(activities.values), pinned: pinned, dismissed: dismissed,
                                               current: arbiterResult.primary?.id, forward: forward) else { return }
        focused = next
        rearbitrate()
    }

    public func island(_ island: ScreenIsland, focus id: String) {
        guard activities[id] != nil else { return }
        focused = id
        rearbitrate()
    }

    public func islandDismissPrimary(_ island: ScreenIsland) {
        guard let p = arbiterResult.livePrimary, p.priority != .critical else { return }
        dismissed[p.id] = .now
        if focused == p.id { focused = nil }
        rearbitrate()
    }

    /// Esc belongs to the app you're typing in. Zenith only claims it while the panel was opened
    /// from the keyboard, or while the pointer is on the open island (§4.3 "never interfere").
    private var keyboardSession = false
    private var pointerInExpanded = false

    private func updateEscapeKey() {
        let anyOpen = islands.values.contains { $0.machine.state == .expanded }
        let want = anyOpen && (keyboardSession || pointerInExpanded)
        if want, escapeKey == nil {
            escapeKey = HotKeyCenter.shared.register(keyCode: kVK_Escape, modifiers: 0) { [weak self] in
                guard let self else { return }
                for i in self.islands.values { i.handle(.escape) }
            }
        } else if !want, escapeKey != nil {
            HotKeyCenter.shared.unregister(escapeKey)
            escapeKey = nil
        }
    }

    public func island(_ island: ScreenIsland, pointerInside: Bool) {
        if island.machine.state == .expanded {
            pointerInExpanded = pointerInside
            updateEscapeKey()
        }
        guard island.machine.state == .peek, peeks.current != nil else { return }
        if pointerInside, !peekHovered {
            peekHovered = true
            if let shown = peekShownAt { peekRemaining = max(.milliseconds(600), peekRemaining - (ContinuousClock.now - shown)) }
            peekTask?.cancel()
        } else if !pointerInside, peekHovered {
            peekHovered = false
            startPeekTimer()
        }
    }

    public func island(_ island: ScreenIsland, media action: MediaAction) { onMediaAction?(action) }
    public func island(_ island: ScreenIsland, action activityID: String) { onActivityAction?(activityID) }
    public func island(_ island: ScreenIsland, dismiss activityID: String) { onActivityDismiss?(activityID) }
    public func island(_ island: ScreenIsland, share action: ShareAction) { onShareAction?(action) }
    public func island(_ island: ScreenIsland, send urls: [URL]) { onSendToPhone?(urls) }

    // MARK: - Things that need an answer

    /// Opens the island on an activity by itself: where it already shows, else on the display with the pointer.
    /// Comes out over a full-screen app for it, as for a file drag.
    public func present(_ id: String) {
        guard activities[id] != nil, hiddenUntil == nil else { return }
        dismissed[id] = nil
        focused = id
        rearbitrate()
        comeOutOverFullScreen()
        (islands.values.first { $0.shows(id) } ?? islands.values.first { $0.machine.state == .expanded } ?? targetIsland())?.present(id)
    }

    /// The pointer is on the open card.
    public func isPointer(on id: String) -> Bool { islands.values.contains { $0.shows(id) && $0.isInsideIsland(Pointer.location) } }

    /// Closes the panel if it shows this activity and the pointer isn't on it.
    public func settle(_ id: String) { for i in islands.values where i.shows(id) && !i.isInsideIsland(Pointer.location) { i.handle(.pointerLeft) } }

    public func islandMenu(_ island: ScreenIsland) -> NSMenu { menuProvider?() ?? NSMenu() }

    public func islandOpenSettings(_ island: ScreenIsland) {
        island.handle(.escape)
        onOpenSettings?()
    }

    // MARK: - Commands

    public func toggleFromKeyboard() {
        guard let island = targetIsland() else { return }
        island.handle(.keyboardToggle)
    }

    public func setPaused(_ paused: Bool) {
        preferences.isPaused = paused
    }

    public func setShowsOutline(_ on: Bool) {
        outline = on
        for i in islands.values { i.showsOutline = on }
    }

    public var showsOutline: Bool { outline }

    /// Screenshot/measurement helper: apply the hover lift on every island without a pointer.
    /// Screenshot aid: open the tray as if a file drag were near (`.approaching`/`.targeted`) or just show it.
    public func showTrayForTesting(_ drop: TrayDrop) {
        guard let island = targetIsland() else { return }
        island.dragApproached(catchDrops: false)
        island.content.model.drop = drop
    }

    #if DEBUG
    public func probeDropForTesting(to path: String) async {
        try? await targetIsland()?.probeDrop().write(toFile: path, atomically: true, encoding: .utf8)
    }
    /// The island draws itself to a file (no screen recording permission needed), for comparing with a design.
    public func drawForTesting(to path: String) {
        guard let v = targetIsland()?.stage.stageView,
              let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        r.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: r)
        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    #endif

    public func flipPageForTesting(forward: Bool) {
        for i in islands.values where i.machine.state == .expanded { i.flipPageForTesting(forward: forward) }
    }

    public func setHoverLiftForTesting(_ on: Bool) {
        for i in islands.values { i.surface.setLift(on, reduceMotion: false) }
    }

    public func setAllowsCapture(_ on: Bool) {
        allowsCapture = on
        for i in islands.values { i.setAllowsCapture(on) }
    }

    public var allowsScreenCapture: Bool { allowsCapture }

    public var anyState: IslandState {
        islands.values.map(\.machine.state).max { rank($0) < rank($1) } ?? .dormant
    }

    private func rank(_ s: IslandState) -> Int { IslandState.allCases.firstIndex(of: s) ?? 0 }

    /// Benchmark driver for Tools/perf: cycles states on every island. Measurement only.
    /// `sequence` names: `activity+`, `activity-`, `press`, `escape`, `peek`, `peekEnd`.
    public func runBenchmark(cycles: Int, interval: Duration, sequence: [String]? = nil, done: @escaping @MainActor () -> Void) {
        let names = sequence ?? ["activity+", "press", "escape", "activity-"]
        let events: [IslandEvent] = names.compactMap {
            switch $0 {
            case "activity+": .primaryActivityChanged(present: true)
            case "activity-": .primaryActivityChanged(present: false)
            case "press": .press
            case "escape": .escape
            case "peek": .peekStarted
            case "peekEnd": .peekEnded
            default: nil
            }
        }
        Task { @MainActor [weak self] in
            for _ in 0..<cycles {
                for e in events {
                    guard let self else { return }
                    for i in self.islands.values { i.handle(e) }
                    try? await Task.sleep(for: interval)
                }
            }
            done()
        }
    }

    // MARK: - Displays

    private var visibleIslands: [ScreenIsland] { Array(islands.values) }

    private func wantedScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        switch preferences.displayMode {
        case .allScreens:
            return screens
        case .mainScreen:
            return screens.first.map { [$0] } ?? [] // the screen with the menu bar
        case .followCursor:
            let p = Pointer.location
            if let id = activeDisplay, let s = screens.first(where: { ScreenMetrics(screen: $0).displayID == id }) { return [s] }
            return [screens.first(where: { $0.frame.contains(p) }) ?? screens.first].compactMap { $0 }
        }
    }

    /// Rebuilds islands when displays come and go; existing islands just get new geometry.
    private func rebuildIslands() {
        let screens = wantedScreens()
        let wanted = Dictionary(screens.map { (ScreenMetrics(screen: $0).displayID, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, island) in islands where wanted[id] == nil {
            island.close()
            islands[id] = nil
        }
        if preferences.pinnedSpace, skyLight == nil { skyLight = SkyLightSpace() }
        for (id, screen) in wanted {
            if let island = islands[id] {
                island.updateGeometry(screen: screen)
            } else {
                let island = ScreenIsland(screen: screen, preferences: preferences, delegate: self)
                island.showsOutline = outline
                island.setAllowsCapture(allowsCapture)
                island.activitiesChanged(arbiterResult, showBubbles: preferences.showSideBubbles)
                island.content.model.calendar = calendar
                island.content.model.weather = weather
                island.content.model.volume = volume
                island.content.model.upNext = upNext
                island.content.model.lyrics = lyrics
                island.content.model.battery = battery
                island.setAcceptsFiles(preferences.takesDrops)
                if preferences.isPaused { island.setPaused(true) }
                islands[id] = island
                island.show()
                if preferences.pinnedSpace, let sky = skyLight {
                    island.windowNumbers.forEach(sky.adopt)
                }
            }
        }
        refreshFullScreen()
    }

    /// The island the keyboard shortcut acts on: the one under the pointer, else the main display's.
    private func targetIsland() -> ScreenIsland? {
        let p = Pointer.location
        if let s = NSScreen.screens.first(where: { $0.frame.contains(p) }), let i = islands[ScreenMetrics(screen: s).displayID] { return i }
        if let s = NSScreen.screens.first, let i = islands[ScreenMetrics(screen: s).displayID] { return i }
        return islands.values.first
    }

    private func refreshFullScreen() {
        for screen in NSScreen.screens {
            guard let island = islands[ScreenMetrics(screen: screen).displayID] else { continue }
            let fullScreen = !preferences.showInFullScreen && !fileDragInFullScreen && ScreenQueries.frontmostAppIsFullScreen(on: screen)
            island.setSuppressed(fullScreen || hiddenUntil != nil || hiddenBySystem)
        }
    }

    /// Mission Control is open, or a game is in front (each with its own setting).
    private var hiddenBySystem: Bool {
        (preferences.hideInMissionControl && missionControl.isActive)
            || (preferences.hideWhileGaming && GameDetection.isGame(NSWorkspace.shared.frontmostApplication))
    }
    private let missionControl = MissionControlWatcher()

    /// Accessibility may be granted after launch (the HUD prompt): start watching Mission Control then.
    public func accessibilityMayHaveChanged() {
        if preferences.hideInMissionControl { missionControl.start() }
    }

    // MARK: - Hide for a while (§4.2 right-click menu)

    public private(set) var hiddenUntil: Date?
    private var unhideTask: Task<Void, Never>?

    /// Hides every island for `duration` (one wakeup when it comes back), or until `unhide()`.
    public func hide(for duration: Duration) {
        hiddenUntil = Date.now.addingTimeInterval(Double(duration.components.seconds))
        refreshFullScreen()
        unhideTask?.cancel()
        unhideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.unhide()
        }
    }

    public func unhide() {
        unhideTask?.cancel()
        hiddenUntil = nil
        refreshFullScreen()
    }

    // MARK: - Observation (all notification-driven)

    private func observeSystem() {
        missionControl.onChange = { [weak self] _ in self?.refreshFullScreen() }
        if preferences.hideInMissionControl { missionControl.start() }
        let nc = NotificationCenter.default
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildIslands() }
        })
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // A Space switch always ends Mission Control (in case its exit notification was missed).
                    if name == NSWorkspace.activeSpaceDidChangeNotification { self?.missionControl.spaceChanged() }
                    self?.frontmostChanged()
                }
            })
        }
        // The Accessibility list changed (Zenith may just have been allowed): Mission Control needs it.
        observers.append(DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                self?.accessibilityMayHaveChanged()
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in })
        // Pause on sleep/lock is a no-op in M1 (nothing runs at rest); M2 providers hook in here.
    }

    private func frontmostChanged() {
        if preferences.displayMode == .followCursor {
            let p = Pointer.location
            if let s = NSScreen.screens.first(where: { $0.frame.contains(p) }) {
                let id = ScreenMetrics(screen: s).displayID
                if id != activeDisplay {
                    activeDisplay = id
                    rebuildIslands()
                    return
                }
            }
        }
        refreshFullScreen()
    }

    private func observePreferences() {
        withObservationTracking {
            _ = preferences.expandTrigger
            _ = preferences.displayMode
            _ = preferences.showInFullScreen
            _ = preferences.showSideBubbles
            _ = preferences.isPaused
            _ = preferences.pinnedSpace
            _ = preferences.fileTrayEnabled
            _ = preferences.phoneSharing
            _ = preferences.accentHex
            _ = preferences.hideInMissionControl
            _ = preferences.hideWhileGaming
            _ = preferences.islandMaterial
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.preferencesChanged()
                self?.observePreferences()
            }
        }
    }

    private var lastDisplayMode: DisplayMode?
    private var lastPinnedSpace: Bool?

    private func preferencesChanged() {
        let p = preferences
        if lastDisplayMode != p.displayMode || lastPinnedSpace != p.pinnedSpace {
            let needsNewWindows = lastPinnedSpace != nil && lastPinnedSpace != p.pinnedSpace
            lastDisplayMode = p.displayMode
            lastPinnedSpace = p.pinnedSpace
            if needsNewWindows {
                for i in islands.values { i.close() }
                islands.removeAll()
                if !p.pinnedSpace { skyLight = nil }
            }
            rebuildIslands()
        }
        for i in islands.values {
            i.setExpandTrigger(p.expandTrigger)
            i.setFullScreenBehavior(p.showInFullScreen)
            i.setPaused(p.isPaused)
            i.activitiesChanged(arbiterResult, showBubbles: p.showSideBubbles)
            i.setAcceptsFiles(p.takesDrops)
            i.updateMaterial(open: i.machine.state == .expanded, animated: false)
        }
        if p.hideInMissionControl { missionControl.start() } else { missionControl.stop() }
        updateDragWatcher()
        refreshFullScreen()
    }

    // MARK: - File tray

    private func setupFileTray() {
        dragWatcher.isNearNotch = { [weak self] p in self?.islandNear(p) != nil }
        dragWatcher.isInsideIsland = { [weak self] p in self?.islands.values.contains { $0.isInsideIsland(p) } ?? false }
        dragWatcher.onMove = { [weak self] p in
            guard let self, !self.preferences.isPaused, self.hiddenUntil == nil else {
                DragWatcher.trace("onMove blocked: paused=\(self?.preferences.isPaused ?? false) hidden=\(self?.hiddenUntil != nil)")
                return
            }
            let island = self.islandNear(p)
            DragWatcher.trace("onMove island=\(island != nil) states=\(self.islands.values.map { "\($0.machine.state) suppressed=\($0.isSuppressed) \($0.debugStageState)" })")
            island?.dragApproached()
        }
        dragWatcher.onEnd = { [weak self] in
            self?.islands.values.forEach { $0.dragEnded() }
            self?.releaseFullScreenForDrag()
        }
        dragWatcher.onFileDragBegan = { [weak self] in self?.fileDragBegan() }
        dragWatcher.isNearTop = { p in
            NSScreen.screens.contains { s in s.frame.contains(CGPoint(x: p.x, y: min(p.y, s.frame.maxY - 1))) && p.y >= s.frame.maxY - 220 }
        }
        dragWatcher.onHeldNearTop = { [weak self] in
            guard let self, !self.preferences.isPaused, self.hiddenUntil == nil else { return }
            self.islands.values.forEach { $0.showDropStrip() }
        }
        dragWatcher.onPressEnded = { [weak self] in self?.islands.values.forEach { $0.hideDropStrip() } }
        updateDragWatcher()
    }

    /// A file drag over a full-screen app: the island joins that Space for the drag (and while
    /// its tray stays open after a drop), then steps aside again.
    private var fileDragInFullScreen = false

    public func islandFileDragArrived(_ island: ScreenIsland) {
        dragWatcher.markFileDrag()
        fileDragBegan()
    }

    private func fileDragBegan() {
        DragWatcher.trace("fileDragBegan fullscreenPref=\(preferences.showInFullScreen) fs=\(NSScreen.screens.map { ScreenQueries.frontmostAppIsFullScreen(on: $0) }) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-") suppressed=\(islands.values.map(\.isSuppressed))")
        comeOutOverFullScreen()
    }

    private func comeOutOverFullScreen() {
        guard !preferences.showInFullScreen, !fileDragInFullScreen,
              NSScreen.screens.contains(where: { ScreenQueries.frontmostAppIsFullScreen(on: $0) }) else { return }
        fileDragInFullScreen = true
        for i in islands.values { i.setFullScreenBehavior(true) }
        refreshFullScreen()
    }

    private func releaseFullScreenForDrag() {
        guard fileDragInFullScreen, !dragWatcher.isTrackingFileDrag,
              !islands.values.contains(where: { $0.machine.state == .expanded }) else { return }
        fileDragInFullScreen = false
        for i in islands.values { i.setFullScreenBehavior(preferences.showInFullScreen) }
        refreshFullScreen()
    }

    private func islandNear(_ p: CGPoint) -> ScreenIsland? {
        islands.values.first { !$0.isSuppressed && $0.isInDropZone(p) }
    }

    private func updateDragWatcher() {
        if preferences.takesDrops { dragWatcher.start() } else { dragWatcher.stop() }
    }
}
