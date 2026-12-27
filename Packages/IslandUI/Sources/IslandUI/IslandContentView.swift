import AppKit
import IslandCore
import Observation
import SwiftUI

/// What the island's SwiftUI content shows. Compact ears are drawn by Core Animation layers
/// (IslandRender); SwiftUI only hosts the transient Peek and the Expanded panel (PLAN.md §6.1).
@MainActor
@Observable
public final class IslandContentModel {
    public enum Mode: Equatable, Sendable {
        case hidden
        case peek(Activity)
        case expanded
    }

    public var mode: Mode = .hidden
    public var activities: ArbiterResult = .empty
    /// A volume/brightness change while the panel is open (shown in the camera row, no morph).
    public var inlineLevel: Activity?
    /// The idle panel's calendar side: off, access denied, or the month's events.
    public var calendar: CalendarPanelState = .off
    /// Today's weather (opt-in): the camera band's left ear, and the idle panel on a clear day.
    public var weather: WeatherSnapshot?
    /// The Mac's battery for the open panel's top-right corner (nil on desktops).
    public var battery: BatteryLevel?
    /// The output's volume for the player's slider (refreshed when the panel opens and on volume keys).
    public var volume: OutputVolume?
    /// Spotify's upcoming songs (empty unless connected and Spotify is playing).
    public var upNext: [UpNextTrack] = []
    /// The playing song's timed lyrics (only looked up while the player's lyrics setting is on).
    public var lyrics: LyricsState = .loading
    /// Which page of the open island shows (an activity, the calendar, the tray).
    public var page: PanelPage = .calendar
    /// The last flip went forward (the new page slides in from the right).
    public var pageForward = true
    /// A file drag near the notch (drop zone shown) or over the panel (drop will land).
    public var drop: TrayDrop = .none
    /// During a drag with phone sharing on: the pointer is over the "send" half.
    public var dropSends = false
    /// Nothing is being shared right now, so a drop can start a send.
    public var canSend: Bool { ZenithPreferences.shared.phoneSharing && !([activities.primary] + activities.bubbles + activities.waiting).contains { $0?.share != nil } }
    @ObservationIgnored public var onShare: (ShareAction) -> Void = { _ in }
    @ObservationIgnored public let shelf: FileShelf
    /// The user picked a tab; the island resizes the panel to fit.
    @ObservationIgnored public var onPageChange: (PanelPage) -> Void = { _ in }
    @ObservationIgnored public var onOpenSettings: () -> Void = {}
    @ObservationIgnored public var onFocus: (String) -> Void = { _ in }
    @ObservationIgnored public var onMedia: (MediaAction) -> Void = { _ in }
    @ObservationIgnored public var onOpenURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// The open card's action button (Activity.actionTitle), by activity id.
    @ObservationIgnored public var onActivityAction: (String) -> Void = { _ in }
    /// The open card's × (Activity.dismissible), by activity id.
    @ObservationIgnored public var onActivityDismiss: (String) -> Void = { _ in }

    public init(shelf: FileShelf = .shared) { self.shelf = shelf }

    /// The tray switch beside the time: always there while the file tray is on.
    public var showsPageTabs: Bool { ZenithPreferences.shared.fileTrayEnabled }
    /// The pages a swipe flips through right now (the tray is reached from its button instead).
    public var pages: [PanelPage] { PanelPages.list(activities) }
}

/// Geometry the content needs, all in points, measured from the top of the screen.
public struct IslandContentMetrics: Equatable, Sendable {
    public var notchHeight: CGFloat
    public var notchWidth: CGFloat
    public var peekSize: CGSize
    /// The panel's current (content-sized) size.
    public var expandedSize: CGSize

    public init(notchHeight: CGFloat, notchWidth: CGFloat, peekSize: CGSize, expandedSize: CGSize) {
        self.notchHeight = notchHeight
        self.notchWidth = notchWidth
        self.peekSize = peekSize
        self.expandedSize = expandedSize
    }
}

/// Transport actions from the media panel (IslandUI can't see the provider, so the app maps these).
public enum MediaAction: Sendable, Equatable {
    case toggle, next, previous
    case seek(TimeInterval)
    /// Show the audio output picker (speakers, AirPods, AirPlay).
    case showOutputs
    case like
    case shuffle
    case cycleRepeat
    /// Skip by seconds (podcasts): negative goes back.
    case skip(Double)
    /// The player's volume slider (0…1, the default output).
    case setVolume(Double)
    /// Skip ahead to the song at this position in Up next (0 = the next one).
    case playUpNext(Int)
}

/// The battery as the open panel shows it.
public struct BatteryLevel: Equatable, Sendable {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    public init(percent: Int, charging: Bool, pluggedIn: Bool) {
        self.percent = percent
        self.charging = charging
        self.pluggedIn = pluggedIn
    }
}

/// The default output's level, for the player's volume slider.
public struct OutputVolume: Equatable, Sendable {
    public var value: Double
    public var muted: Bool
    /// False for outputs macOS can't set a level on (HDMI without volume control).
    public var settable: Bool
    public init(value: Double, muted: Bool, settable: Bool) {
        self.value = value
        self.muted = muted
        self.settable = settable
    }
}

public struct IslandContentView: View {
    let model: IslandContentModel
    let metrics: IslandContentMetrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: IslandContentModel, metrics: IslandContentMetrics) {
        self.model = model
        self.metrics = metrics
    }

    /// Panel sizes (below the camera row): as small as each page allows (PLAN.md §5, "minimal"),
    /// plus the page dots when there's more than one page.
    public static func panelSize(for result: ArbiterResult, page: PanelPage, notchHeight h: CGFloat, lyrics: LyricsState = .loading) -> CGSize {
        let sharing = PanelPages.activity(for: page, in: result)?.share
        let dots = page != .tray && sharing == nil && PanelPages.list(result).count > 1 ? PanelMetrics.dotsHeight : 0
        let body: CGFloat
        switch page {
        case .tray:
            body = TrayMetrics.height
        case .calendar:
            body = 148
        case .activity:
            let a = PanelPages.activity(for: page, in: result)
            if let sharing {
                body = sharing.phase == .offer ? ShareCard.offerHeight : sharing.phase == .choose ? ShareCard.chooseHeight : ShareCard.height
            } else if a?.media != nil {
                body = 148 + (ZenithPreferences.shared.playerVolumeSlider ? MediaCard.volumeRowHeight : 0)
                    + (ZenithPreferences.shared.playerLyrics && lyrics != .unavailable ? MediaCard.lyricsHeight : 0)
            } else {
                body = a == nil ? 148 : 84
            }
        }
        return CGSize(width: PanelMetrics.width, height: h + body + dots)
    }

    public var body: some View {
        ZStack(alignment: .top) {
            switch model.mode {
            case .hidden:
                Color.clear
            case .peek(let activity):
                if let level = activity.level {
                    // Level HUDs live in the ears at notch height; nothing hangs below the menu bar.
                    LevelEarsView(level: level, style: ZenithPreferences.shared.hudStyle(for: level.kind), tint: activity.tint, cameraWidth: metrics.notchWidth)
                        .frame(width: metrics.peekSize.width, height: metrics.notchHeight)
                } else {
                    // Alerts sit in the ears too, at notch height, like the volume HUD.
                    AlertEarsView(activity: activity, cameraWidth: metrics.notchWidth)
                        .frame(width: metrics.peekSize.width, height: metrics.notchHeight)
                        // One alert after another blurs across, like content through a morph.
                        .id(activity.id + (AlertMetrics.value(for: activity) ?? ""))
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace).combined(with: .opacity))
                }
            case .expanded:
                ExpandedPanelView(model: model, metrics: metrics)
                    .frame(width: metrics.expandedSize.width, height: metrics.expandedSize.height)
            }
        }
        // The host spans the largest panel; content sits top-centre at the current size.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IslandTokens.Color.primary)
        .environment(\.colorScheme, .dark)
    }
}

enum PanelMetrics {
    static let inset = IslandTokens.Space.l + 4      // 20: side and bottom padding inside the panel
    static let othersWidth: CGFloat = 176
    /// The page dots under the content.
    static let dotsHeight: CGFloat = 24
    /// Wide enough that each side of the camera band holds the time, or the tray switch and the battery.
    static let width: CGFloat = 440
    /// The band's side padding (tighter than the body's: the ears are narrow).
    static let bandInset: CGFloat = 14
}

/// Peek: one line under the camera (level HUDs use the ears instead, see `LevelEarsView`).
struct PeekView: View {
    let activity: Activity

    var body: some View {
        if activity.media != nil {
            TrackPeekView(activity: activity)
        } else {
            AlertPeekView(activity: activity)
        }
    }
}

struct AlertPeekView: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: activity.symbol)
                .font(IslandTokens.Glyph.peek)
                .foregroundStyle(activity.tint.map(Color.init) ?? IslandTokens.Color.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20)
            Text(activity.title)
                .font(IslandTokens.Font.peekTitle)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: IslandTokens.Space.s)
            if let progress = activity.progress, !(activity.subtitle?.hasSuffix("%") ?? false) {
                ProgressCapsule(value: progress, tint: activity.tint)
                    .frame(width: 48, height: 4)
            }
            if let detail = activity.subtitle {
                Text(detail)
                    .font(IslandTokens.Font.compact)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, IslandTokens.Space.l)
        .accessibilityElement(children: .combine)
    }
}

/// The open panel: camera row (inline level in the left ear), then one content block.
struct ExpandedPanelView: View {
    let model: IslandContentModel
    let metrics: IslandContentMetrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // The camera row stays pure black; only the ears carry anything. Each side is held to the
            // space beside the camera: anything wider would slide under the housing and vanish.
            let ear = max(0, (metrics.expandedSize.width - metrics.notchWidth) / 2 - PanelMetrics.bandInset)
            HStack(spacing: 0) {
                Group {
                    if let level = model.inlineLevel?.level {
                        InlineLevelView(level: level, tint: model.inlineLevel?.tint, style: ZenithPreferences.shared.hudStyle(for: level.kind))
                            .transition(.opacity)
                    } else {
                        HStack(spacing: IslandTokens.Space.s) {
                            ClockBadge()
                            if model.showsPageTabs {
                                PageToggle(page: model.page, count: model.shelf.files.count,
                                           home: PanelPages.first(model.activities), onSelect: model.onPageChange)
                            }
                        }
                        .transition(.opacity)
                    }
                }
                .frame(width: ear, alignment: .leading)
                .clipped()
                .padding(.leading, PanelMetrics.bandInset)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if let b = model.battery {
                        // The percentage gives way first if a narrow ear can't hold everything.
                        ViewThatFits(in: .horizontal) {
                            BatteryBadge(battery: b)
                            BatteryBadge(battery: b, showsPercent: false)
                        }
                    }
                }
                .frame(width: ear, alignment: .trailing)
                .padding(.trailing, PanelMetrics.bandInset)
                .clipped()
            }
            .frame(height: metrics.notchHeight)
            .animation(.easeOut(duration: 0.15), value: model.inlineLevel == nil)

            let pages = model.pages
            ZStack {
                pageBody(model.page)
                    .padding(.horizontal, PanelMetrics.inset)
                    .padding(.top, IslandTokens.Space.s)
                    .padding(.bottom, model.page == .tray ? IslandTokens.Space.l : IslandTokens.Space.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .id(model.page)
                    // A short slide with a fade (not a full-width carousel).
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .offset(x: model.pageForward ? 40 : -40).combined(with: .opacity),
                        removal: .offset(x: model.pageForward ? -40 : 40).combined(with: .opacity)))
            }
            .clipped()
            if pages.count > 1, model.page != .tray, PanelPages.activity(for: model.page, in: model.activities)?.share == nil {
                PageDots(pages: pages, current: model.page, activities: model.activities) { model.onPageChange($0) }
                    .frame(height: PanelMetrics.dotsHeight)
                    .padding(.top, -6)
                    .padding(.bottom, 2)
            }
        }
    }

    @ViewBuilder private func pageBody(_ page: PanelPage) -> some View {
        switch page {
        case .tray:
            if model.drop != .none, model.canSend {
                ShareDropZones(drop: model.drop, sends: model.dropSends, keeps: ZenithPreferences.shared.fileTrayEnabled)
            } else {
                TrayView(shelf: model.shelf, drop: model.drop)
            }
        case .calendar:
            CalendarHome(state: model.calendar, weather: model.weather, onOpenURL: model.onOpenURL)
        case .activity:
            if let a = PanelPages.activity(for: page, in: model.activities) {
                if a.media != nil {
                    MediaCard(activity: a, volume: ZenithPreferences.shared.playerVolumeSlider ? model.volume : nil, upNext: model.upNext,
                              lyrics: ZenithPreferences.shared.playerLyrics && model.lyrics != .unavailable ? model.lyrics : nil, onAction: model.onMedia)
                } else if let share = a.share {
                    ShareCard(share: share, onAction: model.onShare)
                } else if let event = a.calendarEvent {
                    EventCard(activity: a, event: event, onOpenURL: model.onOpenURL)
                } else {
                    PrimaryCard(activity: a, onAction: model.onActivityAction, onDismiss: model.onActivityDismiss)
                }
            } else {
                CalendarHome(state: model.calendar, weather: model.weather, onOpenURL: model.onOpenURL)
            }
        }
    }
}

/// Where you are among the open island's pages: a dot per activity page, small glyphs for the
/// calendar and the tray, and one selection capsule that slides to the current page. Each mark is
/// a ≥ 24 pt button; VoiceOver pages with swipe up/down on the row.
struct PageDots: View {
    let pages: [PanelPage]
    let current: PanelPage
    let activities: ArbiterResult
    let onSelect: (PanelPage) -> Void
    @Namespace private var selection
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let index = pages.firstIndex(of: current) ?? 0
        HStack(spacing: 0) {
            ForEach(pages, id: \.self) { p in
                Button { onSelect(p) } label: {
                    ZStack {
                        if p == current {
                            Capsule()
                                .fill(Color.white.opacity(0.16))
                                .frame(width: 20, height: 12)
                                .matchedGeometryEffect(id: "selection", in: selection)
                        }
                        mark(p)
                    }
                    .frame(minWidth: 24, minHeight: PanelMetrics.dotsHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(name(p))
                .accessibilityHidden(true)
            }
        }
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: current)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pages")
        .accessibilityValue("\(name(current)), page \(index + 1) of \(pages.count)")
        .accessibilityAdjustableAction { dir in
            let j = dir == .increment ? index + 1 : index - 1
            if pages.indices.contains(j) { onSelect(pages[j]) }
        }
    }

    @ViewBuilder private func mark(_ p: PanelPage) -> some View {
        let on = p == current
        let color = on ? IslandTokens.Color.primary : (hovering ? IslandTokens.Color.secondary : IslandTokens.Color.tertiaryText)
        switch p {
        case .calendar:
            Image(systemName: "calendar").font(IslandTokens.Glyph.dot).foregroundStyle(color)
        case .tray:
            EmptyView()
        case .activity:
            Circle().fill(color).frame(width: IslandTokens.dotSize, height: IslandTokens.dotSize)
        }
    }

    private func name(_ p: PanelPage) -> String {
        switch p {
        case .calendar: "Calendar"
        case .tray: "File tray"
        case .activity: PanelPages.activity(for: p, in: activities)?.title ?? "Activity"
        }
    }
}

struct PrimaryCard: View {
    let activity: Activity
    var onAction: (String) -> Void = { _ in }
    var onDismiss: (String) -> Void = { _ in }
    @State private var hovering = false

    var body: some View {
        if let id = activity.appBundleID, let url = AppOpener.url(for: id) {
            // The card opens the app behind it (a Claude Code session: the app it runs in).
            Button { AppOpener.open(url) } label: { content.contentShape(Rectangle()) }
                .buttonStyle(PressScaleStyle())
                .help("Open \(AppOpener.name(of: url))")
                .accessibilityHint("Opens \(AppOpener.name(of: url))")
        } else {
            content
        }
    }

    private var content: some View {
        HStack(alignment: .center, spacing: IslandTokens.Space.m) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(IslandTokens.Color.card)
                Image(systemName: activity.symbol)
                    .font(IslandTokens.Glyph.card)
                    .foregroundStyle(activity.tint.map(Color.init) ?? IslandTokens.Color.accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 48, height: 48)
            // A dismissible activity's ×, on the glyph's corner while the pointer is on the card.
            .overlay(alignment: .topLeading) {
                if activity.dismissible, hovering {
                    RemoveButton(help: "Remove") { onDismiss(activity.id) }
                        .accessibilityHidden(true) // the card's Remove action covers it
                        .offset(x: -8, y: -8)
                        .transition(.opacity)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title)
                    .font(IslandTokens.Font.peekTitle)
                    .lineLimit(1)
                if let subtitle = activity.subtitle {
                    Text(subtitle)
                        .font(IslandTokens.Font.body)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(1)
                }
                if let progress = activity.progress {
                    ProgressCapsule(value: progress, tint: activity.tint)
                        .frame(height: 4)
                        .padding(.top, IslandTokens.Space.xs)
                }
            }
            Spacer(minLength: IslandTokens.Space.s)
            // The live value is the hero: timers, percentages, durations.
            // The hero is for live values (countdowns, percentages, ∞); a word like "On" stays small.
            if let trailing = activity.trailingText {
                Text(trailing)
                    .font(trailing.contains(where: \.isNumber) || trailing == "∞" ? IslandTokens.Font.hero : IslandTokens.Font.peekTitle)
                    // Same colour as the compact ear, so the value reads as one thing open or closed.
                    .foregroundStyle(activity.tint.map(Color.init) ?? IslandTokens.Color.primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .layoutPriority(1)
                    .accessibilityLabel(activity.title + ", " + (trailing == "∞" ? "until you turn it off" : trailing))
            }
            if let action = activity.actionTitle {
                CardActionButton(title: action) { onAction(activity.id) }
                    .accessibilityLabel("\(action), \(activity.title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if activity.dismissible { Button("Remove \(activity.title)") { onDismiss(activity.id) } }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// The small × that removes something (a tray file, a dismissible activity): shown on hover, with a full hit target.
struct RemoveButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Color.black)
                .frame(width: 16, height: 16)
                .background(Color.white.opacity(0.85), in: Circle())
                .frame(width: IslandTokens.hitTarget, height: IslandTokens.hitTarget)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .help(help)
    }
}

struct OthersList: View {
    let activities: [Activity]
    let onFocus: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(activities) { a in
                Button { onFocus(a.id) } label: {
                    HStack(spacing: IslandTokens.Space.s) {
                        Image(systemName: a.symbol)
                            .font(IslandTokens.Glyph.small)
                            .foregroundStyle(a.tint.map(Color.init) ?? IslandTokens.Color.secondary)
                            .frame(width: 16)
                        Text(a.title)
                            .font(IslandTokens.Font.body)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let t = a.trailingText {
                            Text(t)
                                .font(IslandTokens.Font.caption.monospacedDigit())
                                .foregroundStyle(IslandTokens.Color.secondary)
                        }
                    }
                    .padding(.horizontal, IslandTokens.Space.s)
                    .frame(height: IslandTokens.hitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityLabel("\(a.title). Show in the island")
                .accessibilityValue(a.trailingText ?? "")
            }
        }
    }
}

/// Nothing live: one quiet line, not a slab.
struct EmptyHome: View {
    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: "sparkles")
                .font(IslandTokens.Glyph.small)
                .foregroundStyle(IslandTokens.Color.secondary)
                .accessibilityHidden(true)
            Text("Nothing live")
                .font(IslandTokens.Font.body.weight(.semibold))
            Spacer(minLength: IslandTokens.Space.s)
            HStack(spacing: 3) {
                KeyCap("⌃")
                KeyCap("⌥")
                KeyCap("Space")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Control Option Space opens and closes this panel")
        }
        .frame(maxHeight: .infinity)
    }
}

struct KeyCap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(IslandTokens.Color.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 17)
            .background(IslandTokens.Color.tertiary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct ProgressCapsule: View {
    let value: Double
    var tint: ActivityTint?

    var body: some View {
        LevelBar(value: value, tint: tint ?? nil, fallbackAccent: true)
            .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

/// `press` token (§8): scale 0.97, 120 ms ease-out-strong.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    /// Hover state lives in a View (not the style), where SwiftUI keeps it stable.
    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .opacity(isEnabled ? 1 : 0.35)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.12 : (hovering && isEnabled ? 0.07 : 0)))
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// The open card's action ("Turn Off"): a quiet capsule that brightens on hover.
struct CardActionButton: View {
    let title: String
    var symbol: String?
    /// White on black: the one answer that moves things on (Accept, Send again).
    var prominent = false
    /// Takes the width it's given, for a pair of equal choices.
    var fills = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(IslandTokens.Glyph.small) }
                Text(title).lineLimit(1)
            }
                .font(IslandTokens.Font.body.weight(.semibold))
                .foregroundStyle(prominent ? Color.black : IslandTokens.Color.primary)
                .padding(.horizontal, IslandTokens.Space.m)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 34 : IslandTokens.hitTarget)
                .background(Color.white.opacity(prominent ? (hovering ? 0.88 : 1) : hovering ? 0.24 : 0.16), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// The camera band's left ear: the time, to the minute (redrawn once a minute while open).
struct ClockBadge: View {
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            Text(ctx.date, format: .dateTime.hour().minute())
                .font(IslandTokens.Font.compact)
                .contentTransition(.numericText())
                .foregroundStyle(IslandTokens.Color.primary)
                .accessibilityLabel(ctx.date.formatted(date: .omitted, time: .shortened))
        }
    }
}

/// The camera band's right corner: percentage and a battery drawn to its real level (SF Symbols
/// only have quarter steps). Green with a bolt while charging, red at 20% and below.
struct BatteryBadge: View {
    let battery: BatteryLevel
    var showsPercent = true

    private var fill: Color {
        if battery.charging { return Color(ActivityTint.green) }
        if battery.percent <= 20 { return Color(ActivityTint.red) }
        return IslandTokens.Color.primary
    }

    var body: some View {
        HStack(spacing: 5) {
            if showsPercent {
                Text("\(battery.percent)%")
                    .font(IslandTokens.Font.compact)
                    .contentTransition(.numericText())
                    .foregroundStyle(battery.charging ? fill : IslandTokens.Color.primary)
                    .fixedSize()
            }
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(IslandTokens.Color.secondary, lineWidth: 1)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(fill)
                        .frame(width: max(2, 19 * CGFloat(battery.percent) / 100))
                        .padding(2)
                    if battery.charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: 25, height: 12)
                RoundedRectangle(cornerRadius: 1).fill(IslandTokens.Color.secondary).frame(width: 1.5, height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(battery.percent) percent\(battery.charging ? ", charging" : "")")
    }
}

/// The camera band's left ear: condition glyph and temperature (weather).
struct WeatherBadge: View {
    let weather: WeatherSnapshot

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: weather.symbol)
                .symbolRenderingMode(.multicolor)
                .font(IslandTokens.Glyph.small)
            Text(weather.temperatureText)
                .font(IslandTokens.Font.compact)
                .contentTransition(.numericText())
        }
        .foregroundStyle(IslandTokens.Color.primary)
        .help("\(weather.condition) · \(weather.rangeText) · \(weather.place)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weather.condition), \(weather.temperatureText), in \(weather.place)")
    }
}

/// Brings an app forward (launching it if needed). App URLs are looked up once per bundle id.
@MainActor
enum AppOpener {
    private static var cache: [String: URL?] = [:]

    static func url(for bundleID: String) -> URL? {
        if let hit = cache[bundleID] { return hit }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        cache[bundleID] = url
        return url
    }

    static func name(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func open(_ url: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }
}
