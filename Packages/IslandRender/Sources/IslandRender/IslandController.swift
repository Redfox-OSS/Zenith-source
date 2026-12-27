import AppKit
import IslandCore
import IslandUI
import os
import SwiftUI

@MainActor
public protocol ScreenIslandDelegate: AnyObject {
    var arbiterResult: ArbiterResult { get }
    var preferences: ZenithPreferences { get }
    func island(_ island: ScreenIsland, didTransition t: IslandTransition)
    func island(_ island: ScreenIsland, canCycleForward forward: Bool) -> Bool
    func island(_ island: ScreenIsland, cycleForward forward: Bool)
    func island(_ island: ScreenIsland, focus id: String)
    func islandDismissPrimary(_ island: ScreenIsland)
    func island(_ island: ScreenIsland, pointerInside: Bool)
    func islandMenu(_ island: ScreenIsland) -> NSMenu
    func islandOpenSettings(_ island: ScreenIsland)
    func island(_ island: ScreenIsland, media action: MediaAction)
    func island(_ island: ScreenIsland, action activityID: String)
    /// The open card's × on a dismissible activity.
    func island(_ island: ScreenIsland, dismiss activityID: String)
    func island(_ island: ScreenIsland, share action: ShareAction)
    /// Files dropped on the "send" half of the panel.
    func island(_ island: ScreenIsland, send urls: [URL])
    /// A file drag reached this island's drop strip (AppKit says so, whatever the drag's source).
    func islandFileDragArrived(_ island: ScreenIsland)
}

/// One island on one display: the sensor and stage windows, the surface, input handling and the
/// state machine. Idle cost is the design constraint: at rest there are no timers, no event
/// monitors and no display links, only tracking areas on the sensor window.
@MainActor
public final class ScreenIsland {
    public let displayID: UInt32
    public private(set) var layout: IslandLayout
    public private(set) var machine: IslandStateMachine
    public weak var delegate: ScreenIslandDelegate?

    /// Exactly over the notch (or pill), always present.
    let sensor: SensorPanel
    /// Covers the compact ears and bubbles; only on screen while Compact. Never resized while
    /// visible: a window resize during a morph makes the window server drop frames.
    let ears: SensorPanel
    let stage: StagePanel
    let surface: IslandSurfaceView
    private let material = NSVisualEffectView()
    /// Takes file drops while a drag is under way. The island's own windows may live in a private
    /// SkyLight space ("Keep the island still during Space switches"), and the window server never
    /// routes drags there; this one stays in the normal space, on every Space and over full-screen
    /// apps. Shaped like the open panel (a near-invisible fill, so the window server hit-tests it)
    /// and shown only during a file drag.
    private lazy var catcher: StagePanel = {
        let p = StagePanel(frame: stage.frame, contains: { [weak self] pt in self?.stageContains(pt) ?? false })
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = NSWindow.Level(rawValue: IslandPanel.islandLevel.rawValue + 1)
        p.stageView.layer?.addSublayer(catcherShape)
        p.stageView.acceptsFiles = true
        return p
    }()
    private let catcherShape: CAShapeLayer = {
        let l = CAShapeLayer()
        l.fillColor = ScreenIsland.hitFill
        l.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]
        return l
    }()

    /// The strip around the notch that notices a file drag arriving, from anywhere (Finder, the
    /// Dock's stacks, any Space or full-screen app): AppKit calls it only for drags carrying files.
    /// Shown only while a held drag is near the top of the screen.
    private lazy var strip: StagePanel = {
        let p = StagePanel(frame: dropStripFrame, contains: { _ in true })
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = NSWindow.Level(rawValue: IslandPanel.islandLevel.rawValue + 1)
        p.stageView.layer?.backgroundColor = ScreenIsland.hitFill
        p.stageView.acceptsFiles = true
        p.stageView.dropHandler = DropHandler(
            entered: { [weak self] in self?.stripEntered() },
            exited: {},
            perform: { [weak self] urls in self?.performDrop(urls) ?? false })
        return p
    }()

    /// The window server only routes clicks and drops to pixels with some alpha. Black, not white:
    /// faint white shows as a lighter patch over a dark wallpaper, faint black never does.
    static let hitFill = CGColor(gray: 0, alpha: 0.01)

    /// Takes the drop windows down once the mouse button is up, however the drag ended. They take
    /// every click over their area while shown, so they must never outlive a drag. Polls only while
    /// one of them is up.
    private var dropWindowGuard: Task<Void, Never>?

    private func armDropWindowGuard() {
        guard dropWindowGuard == nil else { return }
        dropWindowGuard = Task { @MainActor [weak self] in
            var upSince: Date?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled else { return }
                guard self.catcher.isVisible || self.strip.isVisible else { break }
                if CGEventSource.buttonState(.combinedSessionState, button: .left) { upSince = nil; continue }
                // A drop lands on button-up; give it time before pulling the target away.
                let since = upSince ?? Date()
                upSince = since
                guard Date().timeIntervalSince(since) >= 0.3 else { continue }
                self.hideDropStrip()
                self.dragEnded()
                break
            }
            self?.dropWindowGuard = nil
        }
    }

    private var dropStripFrame: CGRect {
        let top = layout.notch.screenFrame.maxY
        let w: CGFloat = 640, h: CGFloat = 80
        return CGRect(x: layout.notch.midX - w / 2, y: top - h, width: w, height: h).intersection(layout.notch.screenFrame)
    }

    public func showDropStrip() {
        guard delegate?.preferences.takesDrops == true else { return }
        if strip.frame != dropStripFrame { strip.setFrame(dropStripFrame, display: false) }
        strip.ignoresMouseEvents = false
        if !strip.isVisible { strip.orderFrontRegardless() }
        armDropWindowGuard()
        // The panel's catcher, if showing, stays above the strip.
        if catcher.isVisible { catcher.orderFrontRegardless() }
    }

    public func hideDropStrip() {
        guard strip.isVisible else { return }
        strip.ignoresMouseEvents = true
        strip.orderOut(nil)
    }

    private func stripEntered() {
        delegate?.islandFileDragArrived(self) // may bring the island out over a full-screen app first
        dragApproached()
    }

    private func showCatcher() {
        catcher.setFrame(stage.frame, display: false)
        catcherShape.frame = catcher.stageView.bounds
        catcherShape.path = IslandPathBuilder.path(for: surface.spec(for: .expanded), centerX: layout.stageSize.width / 2)
        catcher.ignoresMouseEvents = false
        if !catcher.isVisible { catcher.orderFrontRegardless() }
        stage.ignoresMouseEvents = true
        sensorsYield(true)
        armDropWindowGuard()
    }

    private func hideCatcher() {
        guard catcher.isVisible else { return }
        catcher.ignoresMouseEvents = true
        catcher.orderOut(nil)
        sensorsYield(false)
        updateMouseCapture(at: Pointer.location)
    }
    let content: ContentHost

    private var hoverTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var monitors: [Any] = []
    private var moves: [(t: TimeInterval, p: CGPoint)] = []
    private var gesture: Gesture?
    private var suppressed = false
    private var pillBlocked = false
    private var pointerInside = false
    private let log = Logger(subsystem: "dev.debz.zenith", category: "island")
    private let signposter = OSSignposter(subsystem: "dev.debz.zenith", category: .pointsOfInterest)

    /// Hover must dwell this long, slowly, before the island opens (§4.2).
    /// Hover intent dwell; the user can change it (Settings › General › Open delay, default 30 ms).
    var hoverDwell: Duration { .milliseconds(delegate?.preferences.hoverDelayMs ?? 30) }
    /// Faster than this (points per second) is a sweep toward the menu bar, not intent.
    /// A pointer thrown at the notch stops dead at the top edge, so this rarely delays a real hover;
    /// it stops sweeps across the menu bar from opening the island.
    static let hoverMaxSpeed: CGFloat = 600
    static let hoverRecheck: Duration = .milliseconds(25)
    /// How long the pointer may be outside the open island before it closes (forgives a slip).
    static let collapseGrace: Duration = .milliseconds(80)

    public init(screen: NSScreen, preferences: ZenithPreferences, delegate: ScreenIslandDelegate?) {
        let metrics = ScreenMetrics(screen: screen)
        displayID = metrics.displayID
        layout = IslandLayout(notch: NotchGeometry.compute(for: metrics))
        machine = IslandStateMachine(expandTrigger: preferences.expandTrigger)
        self.delegate = delegate
        sensor = SensorPanel(frame: layout.notch.rect)
        ears = SensorPanel(frame: layout.notch.rect)
        stage = StagePanel(frame: Self.stageFrame(for: layout), contains: { _ in false })
        surface = IslandSurfaceView(layout: layout, scale: screen.backingScaleFactor)
        content = ContentHost(container: stage.stageView, layout: layout)

        stage.stageView.contains = { [weak self] p in self?.stageContains(p) ?? false }
        stage.stageView.addSubview(surface)
        // The blur behind Glass/Blur: hidden (and free) except while the panel is open.
        material.frame = surface.frame
        material.autoresizingMask = [.width, .height]
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.appearance = NSAppearance(named: .darkAqua)
        material.wantsLayer = true
        material.layer?.mask = surface.materialMask
        material.isHidden = true
        stage.stageView.addSubview(material, positioned: .below, relativeTo: surface)
        setFullScreenBehavior(preferences.showInFullScreen)
        content.model.onOpenSettings = { [weak self] in
            guard let self else { return }
            self.delegate?.islandOpenSettings(self)
        }
        content.model.onFocus = { [weak self] id in
            guard let self else { return }
            self.delegate?.island(self, focus: id)
        }
        content.model.onMedia = { [weak self] action in
            guard let self else { return }
            self.delegate?.island(self, media: action)
        }
        content.model.onPageChange = { [weak self] page in self?.setPage(page) }
        content.model.onActivityAction = { [weak self] id in
            guard let self else { return }
            self.delegate?.island(self, action: id)
        }
        content.model.onActivityDismiss = { [weak self] id in
            guard let self else { return }
            self.delegate?.island(self, dismiss: id)
        }
        content.model.onShare = { [weak self] action in
            guard let self else { return }
            self.delegate?.island(self, share: action)
        }
        wireInput()
        refreshPillPlacement()
        updateSensorFrame()
        updateAccessibility()
    }

    public func show() {
        guard !suppressed, !pillBlocked || !machine.isAtRest else { return }
        stage.orderFrontRegardless()
        sensor.orderFrontRegardless()
        stage.order(.above, relativeTo: sensor.windowNumber)
        updateSensorFrame()
    }

    public func close() {
        removeMonitors()
        hoverTask?.cancel()
        collapseTask?.cancel()
        sensorTask?.cancel()
        ears.orderOut(nil)
        sensor.orderOut(nil)
        stage.orderOut(nil)
        dropWindowGuard?.cancel()
        dropWindowGuard = nil
        hideCatcher()
        hideDropStrip()
    }

    var windowNumbers: [Int] { [sensor.windowNumber, ears.windowNumber, stage.windowNumber] }

    // MARK: - External inputs

    /// Hide on this display (full-screen app, pill crowded out). Free while hidden.
    public func setSuppressed(_ on: Bool) {
        guard on != suppressed else { return }
        suppressed = on
        if on {
            if machine.state != .dormant { apply(machine.handle(.escape)) }
            ears.orderOut(nil)
            sensor.orderOut(nil)
            stage.orderOut(nil)
        } else {
            show()
        }
    }

    public func setFullScreenBehavior(_ show: Bool) {
        let b = IslandPanel.behavior(showInFullScreen: show)
        sensor.collectionBehavior = b
        ears.collectionBehavior = b
        stage.collectionBehavior = b
    }

    public func setExpandTrigger(_ t: ExpandTrigger) {
        machine.handle(.setExpandTrigger(t))
    }

    public func setPaused(_ paused: Bool) { apply(machine.handle(.setPaused(paused))) }

    public func handle(_ event: IslandEvent) { apply(machine.handle(event)) }

    /// New arbiter output: update ears, bubbles and panel, and settle into the right rest state.
    public func activitiesChanged(_ result: ArbiterResult, showBubbles: Bool) {
        content.model.activities = result
        updatePanelSize(for: result, animated: machine.state == .expanded)
        updateCompactEar(for: result.primary)
        let visible = machine.state == .compact && !layout.notch.hidesAtRest
        surface.setCompactContent(result.primary, visible: visible)
        surface.setBubbles(result.bubbles, visible: visible && showBubbles)
        apply(machine.handle(.primaryActivityChanged(present: result.primary != nil)))
        scheduleSensorUpdate(after: 0)
        updateAccessibility()
    }

    public func showPeek(_ activity: Activity) {
        // Every peek widens the island at notch height; nothing hangs below the menu bar.
        let style: IslandLayout.PeekStyle = .ears(width: activity.level.map {
            HUDMetrics.earWidth(style: ZenithPreferences.shared.hudStyle(for: $0.kind), level: $0)
        } ?? AlertMetrics.earWidth(for: activity))
        let styleChanged = style != layout.peekStyle
        if styleChanged {
            layout.peekStyle = style
            surface.setPanel(layout: layout)
            content.setPanel(layout: layout)
        }
        if machine.state == .peek {
            content.model.mode = .peek(activity)
            if styleChanged {
                // An alert gave way to a HUD (or back): spring the shape to the other peek form.
                let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                surface.morph(to: .peek, token: speed(MotionTokens.islandPeek), reduceMotion: reduce)
                content.resize(to: surface.spec(for: .peek), token: speed(MotionTokens.islandPeek), reduceMotion: reduce)
            }
        } else {
            peekActivity = activity
            apply(machine.handle(.peekStarted))
        }
        NSAccessibility.post(element: sensor.sensorView, notification: .announcementRequested,
                             userInfo: [.announcement: [activity.title, activity.level == nil ? AlertMetrics.value(for: activity) : activity.subtitle].compactMap { $0 }.joined(separator: ", "),
                                        // Level HUDs repeat fast: high priority interrupts the previous announcement instead of queueing.
                                        .priority: (activity.level != nil ? NSAccessibilityPriorityLevel.high : .medium).rawValue])
    }

    public func endPeek() { apply(machine.handle(.peekEnded)) }

    public var isSuppressed: Bool { suppressed }
    var debugStageState: String {
        "ignoresMouse=\(stage.ignoresMouseEvents) visible=\(stage.isVisible) onActiveSpace=\(stage.isOnActiveSpace) frame=\(stage.frame) types=\(stage.stageView.registeredDraggedTypes.count) subviewTypes=\(stage.stageView.subviews.map { $0.registeredDraggedTypes.count })"
    }

    /// The song's lyrics arrived or turned out to be missing: the panel gains or gives back their rows.
    func lyricsChanged() {
        guard machine.state == .expanded else { return }
        updatePanelSize(for: delegate?.arbiterResult ?? .empty, animated: true)
    }

    /// The panel is sized to what it shows (media player, a card, an empty line), not a fixed slab.
    private func updatePanelSize(for result: ArbiterResult, animated: Bool) {
        // The page's activity ended: fall back to what owns the island (or the calendar).
        if content.model.page != .tray, !content.model.pages.contains(content.model.page) { content.model.page = PanelPages.first(result) }
        let size = IslandContentView.panelSize(for: result, page: content.model.page, notchHeight: layout.notch.height, lyrics: content.model.lyrics)
        guard size != layout.panelSize else { return }
        layout.panelSize = size
        surface.setPanel(layout: layout)
        content.setPanel(layout: layout)
        guard animated else { return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        surface.morph(to: .expanded, token: speed(MotionTokens.islandExpand), reduceMotion: reduce)
        content.resize(to: surface.spec(for: .expanded), token: speed(MotionTokens.islandExpand), reduceMotion: reduce)
    }

    /// The ears grow to fit a countdown ("25:00", "1:02:03") so the first digit never sits under
    /// the camera, and shrink back for a glyph. Within one activity the width only grows, so a long
    /// focus doesn't jolt the menu bar at 59:59; it's recomputed when the activity changes.
    private func updateCompactEar(for primary: Activity?) {
        let onNotch = layout.notch.kind == .notch
        var ear = IslandSurfaceView.compactTextWidth(for: primary).map { IslandLayout.compactEar(fittingText: $0, onNotch: onNotch) } ?? IslandLayout.compactEarWidth
        if let id = primary?.id, id == earActivityID { ear = max(ear, layout.compactEar) }
        earActivityID = primary?.id
        guard ear != layout.compactEar else { return }
        layout.compactEar = ear
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animate = machine.state == .compact && !reduce
        let token = speed(MotionTokens.islandPeek)
        surface.setCompactEar(layout: layout, token: animate ? token : nil)
        guard machine.state == .compact else { return }
        surface.morph(to: .compact, token: token, reduceMotion: reduce)
    }
    private var earActivityID: String?

    /// Glass/Blur: the blur shows while the panel is open, and hides once it has closed
    /// (the tint fades back to black first, so nothing flashes).
    public func updateMaterial(open: Bool, animated: Bool) {
        let style = delegate?.preferences.islandMaterial ?? .black
        let on = surface.setMaterial(style, open: open, animated: animated)
        materialHideTask?.cancel()
        if on {
            material.isHidden = false
        } else if !material.isHidden {
            materialHideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(animated ? 200 : 0))
                guard !Task.isCancelled else { return }
                self?.material.isHidden = true
            }
        }
    }
    private var materialHideTask: Task<Void, Never>?

    /// A level HUD while the panel is open: a slim row inside the panel, so the island doesn't morph.
    public func showInlineLevel(_ activity: Activity) {
        content.model.inlineLevel = activity
        inlineLevelTask?.cancel()
        inlineLevelTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            self?.content.model.inlineLevel = nil
        }
    }
    private var inlineLevelTask: Task<Void, Never>?
    private var peekActivity: Activity?

    public var showsOutline: Bool {
        get { surface.showsOutline }
        set { surface.showsOutline = newValue }
    }

    public func setAllowsCapture(_ on: Bool) {
        let t: NSWindow.SharingType = on ? .readOnly : .none
        stage.sharingType = t
        sensor.sharingType = t
        ears.sharingType = t
    }

    /// Screen geometry changed (resolution, arrangement, menu bar auto-hide).
    public func updateGeometry(screen: NSScreen) {
        var newLayout = IslandLayout(notch: NotchGeometry.compute(for: ScreenMetrics(screen: screen)), panelSize: layout.panelSize, peekStyle: layout.peekStyle)
        newLayout.compactEar = layout.compactEar
        guard newLayout != layout else { return }
        layout = newLayout
        stage.setFrame(Self.stageFrame(for: layout), display: false)
        stage.stageView.frame = CGRect(origin: .zero, size: layout.stageSize)
        surface.backingScale = screen.backingScaleFactor
        surface.update(layout: layout, state: machine.state)
        content.update(layout: layout)
        refreshPillPlacement()
        updateSensorFrame()
    }

    /// The pill shrinks or hides around menu-bar items (queried when it's about to matter).
    func refreshPillPlacement() {
        guard layout.notch.kind == .pill, let screen = NSScreen.screens.first(where: { ScreenMetrics(screen: $0).displayID == displayID }) else { return }
        let base = NotchGeometry.compute(for: ScreenMetrics(screen: screen))
        if let placed = base.placed(avoiding: ScreenQueries.menuBarObstructions(on: screen)) {
            pillBlocked = false
            if placed != layout.notch {
                let ear = layout.compactEar
                layout = IslandLayout(notch: placed, panelSize: layout.panelSize, peekStyle: layout.peekStyle)
                layout.compactEar = ear
                surface.update(layout: layout, state: machine.state)
                content.update(layout: layout)
            }
        } else {
            pillBlocked = true
        }
    }

    // MARK: - Transitions

    private func apply(_ t: IslandTransition?) {
        guard let t else { return }
        signposter.emitEvent("Morph", "\(t.from.rawValue, privacy: .public) → \(t.to.rawValue, privacy: .public)")
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let velocity: Double? = { if case .gesture = t.origin { return t.initialVelocity } else { return nil } }()
        let spring = delegate?.preferences.motionSpeed.adjust(t.spring) ?? t.spring
        if layout.notch.kind == .pill, t.from == .dormant { refreshPillPlacement() }
        if pillBlocked, t.to != .dormant, t.from == .dormant { stage.orderFrontRegardless() }

        let result = delegate?.arbiterResult ?? .empty
        if t.to == .expanded {
            // Every open starts on Home, except one a file drag caused (that opens on the tray).
            // Opens on what owns the island; reopened within a few seconds, on the page you left.
            if !dropSession, t.from != .expanded {
                let recent = lastClosed.map { Date.now.timeIntervalSince($0.at) < 10 } ?? false
                if recent, let last = lastClosed?.page, last != .tray, content.model.pages.contains(last) {
                    content.model.page = last
                } else {
                    content.model.page = PanelPages.first(result)
                }
            }
            updatePanelSize(for: result, animated: false)
        }
        if t.to != .expanded { content.model.drop = .none }
        if t.from == .expanded, t.to != .expanded { lastClosed = (content.model.page, .now) }
        // The morph takes over from the lift: release it alongside (opening) or after (settling at rest).
        if t.to == .expanded || t.to == .peek || !isOverSensors(Pointer.location) {
            surface.setLift(false, reduceMotion: reduce)
        }
        surface.morph(to: t.to, token: spring, velocity: velocity, reduceMotion: reduce)
        updateMaterial(open: t.to == .expanded, animated: true)
        let compactShown = t.to == .compact && !layout.notch.hidesAtRest
        // Closing the panel or an alert: the shape goes back into the notch first, then the ears
        // come out (otherwise they show beside a panel that's still shrinking).
        let earsDelay: CFTimeInterval = (t.from == .expanded || t.from == .peek) && compactShown && !reduce
            ? min(0.34, spring.settlingDuration() * 0.5) : 0
        surface.setCompactContent(result.primary, visible: compactShown, delay: earsDelay)
        surface.setBubbles(result.bubbles, visible: compactShown && (delegate?.preferences.showSideBubbles ?? true), delay: earsDelay)
        surface.setCompactOffset(0, animated: false)

        let target = surface.spec(for: t.to)
        switch t.to {
        case .expanded:
            content.show(.expanded, shape: target, token: spring, velocity: velocity ?? 0, reduceMotion: reduce)
        case .peek:
            if let a = peekActivity { content.show(.peek(a), shape: target, token: spring, velocity: 0, reduceMotion: reduce) }
        case .dormant, .compact:
            content.hide(shape: target, token: spring, reduceMotion: reduce)
        }

        if t.to == .expanded || t.to == .peek {
            installMonitors()
            updateMouseCapture(at: Pointer.location)
            setPointerInside(isInsideIsland(Pointer.location))
        } else {
            removeMonitors()
            cancelCollapse()
            stage.ignoresMouseEvents = true
            hoverTask?.cancel()
        }
        // Resizing a window mid-morph makes the window server drop frames (M1 measurement), so the
        // sensor follows the shape only once the spring has settled.
        scheduleSensorUpdate(after: spring.settlingDuration())
        updateAccessibility()
        if t.to == .dormant, pillBlocked { stage.orderOut(nil); sensor.orderOut(nil); ears.orderOut(nil) }
        delegate?.island(self, didTransition: t)
    }

    // MARK: - Things that need an answer

    /// Opens on an activity's page without the pointer (a phone wants to send, a code to scan).
    func present(_ id: String) {
        if machine.state != .expanded { apply(machine.handle(.attention)) }
        setPage(.activity(id))
        updatePanelSize(for: delegate?.arbiterResult ?? .empty, animated: true)
    }

    func shows(_ id: String) -> Bool { machine.state == .expanded && content.model.page == .activity(id) }

    /// The page shown is waiting for the person, who may be holding a phone instead of the pointer.
    private var holdsOpen: Bool {
        PanelPages.activity(for: content.model.page, in: delegate?.arbiterResult ?? .empty)?.share?.holdsOpen ?? false
    }

    // MARK: - Pointer

    private func wireInput() {
        for sv in [sensor.sensorView, ears.sensorView] {
            sv.onEnter = { [weak self] e in self?.pointerEnteredSensor(e) }
            sv.onMove = { [weak self] e in self?.recordMove(e) }
            sv.onExit = { [weak self] in self?.pointerExitedSensor() }
            sv.onMouseDown = { [weak self] in self?.pressed() }
            sv.onRightMouseDown = { [weak self, unowned sv] e in self?.showMenu(e, in: sv) }
            sv.onScroll = { [weak self] e in self?.scroll(e) }
        }
        for target in [sensor.sensorView as DropTarget, ears.sensorView, stage.stageView, catcher.stageView] {
            target.dropHandler = DropHandler(
                entered: { [weak self] in self?.dropEntered() },
                exited: { [weak self] in self?.dropExited() },
                perform: { [weak self] urls in self?.performDrop(urls) ?? false })
        }
        let st = stage.stageView
        st.onMouseDown = { [weak self] in self?.pressed() }
        st.onRightMouseDown = { [weak self] e in self?.showMenu(e, in: st) }
        st.onScroll = { [weak self] e in self?.scroll(e) }
    }

    private func recordMove(_ e: NSEvent) {
        moves.append((e.timestamp, Pointer.location))
        if moves.count > 6 { moves.removeFirst(moves.count - 6) }
    }

    private func pointerEnteredSensor(_ e: NSEvent) {
        cancelCollapse()
        moves.removeAll()
        recordMove(e)
        guard machine.state != .expanded else { return }
        if machine.isAtRest, !machine.isPaused {
            surface.setLift(true, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        scheduleHoverCheck(after: hoverDwell)
    }

    private func pointerExitedSensor() {
        if machine.state != .expanded && machine.state != .peek { hoverTask?.cancel() }
        // Leaving the notch sensor for the ears sensor (or back) isn't leaving the island.
        if !isOverSensors(Pointer.location) {
            surface.setLift(false, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
    }

    private func isOverSensors(_ p: CGPoint) -> Bool {
        sensor.frame.contains(p) || (ears.isVisible && ears.frame.contains(p))
    }

    /// Hover intent: dwell **and** slow down. A fast pointer reschedules instead of opening.
    private func scheduleHoverCheck(after delay: Duration) {
        hoverTask?.cancel()
        hoverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            let p = Pointer.location
            let overSensor = self.isOverSensors(p)
            guard overSensor || (self.machine.state == .peek && self.isInsideIsland(p)) else { return }
            if self.pointerSpeed() > Self.hoverMaxSpeed {
                self.scheduleHoverCheck(after: Self.hoverRecheck)
            } else {
                self.apply(self.machine.handle(.hoverIntent))
            }
        }
    }

    /// Points per second over the last 30 ms of movement (0 if the pointer is resting).
    private func pointerSpeed() -> CGFloat {
        let now = ProcessInfo.processInfo.systemUptime
        // Only the last 30 ms count: a pointer that has just stopped (e.g. pinned at the top edge)
        // reads as still, so the island opens without waiting for older samples to age out.
        let recent = moves.filter { now - $0.t < 0.03 }
        guard let first = recent.first, let last = recent.last, last.t > first.t else { return 0 }
        return hypot(last.p.x - first.p.x, last.p.y - first.p.y) / CGFloat(last.t - first.t)
    }

    private func pressed() {
        hoverTask?.cancel()
        cancelCollapse()
        apply(machine.handle(.press))
    }

    /// Monitors only exist while Expanded or Peek (transient), so they cost nothing at rest.
    private func installMonitors() {
        guard monitors.isEmpty else { return }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(to: Pointer.location) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.pointerMoved(to: Pointer.location) }
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isInsideIsland(Pointer.location) else { return }
                self.apply(self.machine.handle(.clickOutside))
            }
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        setPointerInside(false)
    }

    private func pointerMoved(to p: CGPoint) {
        updateMouseCapture(at: p)
        // While a file drag is near the notch, the whole approach zone counts as inside: the island
        // stays open as the file travels to it, and closes once the drag moves away.
        let inside = isInsideIsland(p) || (dropSession && isInDropZone(p))
        setPointerInside(inside)
        guard gesture == nil else { return }
        if machine.state == .peek, inside, hoverTask == nil || hoverTask!.isCancelled {
            scheduleHoverCheck(after: hoverDwell)
        }
        guard machine.state == .expanded else { return }
        if inside || holdsOpen {
            cancelCollapse()
        } else if collapseTask == nil {
            collapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.collapseGrace)
                guard let self, !Task.isCancelled else { return }
                self.collapseTask = nil
                if !self.isInsideIsland(Pointer.location), !self.holdsOpen { self.apply(self.machine.handle(.pointerLeft)) }
            }
        }
    }

    private func setPointerInside(_ inside: Bool) {
        guard inside != pointerInside else { return }
        pointerInside = inside
        delegate?.island(self, pointerInside: inside)
    }

    /// Only the shape captures clicks; elsewhere in the stage they fall through to the app below.
    private func updateMouseCapture(at p: CGPoint) {
        capturesMouse((machine.state == .expanded || machine.state == .peek) && isInsideIsland(p))
    }

    /// While the catcher is up it must be the only Zenith window under the pointer. In the private Space the others sit
    /// above it whatever their level, and a drop on a window there goes to the app behind instead (measured with
    /// `Tools/dev/drop_probe.sh`).
    private func capturesMouse(_ want: Bool) {
        let ignores = !want || catcher.isVisible
        if stage.ignoresMouseEvents != ignores { stage.ignoresMouseEvents = ignores }
    }

    private func sensorsYield(_ on: Bool) {
        for w in [sensor, ears] where w.ignoresMouseEvents != on { w.ignoresMouseEvents = on }
    }

    private func cancelCollapse() {
        collapseTask?.cancel()
        collapseTask = nil
    }

    // MARK: - File tray (§3.3, §4.2 drag-and-drop)

    /// A file drag is in progress and has come near this island's notch.
    private var dropSession = false

    /// Accept files dragged onto the island (Settings › General › File tray).
    public func setAcceptsFiles(_ on: Bool) {
        for target in [sensor.sensorView as DropTarget, ears.sensorView, stage.stageView] { target.acceptsFiles = on }
        if !on, content.model.page == .tray { setPage(PanelPages.first(delegate?.arbiterResult ?? .empty)) }
    }

    /// Called as a file drag moves near the notch (and when one first enters the island itself).
    /// Opens the panel on the tray with the drop zone showing.
    /// `catchDrops: false` (screenshot aid only) opens the tray without the drop catcher.
    public func dragApproached(catchDrops: Bool = true) {
        guard !suppressed else { return }
        if !dropSession {
            dropSession = true
            hoverTask?.cancel()
        }
        cancelCollapse()
        if content.model.drop == .none { content.model.drop = .approaching }
        updateDropSide()
        if content.model.page != .tray {
            content.model.page = .tray
            if machine.state == .expanded { updatePanelSize(for: delegate?.arbiterResult ?? .empty, animated: true) }
        }
        if machine.state != .expanded { apply(machine.handle(.press)) }
        updateMouseCapture(at: Pointer.location)
        if catchDrops { showCatcher() }
    }

    /// The drag finished (dropped anywhere, or cancelled). Normal hover rules take over again.
    public func dragEnded() {
        hideCatcher()
        guard dropSession else { return }
        dropSession = false
        if content.model.drop != .none { content.model.drop = .none }
        // Without the tray its page has nothing to show once the drag is over.
        if content.model.page == .tray, delegate?.preferences.fileTrayEnabled != true { setPage(PanelPages.first(delegate?.arbiterResult ?? .empty)) }
        if machine.state == .expanded { pointerMoved(to: Pointer.location) }
    }

    /// With phone sharing on, the panel has two halves: keep on the left, send on the right.
    private func updateDropSide() {
        let sends = content.model.canSend && (delegate?.preferences.fileTrayEnabled != true || Pointer.location.x > layout.notch.midX)
        if sends != content.model.dropSends {
            content.model.dropSends = sends
            if content.model.drop == .targeted { haptic() }
        }
    }

    #if DEBUG
    /// Which window a press (and so a drop) would reach over the open tray. `-ZenithDropProbe <file>`.
    func probeDrop() async -> String {
        dragApproached()
        try? await Task.sleep(for: .milliseconds(90))
        let top = layout.notch.screenFrame.maxY
        func name(_ n: Int) -> String { n == catcher.windowNumber ? "catcher" : n == stage.windowNumber ? "stage" : n == sensor.windowNumber ? "sensor" : n == ears.windowNumber ? "ears" : n == strip.windowNumber ? "strip" : "another app (\(n))" }
        func hits() -> String { [("notch", 0.0, 10.0), ("left half", -110, 90), ("right half", 110, 90)].map { "\($0.0): " + name(NSWindow.windowNumber(at: CGPoint(x: layout.notch.midX + $0.1, y: top - $0.2), belowWindowWithWindowNumber: 0)) }.joined(separator: ", ") }
        let away = hits()
        capturesMouse(true) // what the pointer arriving over the panel asks for
        try? await Task.sleep(for: .milliseconds(60))
        return "pointer elsewhere: \(away)\npointer over it: \(hits())\ncatcher shown: \(catcher.isVisible)\n"
    }
    #endif

    func isInDropZone(_ p: CGPoint) -> Bool {
        ShelfRules.isNearNotch(p, notchMidX: layout.notch.midX, top: layout.notch.screenFrame.maxY)
    }

    private func dropEntered() {
        dragApproached()
        if machine.state == .expanded, content.model.drop != .targeted {
            content.model.drop = .targeted
            // Felt while the finger is still down: "it'll land" (a haptic on release isn't felt).
            haptic()
        }
    }

    private func dropExited() {
        if content.model.drop == .targeted { content.model.drop = dropSession ? .approaching : .none }
    }

    private func performDrop(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        updateDropSide()
        if content.model.dropSends {
            content.model.drop = .none
            delegate?.island(self, send: urls)
            return true
        }
        guard delegate?.preferences.fileTrayEnabled == true else { return false }
        content.model.shelf.add(urls)
        content.model.drop = .none
        NSAccessibility.post(element: stage.stageView, notification: .announcementRequested,
                             userInfo: [.announcement: urls.count == 1 ? "Added \(urls[0].lastPathComponent) to the tray" : "Added \(urls.count) items to the tray",
                                        .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        if machine.state != .expanded { apply(machine.handle(.press)) }
        return true
    }

    private var lastClosed: (page: PanelPage, at: Date)?

    private func pageName(_ page: PanelPage) -> String {
        switch page {
        case .calendar: "Calendar"
        case .tray: "File tray"
        case .activity: PanelPages.activity(for: page, in: delegate?.arbiterResult ?? .empty)?.title ?? "Activity"
        }
    }

    /// Debug/screenshot aid: flip like a swipe would.
    public func flipPageForTesting(forward: Bool) {
        if let next = PanelPages.neighbour(of: content.model.page, forward: forward, in: content.model.pages) { setPage(next) }
    }

    private func setPage(_ page: PanelPage) {
        guard page != content.model.page else { return }
        let pages = content.model.pages
        if let from = pages.firstIndex(of: content.model.page), let to = pages.firstIndex(of: page) {
            content.model.pageForward = to > from
        }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? .easeOut(duration: 0.15) : .spring(duration: 0.38, bounce: 0.12)) {
            content.model.page = page
        }
        NSAccessibility.post(element: stage.stageView, notification: .announcementRequested,
                             userInfo: [.announcement: pageName(page), .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        updatePanelSize(for: delegate?.arbiterResult ?? .empty, animated: machine.state == .expanded)
    }

    // MARK: - Trackpad gestures (§4.2)

    private struct Gesture {
        var startState: IslandState
        var axis: Axis?
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var samples: [(t: TimeInterval, dx: CGFloat, dy: CGFloat)] = []
        var canCycle: Bool = false
        var flipsPages: Bool = false
        enum Axis { case horizontal, vertical }

        /// Finger velocity in points per second over the last 100 ms.
        var velocity: CGVector {
            guard let last = samples.last, let first = samples.first(where: { last.t - $0.t < 0.1 }), last.t > first.t else { return .zero }
            let dt = CGFloat(last.t - first.t)
            return CGVector(dx: (last.dx - first.dx) / dt, dy: (last.dy - first.dy) / dt)
        }
    }

    static let axisLock: CGFloat = 10
    static let commitFraction: CGFloat = 0.35
    static let commitVelocity: CGFloat = 600
    static let cycleDistance: CGFloat = 28

    private func scroll(_ e: NSEvent) {
        guard e.hasPreciseScrollingDeltas, e.momentumPhase.isEmpty else { return }
        // Physical finger direction, independent of the natural-scrolling setting.
        let sign: CGFloat = e.isDirectionInvertedFromDevice ? 1 : -1
        let fx = e.scrollingDeltaX * sign
        let fy = e.scrollingDeltaY * sign
        if e.phase.contains(.began) {
            hoverTask?.cancel()
            gesture = Gesture(startState: machine.state)
        }
        guard var g = gesture else { return }
        if e.phase.contains(.changed) || e.phase.contains(.began) {
            g.dx += fx
            g.dy += fy
            g.samples.append((e.timestamp, g.dx, g.dy))
            if g.samples.count > 12 { g.samples.removeFirst() }
            if g.axis == nil, hypot(g.dx, g.dy) > Self.axisLock {
                g.axis = abs(g.dx) > abs(g.dy) ? .horizontal : .vertical
                if g.axis == .horizontal {
                    g.canCycle = g.startState == .compact && (delegate?.island(self, canCycleForward: g.dx < 0) ?? false)
                    // In the open panel a sideways swipe flips pages (music, calendar, other
                    // activities, tray); in Compact it switches which activity owns the island.
                    // Not from the tray page: there a sideways swipe scrolls the tiles.
                    if g.startState == .expanded, content.model.page != .tray, content.model.pages.count > 1 {
                        g.flipsPages = true
                    }
                }
            }
            gesture = g
            track(g)
        }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            gesture = nil
            release(g, cancelled: e.phase.contains(.cancelled))
        }
    }

    private func track(_ g: Gesture) {
        switch g.axis {
        case .vertical?:
            surface.track(trackedSpec(g))
        case .horizontal?:
            if g.flipsPages {
                guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
                // The panel's content follows the finger a little (rubber-banded), then springs back.
                content.nudge(rubberBand(g.dx, dimension: 40), animated: false)
                return
            }
            guard g.startState == .compact else { return }
            let x = g.canCycle ? (abs(g.dx) < 40 ? g.dx : (g.dx < 0 ? -1 : 1) * (40 + rubberBand(abs(g.dx) - 40, dimension: 30)))
                               : rubberBand(g.dx, dimension: 24)
            surface.setCompactOffset(x, animated: false)
        case nil:
            break
        }
    }

    /// The live shape for a vertical drag: 1:1 toward the next state, rubber-banded past the ends.
    private func trackedSpec(_ g: Gesture) -> IslandShapeSpec {
        let rest = surface.spec(for: g.startState)
        let expanded = surface.spec(for: .expanded)
        let restState = machine.restState
        if g.startState != .expanded {
            if g.dy >= 0 {
                let dist = max(1, expanded.height - rest.height)
                if g.dy <= dist { return rest.interpolated(to: expanded, fraction: g.dy / dist) }
                var s = expanded
                s.height += rubberBand(g.dy - dist, dimension: 40)
                return s
            }
            let dormant = surface.spec(for: .dormant)
            if g.startState == .compact {
                return rest.interpolated(to: dormant, fraction: min(1, -g.dy / 60))
            }
            var s = rest
            s.height -= rubberBand(-g.dy, dimension: 8)
            return s
        }
        let back = surface.spec(for: restState)
        if g.dy <= 0 {
            let dist = max(1, expanded.height - back.height)
            if -g.dy <= dist { return expanded.interpolated(to: back, fraction: -g.dy / dist) }
            return back
        }
        var s = expanded
        let stretch = rubberBand(g.dy, dimension: 40)
        s.height += stretch
        s.bodyWidth += stretch * 0.4
        return s
    }

    private func release(_ g: Gesture, cancelled: Bool) {
        let v = g.velocity
        switch g.axis {
        case .vertical?:
            let current = surface.currentSpec
            func toward(_ target: IslandState) -> Double {
                // CA initial velocity: fractions of the remaining distance per second.
                let remaining = surface.spec(for: target).height - current.height
                guard abs(remaining) > 1 else { return 0 }
                return Double(max(-20, min(20, v.dy / remaining)))
            }
            let rest = surface.spec(for: g.startState)
            if g.startState != .expanded {
                let dist = max(1, surface.spec(for: .expanded).height - rest.height)
                if !cancelled, g.dy > 0, g.dy / dist > Self.commitFraction || v.dy > Self.commitVelocity {
                    haptic()
                    apply(machine.handle(.pullDown(velocity: toward(.expanded))))
                } else if !cancelled, g.startState == .compact, g.dy < 0, -g.dy > 30 || v.dy < -Self.commitVelocity {
                    haptic()
                    surface.morph(to: .compact, token: speed(MotionTokens.islandCollapse), velocity: 0)
                    delegate?.islandDismissPrimary(self)
                } else {
                    surface.morph(to: g.startState, token: settleToken, velocity: toward(g.startState))
                }
            } else {
                let back = surface.spec(for: machine.restState)
                let dist = max(1, surface.spec(for: .expanded).height - back.height)
                if !cancelled, g.dy < 0, -g.dy / dist > Self.commitFraction || v.dy < -Self.commitVelocity {
                    haptic()
                    apply(machine.handle(.swipeUp(velocity: toward(machine.restState))))
                } else {
                    surface.morph(to: .expanded, token: settleToken, velocity: toward(.expanded))
                }
            }
        case .horizontal?:
            let forward = g.dx < 0
            if g.flipsPages {
                let commit = !cancelled && (abs(g.dx) > Self.cycleDistance || abs(v.dx) > Self.commitVelocity)
                // Finger left = the next page, like iOS. At either end it just springs back.
                if commit, let next = PanelPages.neighbour(of: content.model.page, forward: forward, in: content.model.pages) {
                    // Hand straight over to the page transition (springing the old page back first
                    // would move against the swipe).
                    content.nudge(0, animated: false)
                    haptic()
                    setPage(next)
                } else {
                    content.nudge(0, animated: true)
                }
                return
            }
            guard g.startState == .compact else { return }
            if !cancelled, g.canCycle, abs(g.dx) > Self.cycleDistance || abs(v.dx) > Self.commitVelocity {
                haptic()
                delegate?.island(self, cycleForward: forward)
                // The new activity slides in from the side the finger came from.
                surface.setCompactOffset(forward ? 24 : -24, animated: false)
                surface.setCompactOffset(0, animated: true, token: settleToken, velocity: 0)
            } else {
                let offset = Double(abs(g.dx)) > 1 ? Double(-v.dx / g.dx) : 0
                surface.setCompactOffset(0, animated: true, token: settleToken, velocity: max(-20, min(20, offset)))
            }
        case nil:
            break
        }
    }

    /// A motion token at the user's animation speed (Settings › Appearance).
    private func speed(_ t: SpringToken) -> SpringToken { delegate?.preferences.motionSpeed.adjust(t) ?? t }

    /// Gesture settle spring: the fling token normally; the no-bounce collapse token with Reduce Motion.
    private var settleToken: SpringToken {
        let t = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? MotionTokens.islandCollapse : MotionTokens.islandFling
        return delegate?.preferences.motionSpeed.adjust(t) ?? t
    }

    private func haptic() {
        guard delegate?.preferences.hapticsEnabled ?? true else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    // MARK: - Menu

    private func showMenu(_ event: NSEvent, in view: NSView) {
        guard let menu = delegate?.islandMenu(self) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    // MARK: - Geometry

    private static func stageFrame(for layout: IslandLayout) -> CGRect {
        let size = layout.stageSize
        return CGRect(x: layout.notch.midX - size.width / 2, y: layout.notch.screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    /// Hit test against the target shape for the current state (what the user is aiming at).
    private func stageContains(_ p: CGPoint) -> Bool {
        let spec = surface.spec(for: machine.state)
        return IslandPathBuilder.path(for: spec, centerX: layout.stageSize.width / 2).contains(p)
    }

    func isInsideIsland(_ p: CGPoint) -> Bool {
        if layout.notch.rect.contains(p) { return true }
        let f = stage.frame
        return stageContains(CGPoint(x: p.x - f.minX, y: f.maxY - p.y))
    }

    private var sensorTask: Task<Void, Never>?

    private func scheduleSensorUpdate(after seconds: Double) {
        sensorTask?.cancel()
        sensorTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(seconds * 1000) + 20))
            guard let self, !Task.isCancelled else { return }
            if self.surface.isMoving {
                self.scheduleSensorUpdate(after: 0.1)
            } else {
                self.updateSensorFrame()
            }
        }
    }

    /// At rest the sensors cover exactly what's drawn: the notch when Dormant, plus the ears and
    /// bubbles when Compact. Nothing beside them in the menu bar is ever blocked. Called only once
    /// the shape has settled, and the ears window is only resized while it's off screen.
    private func updateSensorFrame() {
        let scale = stage.backingScaleFactor
        let notch = layout.notch.rect.pixelAligned(scale: scale)
        if sensor.frame != notch { sensor.setFrame(notch, display: false) }

        guard machine.state == .compact, !suppressed, !layout.notch.hidesAtRest else {
            if ears.isVisible { ears.orderOut(nil) }
            return
        }
        let s = surface.spec(for: .compact)
        var r = CGRect(x: layout.notch.midX - s.topWidth / 2, y: notch.minY, width: s.topWidth, height: notch.height)
        let bubbles = delegate?.arbiterResult.bubbles.count ?? 0
        if bubbles > 0, delegate?.preferences.showSideBubbles ?? true {
            r.size.width += CGFloat(min(bubbles, 2)) * (layout.bubbleDiameter + IslandLayout.bubbleGap) + IslandLayout.bubbleGap
        }
        r = r.pixelAligned(scale: scale)
        if ears.isVisible, ears.frame == r { return }
        if ears.isVisible { ears.orderOut(nil) }
        ears.setFrame(r, display: false)
        ears.orderFrontRegardless()
        stage.order(.above, relativeTo: ears.windowNumber)
    }

    private func updateAccessibility() {
        let primary = delegate?.arbiterResult.primary
        let text: String
        switch machine.state {
        case .dormant: text = "Zenith island"
        case .compact: text = "Zenith island, \(primary?.title ?? "live activity")\(primary?.trailingText.map { ", \($0)" } ?? "")"
        case .peek: text = "Zenith island, \(peekActivity?.title ?? "alert")"
        case .expanded: text = "Zenith island, open"
        }
        sensor.sensorView.accessibilityText = text
        ears.sensorView.accessibilityText = text
        stage.stageView.accessibilityText = text
    }
}
