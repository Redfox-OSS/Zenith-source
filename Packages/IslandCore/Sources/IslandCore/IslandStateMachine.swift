/// How the island opens: on hover intent (default) or only on click (PLAN.md §4.2).
public enum ExpandTrigger: String, Sendable, CaseIterable, Codable {
    case hover, click
}

/// Who caused a transition. Picks the motion token: keyboard opens are shortened (§4.2, §8).
public enum TransitionOrigin: Sendable, Equatable {
    case pointer
    case keyboard
    /// A trackpad gesture released with this velocity, in fractions of the full distance per second.
    case gesture(velocity: Double)
    case system
}

public enum IslandEvent: Sendable, Equatable {
    /// The pointer dwelled on the island long enough and slowly enough (hover intent).
    case hoverIntent
    /// The pointer stayed outside the island for the grace period.
    case pointerLeft
    /// Mouse-down on the island.
    case press
    /// A click anywhere outside the island.
    case clickOutside
    case keyboardToggle
    /// Something needs an answer now (a phone wants to send a file): open without being asked.
    case attention
    case escape
    /// Swipe up on the island (released past the threshold).
    case swipeUp(velocity: Double)
    /// Pull down on the island (released past the threshold).
    case pullDown(velocity: Double)
    /// A transient HUD or alert wants to show.
    case peekStarted
    case peekEnded
    /// The arbiter's primary activity appeared or went away.
    case primaryActivityChanged(present: Bool)
    case setPaused(Bool)
    case setExpandTrigger(ExpandTrigger)
}

public struct IslandTransition: Sendable, Equatable {
    public var from: IslandState
    public var to: IslandState
    public var origin: TransitionOrigin

    /// The §8 motion token for this transition.
    public var spring: SpringToken {
        switch origin {
        case .keyboard: return MotionTokens.islandKeyboard
        case .gesture: return MotionTokens.islandFling
        case .pointer, .system: return MotionTokens.spring(from: from, to: to)
        }
    }

    /// Initial velocity (CA convention) to seed the spring with, for gesture releases.
    public var initialVelocity: Double {
        if case .gesture(let v) = origin { return v }
        return 0
    }
}

/// The island's state machine (PLAN.md §4.1). Pure and synchronous: timers (hover dwell, collapse
/// grace, peek auto-dismiss) live in the controller, which feeds their outcomes in as events.
///
/// ```
///  Dormant ──hover intent / click / ⌃⌥Space / pull down──► Expanded
///     ▲ │                                                     │
///     │ ▼ activity starts / ends      leave+grace / Esc / ⌃⌥Space / swipe up / click outside
///  Compact ◄──────────────── Peek (auto-dismiss) ◄── HUD/alert
/// ```
public struct IslandStateMachine: Sendable, Equatable {
    public private(set) var state: IslandState = .dormant
    public private(set) var hasPrimaryActivity = false
    public private(set) var isPaused = false
    public private(set) var expandTrigger: ExpandTrigger

    public init(expandTrigger: ExpandTrigger = .hover) {
        self.expandTrigger = expandTrigger
    }

    /// Where the island settles when nothing is demanding attention.
    public var restState: IslandState { hasPrimaryActivity && !isPaused ? .compact : .dormant }

    public var isAtRest: Bool { state == .dormant || state == .compact }

    @discardableResult
    public mutating func handle(_ event: IslandEvent) -> IslandTransition? {
        switch event {
        case .hoverIntent:
            guard expandTrigger == .hover, state != .expanded, !isPaused else { return nil }
            return go(.expanded, .pointer)

        case .press:
            guard state != .expanded else { return nil }
            return go(.expanded, .pointer)

        case .pullDown(let v):
            guard state != .expanded else { return nil }
            return go(.expanded, .gesture(velocity: v))

        case .keyboardToggle:
            return state == .expanded ? go(restState, .keyboard) : go(.expanded, .keyboard)

        case .attention:
            guard state != .expanded else { return nil }
            return go(.expanded, .system)

        case .escape:
            guard state == .expanded else { return nil }
            return go(restState, .keyboard)

        case .pointerLeft, .clickOutside:
            guard state == .expanded else { return nil }
            return go(restState, .pointer)

        case .swipeUp(let v):
            switch state {
            case .expanded, .peek: return go(restState, .gesture(velocity: v))
            case .compact, .dormant: return nil // dismissing the activity itself is the arbiter's job
            }

        case .peekStarted:
            guard isAtRest, !isPaused else { return nil }
            return go(.peek, .system)

        case .peekEnded:
            guard state == .peek else { return nil }
            return go(restState, .system)

        case .primaryActivityChanged(let present):
            hasPrimaryActivity = present
            guard isAtRest else { return nil }
            return go(restState, .system)

        case .setPaused(let paused):
            isPaused = paused
            guard isAtRest || (paused && state == .peek) else { return nil }
            return go(restState, .system)

        case .setExpandTrigger(let t):
            expandTrigger = t
            return nil
        }
    }

    private mutating func go(_ target: IslandState, _ origin: TransitionOrigin) -> IslandTransition? {
        guard target != state else { return nil }
        let t = IslandTransition(from: state, to: target, origin: origin)
        state = target
        return t
    }
}

/// Where islands appear when more than one display is connected (PLAN.md §3.1).
public enum DisplayMode: String, Sendable, CaseIterable, Codable {
    /// Only on the display with the menu bar (System Settings › Displays › main display).
    case mainScreen
    /// One island per display.
    case allScreens
    /// One island that moves to the display you're working on (pointer or active app).
    case followCursor
}
