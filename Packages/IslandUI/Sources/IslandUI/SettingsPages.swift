import AppKit
import IslandCore
import Observation
import SwiftUI

// MARK: - Window

/// Lets a menu open Settings on a given page ("Custom Lengths…" → Utilities).
@MainActor @Observable
public final class SettingsRouter {
    public static let shared = SettingsRouter()
    /// A `SettingsPage` raw value; consumed by the window as it switches.
    public var requested: String?
}

/// The Settings window (PLAN.md §3.6): a System Settings–style sidebar of focused pages, each
/// opening with a header that says what it's for. Pages are short enough to read at a glance;
/// long explanations live in the row's second line, not in paragraphs.
public struct SettingsView: View {
    @Bindable var prefs: ZenithPreferences
    let version: String
    let pulse: PulseStatus?
    @State private var page: SettingsPage
    @State private var status = SettingsStatus()

    public init(prefs: ZenithPreferences, version: String, pulse: PulseStatus? = nil) {
        self.prefs = prefs
        self.version = version
        self.pulse = pulse
        // Debug/screenshot aid: `-ZenithSettingsTab appearance` opens on that page.
        let start = SettingsRouter.shared.requested ?? UserDefaults.standard.string(forKey: "ZenithSettingsTab") ?? ""
        SettingsRouter.shared.requested = nil
        _page = State(initialValue: SettingsPage(rawValue: start) ?? .general)
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Section {
                    ForEach(SettingsPage.island) { row($0) }
                }
                Section("Live Activities") {
                    ForEach(SettingsPage.activities) { row($0) }
                }
                Section {
                    ForEach(SettingsPage.more) { row($0) }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .navigationSplitViewColumnWidth(200)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .id(page)
                .navigationTitle(page.title)
                .toolbar { PageTitleItem(page: page) }
        }
        // The whole window is frosted: the desktop glows through.
        .background(WindowMaterial().ignoresSafeArea())
        .frame(width: 860, height: 660)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .zenithStatusChanged)) { _ in refresh() }
        .onChange(of: SettingsRouter.shared.requested) { _, r in
            guard let r else { return }
            SettingsRouter.shared.requested = nil
            if let p = SettingsPage(rawValue: r) { page = p }
        }
        .environment(status)
    }

    private func row(_ p: SettingsPage) -> some View {
        Label {
            Text(p.shortTitle)
        } icon: {
            IconTile(symbol: p.symbol, color: p.color, size: 22)
        }
        .tag(p)
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .general: GeneralPage(prefs: prefs)
        case .appearance: AppearancePage(prefs: prefs)
        case .nowPlaying: NowPlayingPage(prefs: prefs, pulse: pulse)
        case .huds: HUDSettings(prefs: prefs, status: pulse)
        case .calendar: CalendarPage(prefs: prefs, pulse: pulse)
        case .system: SystemPage(prefs: prefs)
        case .sharing: PhoneSharingPage(prefs: prefs, pulse: pulse)
        case .utilities: UtilitiesPage(prefs: prefs)
        case .integrations: IntegrationsPage(prefs: prefs, pulse: pulse)
        case .about: AboutPage(version: version)
        }
    }

    private func refresh() { status.refresh(pulse) }
}

enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case general, appearance, nowPlaying = "live", huds = "hud", calendar, system, sharing = "phone", utilities, integrations, about
    var id: Self { self }

    static let island: [SettingsPage] = [.general, .appearance]
    static let activities: [SettingsPage] = [.nowPlaying, .huds, .calendar, .system, .sharing, .utilities]
    static let more: [SettingsPage] = [.integrations, .about]

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .nowPlaying: "Now Playing"
        case .huds: "Volume & Brightness"
        case .calendar: "Calendar & Weather"
        case .system: "Battery & Devices"
        case .sharing: "Phone Sharing"
        case .utilities: "Utilities"
        case .integrations: "Integrations"
        case .about: "About Zenith"
        }
    }

    /// Sidebar names (the page header has room for the full one).
    var shortTitle: String {
        switch self {
        case .huds: "Volume"
        case .calendar: "Calendar"
        case .system: "Battery"
        case .about: "About"
        default: title
        }
    }

    var subtitle: String {
        switch self {
        case .general: "How the island opens, where it shows and when it steps aside."
        case .appearance: "The island's surface, colour and motion."
        case .nowPlaying: "Album art and live bars beside the camera, a player when you open it."
        case .huds: "Your volume, brightness and keyboard-light keys, shown in the island."
        case .calendar: "Countdowns to your next event, today's weather and your month."
        case .system: "Charging, low battery, headphones and earbuds, Focus, camera and mic."
        case .sharing: "Files to and from your Android phone, through the notch."
        case .utilities: "Timers, Pomodoro, Keep Awake, downloads and the file tray."
        case .integrations: "Put live activities in the island from Claude Code, your builds, or your own scripts."
        case .about: "Free and open source. Nothing leaves your Mac."
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintbrush.fill"
        case .nowPlaying: "music.note"
        case .huds: "speaker.wave.2.fill"
        case .calendar: "calendar"
        case .system: "battery.75percent"
        case .sharing: "smartphone"
        case .utilities: "timer"
        case .integrations: "terminal.fill"
        case .about: "info"
        }
    }

    var color: Color {
        switch self {
        case .general: Color(white: 0.55)
        case .appearance: .blue
        case .nowPlaying: .pink
        case .huds: .indigo
        case .calendar: .red
        case .system: .green
        case .sharing: .teal
        case .utilities: .orange
        case .integrations: Color(red: 0.85, green: 0.47, blue: 0.34) // Claude's orange
        case .about: Color(white: 0.4)
        }
    }
}

/// Permission and integration state, re-read whenever Settings comes forward.
@MainActor
@Observable
final class SettingsStatus {
    var hudActive = true
    var waveformDenied = false
    var calendars: [CalendarChoice] = []
    var calendarDenied = false
    var focusNeedsAccess = false
    var apiRunning = false
    var hooksInstalled = false
    var gradleInstalled = false
    var spotifyConnected = false
    var shareBlocked = false

    func refresh(_ p: PulseStatus?) {
        guard let p else { return }
        hudActive = p.hudActive()
        waveformDenied = p.waveformDenied()
        calendars = p.calendars()
        calendarDenied = p.calendarDenied()
        focusNeedsAccess = p.focusNeedsAccess()
        apiRunning = p.apiRunning()
        hooksInstalled = p.claudeHooksInstalled()
        gradleInstalled = p.gradleHooksInstalled()
        spotifyConnected = p.spotifyConnected()
        shareBlocked = p.shareBlocked()
    }

    /// Re-read a moment after a toggle (permissions and providers answer asynchronously).
    func refresh(_ p: PulseStatus?, after ms: Int) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(ms))
            refresh(p)
        }
    }
}

// MARK: - Shared pieces

/// A rounded, colour-filled square holding a white glyph, like System Settings' icons.
struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.12), color], startPoint: .top, endPoint: .bottom))
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The page's name in the title bar, like System Settings (no capsule behind it).
struct PageTitleItem: ToolbarContent {
    let page: SettingsPage

    var body: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .navigation) { label }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) { label }
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            IconTile(symbol: page.symbol, color: page.color, size: 22)
            Text(page.title).font(.title3.weight(.semibold))
        }
        .help(page.subtitle)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Behind-window blur for the whole Settings window.
struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// A grouped form on the frosted window, opening with one line on what the page is for
/// (the page's name is in the title bar).
struct SettingsForm<Content: View>: View {
    let page: SettingsPage
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            content
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 0, for: .scrollContent)
    }
}

/// A feature's main switch, with its icon tile: sub-options below it stay plain.
struct FeatureToggle: View {
    let symbol: String
    let color: Color
    @Binding var isOn: Bool
    let title: String
    var subtitle: String?

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 10) {
                IconTile(symbol: symbol, color: color, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let subtitle {
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .accessibilityHint(subtitle ?? "")
    }
}

/// A slider with its value written beside it.
struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String
    var spoken: (Double) -> String = { "\($0)" }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range, step: step)
                    .frame(width: 180)
                    .accessibilityValue(spoken(value))
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }
}

func openPrivacy(_ anchor: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") { NSWorkspace.shared.open(url) }
}

// MARK: - General

struct GeneralPage: View {
    @Bindable var prefs: ZenithPreferences

    var body: some View {
        SettingsForm(page: .general) {
            Section {
                LaunchAtLoginToggle()
                FeatureToggle(symbol: "menubar.rectangle", color: .blue, isOn: $prefs.showMenuBarIcon, title: "Show in the menu bar", subtitle: "When hidden, right-click the island or open Zenith again for Settings.")
                FeatureToggle(symbol: "pause.fill", color: .gray, isOn: $prefs.isPaused, title: "Pause live activities", subtitle: "The island stays dark; a click still opens it.")
            }

            Section("Opening") {
                Picker("Open the island", selection: $prefs.expandTrigger) {
                    Text("On hover").tag(ExpandTrigger.hover)
                    Text("On click").tag(ExpandTrigger.click)
                }
                .pickerStyle(.segmented)
                if prefs.expandTrigger == .hover {
                    ValueSlider(title: "Open delay",
                                value: Binding(get: { Double(prefs.hoverDelayMs) }, set: { prefs.hoverDelayMs = Int($0) }),
                                range: 0...300, step: 25, format: { "\(Int($0)) ms" }, spoken: { "\(Int($0)) milliseconds" })
                }
                LabeledContent("Keyboard") {
                    HStack(spacing: 3) {
                        KeyCapLight("⌃"); KeyCapLight("⌥"); KeyCapLight("Space")
                        Text("opens or closes").foregroundStyle(.secondary).padding(.leading, 4)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Control Option Space opens or closes the island")
                }
                FeatureToggle(symbol: "hand.tap.fill", color: .pink, isOn: $prefs.hapticsEnabled, title: "Haptic feedback")
            }

            Section("Displays") {
                Picker("Show the island", selection: $prefs.displayMode) {
                    Text("On the main display").tag(DisplayMode.mainScreen)
                    Text("On every display").tag(DisplayMode.allScreens)
                    Text("On the display you're using").tag(DisplayMode.followCursor)
                }
            }

            Section {
                FeatureToggle(symbol: "arrow.up.left.and.arrow.down.right", color: .gray,
                              isOn: Binding(get: { !prefs.showInFullScreen }, set: { prefs.showInFullScreen = !$0 }), title: "Full-screen apps")
                FeatureToggle(symbol: "rectangle.3.group.fill", color: .indigo, isOn: $prefs.hideInMissionControl, title: "Mission Control", subtitle: "Needs Accessibility access.")
                FeatureToggle(symbol: "gamecontroller.fill", color: .purple, isOn: $prefs.hideWhileGaming, title: "Games", subtitle: "Any app in the App Store's Games category, while it's in front.")
            } header: {
                Text("Step aside during")
            }

            Section("Experimental") {
                FeatureToggle(symbol: "flask.fill", color: .teal, isOn: $prefs.pinnedSpace, title: "Keep the island still during Space switches", subtitle: "Uses a private macOS API. Zenith turns it off by itself if the API goes away.")
            }
        }
    }
}

/// A key cap for Settings' light-or-dark window (the island's own is white-on-black).
struct KeyCapLight: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 19)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

// MARK: - Appearance

struct AppearancePage: View {
    @Bindable var prefs: ZenithPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func seconds(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }

    var body: some View {
        SettingsForm(page: .appearance) {
            Section {
                MaterialPicker(selection: $prefs.islandMaterial)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                if reduceTransparency, prefs.islandMaterial != .black {
                    Label("Reduce Transparency is on, so the island stays solid black.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Island style")
            } footer: {
                Text("See-through styles show while the island is open. The strip beside the camera stays black.")
                    .foregroundStyle(.secondary)
            }

            Section {
                AccentPicker(prefs: prefs)
                Picker(selection: $prefs.idleActivity) {
                    ForEach(IdleActivity.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("When nothing is live")
                    Text(prefs.idleActivity == .off ? "The notch stays empty." : "Shows in the closed island until something live takes over.")
                }
                .pickerStyle(.segmented)
                FeatureToggle(symbol: "circle.grid.2x1.fill", color: .cyan, isOn: $prefs.showSideBubbles, title: "Side bubbles", subtitle: "Other live activities as small circles beside the island.")
            }

            Section("Motion") {
                Picker(selection: $prefs.motionSpeed) {
                    ForEach(MotionSpeed.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Animation speed")
                    Text(reduceMotion ? "Reduce Motion is on, so the island crossfades instead."
                         : prefs.motionSpeed == .smooth ? "Soft springs that settle gently."
                         : prefs.motionSpeed == .fast ? "Quicker, with less bounce."
                         : "Opens and closes in about a tenth of a second.")
                }
                .pickerStyle(.segmented)
                .disabled(reduceMotion)
                ValueSlider(title: "Alerts stay for", value: $prefs.peekSeconds, range: 1...5, step: 0.5,
                            format: { "\(Self.seconds($0)) s" }, spoken: { "\(Self.seconds($0)) seconds" })
            }
        }
    }
}

/// Island styles as small scenes: a colourful desktop with the open island on top, drawn the way
/// each style really looks (the blur is the wallpaper itself, blurred, under a black veil).
struct MaterialPicker: View {
    @Binding var selection: IslandMaterial

    var body: some View {
        // One slow clock for every scene; still under Reduce Motion or when the window can't be seen.
        PreviewClock { phase in
            HStack(spacing: 12) {
                ForEach(IslandMaterial.allCases, id: \.self) { m in
                    MaterialCard(material: m, phase: phase, selected: m == selection) {
                        withAnimation(.snappy(duration: 0.2)) { selection = m }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Island style")
    }
}

struct MaterialCard: View {
    let material: IslandMaterial
    var phase: Double = 0.3
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                MaterialScene(material: material, phase: phase)
                    .frame(height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(hovering ? 0.25 : 0.1),
                                          lineWidth: selected ? 2.5 : 1)
                    }
                    .scaleEffect(hovering && !selected ? 1.02 : 1)
                VStack(spacing: 1) {
                    Text(material.title)
                        .font(.callout.weight(selected ? .semibold : .regular))
                    Text(material.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .accessibilityLabel(material.title)
        .accessibilityHint(material.detail)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// A wallpaper with the open island on it, in one style. A window drifts slowly behind the
/// island so the styles show what they do: Black hides it, Glass clears quickly and lets it
/// through under a lit edge, Blur fades it out slowly towards the bottom.
struct MaterialScene: View {
    let material: IslandMaterial
    /// 0…1, the drift cycle (MaterialPicker drives one clock for all cards).
    var phase: Double = 0.3

    private var blurRadius: CGFloat {
        switch material {
        case .black: 0
        case .glass: 2.5
        case .blur: 7
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let island = CGRect(x: w * 0.1, y: 0, width: w * 0.8, height: h * 0.72)
            let band = h * 0.14
            let scene = Wallpaper(phase: phase).frame(width: w, height: h)
            ZStack(alignment: .topLeading) {
                scene
                ZStack(alignment: .top) {
                    if material.usesBlur {
                        scene.blur(radius: blurRadius).offset(x: -island.minX)
                    }
                    // Solid under the camera band, then the style's own fade (as the island draws it).
                    let start = min(1, band / island.height + 0.02)
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: band / island.height),
                    ] + material.tintStops.map {
                        .init(color: .black.opacity($0.alpha), location: start + $0.position * (1 - start))
                    }, startPoint: .top, endPoint: .bottom)
                    if material == .glass {
                        // The lit edge: a soft highlight from the top-left.
                        LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .center)
                    }
                    PlayerSketch(band: band)
                }
                .frame(width: island.width, height: island.height)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous))
                .overlay {
                    if material.rimOpacity > 0 {
                        UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                                          lineWidth: 0.75)
                    }
                }
                .offset(x: island.minX)
                // The menu bar either side of the island.
                Rectangle().fill(.black.opacity(0.25)).frame(width: w, height: band)
                    .mask { Rectangle().overlay { Rectangle().frame(width: island.width).blendMode(.destinationOut) }.compositingGroup() }
            }
            .frame(width: w, height: h, alignment: .topLeading)
        }
        .accessibilityHidden(true)
    }
}

/// A hint of the player inside the mini island.
private struct PlayerSketch: View {
    let band: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(.white.opacity(0.9)).frame(width: 34, height: 3.5)
                    Capsule().fill(.white.opacity(0.5)).frame(width: 24, height: 3)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            Capsule().fill(.white.opacity(0.35)).frame(height: 2.5)
        }
        .padding(.horizontal, 9)
        .padding(.top, band + 7)
        .padding(.bottom, 9)
    }
}

/// A vivid, Sequoia-like wallpaper with a Finder-ish window on it, drifting with `phase`.
struct Wallpaper: View {
    var phase: Double = 0.3

    var body: some View {
        let t = phase * 2 * .pi
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                MeshGradient(width: 3, height: 3, points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5], [Float(0.55 + 0.1 * sin(t)), Float(0.45 + 0.08 * cos(t))], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1],
                ], colors: [
                    .indigo, .purple, .pink,
                    .blue, .orange, .red,
                    .teal, .mint, .yellow,
                ])
                // A window drifting left and right behind the island.
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 2.5) {
                        ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 4, height: 4) }
                    }
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(Color.black.opacity(0.55)).frame(width: [30, 22, 26][i], height: 3)
                    }
                }
                .padding(6)
                .frame(width: w * 0.42, height: h * 0.5, alignment: .topLeading)
                .background(.white, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .offset(x: w * (0.29 + 0.22 * sin(t)), y: h * 0.2)
            }
        }
        .clipped()
    }
}

// MARK: - Now Playing

struct NowPlayingPage: View {
    @Bindable var prefs: ZenithPreferences
    let pulse: PulseStatus?
    @Environment(SettingsStatus.self) private var status

    var body: some View {
        SettingsForm(page: .nowPlaying) {
            Section {
                FeatureToggle(symbol: "music.note", color: .pink, isOn: $prefs.nowPlayingEnabled, title: "Show what's playing", subtitle: "Music, Spotify, podcasts and video in your browser. Swipe sideways on the open island to skip.")
            }
            Section {
                Toggle("Volume slider in the player", isOn: $prefs.playerVolumeSlider)
                FeatureToggle(symbol: "quote.bubble", color: .teal, isOn: $prefs.playerLyrics, title: "Lyrics in the player", subtitle: "Three lines that follow the song. Zenith asks lrclib.net for each song's lyrics, sending only its title, artist, album and length.")
                Toggle("Show an alert when the track changes", isOn: $prefs.trackChangePeeks)
                FeatureToggle(symbol: "waveform", color: .purple, isOn: $prefs.liveWaveform, title: "Live waveform", subtitle: "The bars move with the sound. macOS asks to let Zenith hear audio; it becomes four levels and is never recorded.")
                if prefs.liveWaveform, status.waveformDenied {
                    PermissionWarning(text: "Zenith can't hear audio yet, so the bars use their built-in motion.",
                                      buttonTitle: "Open Privacy & Security…") { openPrivacy("Privacy_AudioCapture") }
                }
                Toggle(isOn: $prefs.cleanMediaTitles) {
                    Text("Tidy titles")
                    Text("Hides “(Remastered 2011)”, “– Radio Edit” and the like.")
                }
                Toggle(isOn: $prefs.hideMediaWhileSourceActive) {
                    Text("Hide while the playing app is in front")
                    Text("You're already looking at it.")
                }
            }
            .disabled(!prefs.nowPlayingEnabled)
            .onChange(of: prefs.liveWaveform) { status.refresh(pulse, after: 600) }
        }
    }
}

// MARK: - Calendar & Weather

struct CalendarPage: View {
    @Bindable var prefs: ZenithPreferences
    let pulse: PulseStatus?
    @Environment(SettingsStatus.self) private var status

    var body: some View {
        SettingsForm(page: .calendar) {
            Section("Calendar") {
                FeatureToggle(symbol: "calendar", color: .red, isOn: $prefs.calendarEnabled, title: "Upcoming events", subtitle: "A countdown before each event, your day when the island opens, and Join for video calls.")
                if prefs.calendarEnabled, status.calendarDenied {
                    PermissionWarning(text: "Zenith can't see your calendars. Allow it in Privacy & Security.",
                                      buttonTitle: "Open Privacy & Security…") { openPrivacy("Privacy_Calendars") }
                }
                Group {
                    Picker("Start the countdown", selection: $prefs.calendarLeadMinutes) {
                        Text("5 minutes before").tag(5)
                        Text("10 minutes before").tag(10)
                        Text("15 minutes before").tag(15)
                        Text("30 minutes before").tag(30)
                    }
                    Toggle("Play a sound when an event starts", isOn: $prefs.calendarSound)
                    if prefs.calendarEnabled, !status.calendars.isEmpty {
                        DisclosureGroup("Calendars (\(status.calendars.count - prefs.hiddenCalendars.intersection(status.calendars.map(\.id)).count) of \(status.calendars.count))") {
                            ForEach(status.calendars) { c in
                                Toggle(isOn: Binding(get: { !prefs.hiddenCalendars.contains(c.id) },
                                                     set: { on in if on { prefs.hiddenCalendars.remove(c.id) } else { prefs.hiddenCalendars.insert(c.id) } })) {
                                    HStack(spacing: 6) {
                                        Circle().fill(Color(c.color)).frame(width: 9, height: 9).accessibilityHidden(true)
                                        Text(c.title)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
                .disabled(!prefs.calendarEnabled)
            }

            Section {
                FeatureToggle(symbol: "cloud.sun.fill", color: .cyan, isOn: $prefs.weatherEnabled, title: "Today's weather", subtitle: "Beside the camera when the island opens, and in place of an empty day.")
                WeatherCityField(prefs: prefs, lookUp: pulse?.lookUpCity)
                    .disabled(!prefs.weatherEnabled)
            } header: {
                Text("Weather")
            } footer: {
                Text("From Open-Meteo, no account. Only your city's name, then coordinates rounded to about 1 km, are sent.")
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: prefs.calendarEnabled) {
            // Access is asked for asynchronously; pick up the list once it's granted.
            Task { @MainActor in
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(500))
                    status.refresh(pulse)
                    if !status.calendars.isEmpty || status.calendarDenied { break }
                }
            }
        }
    }
}

// MARK: - Battery & Devices

struct SystemPage: View {
    @Bindable var prefs: ZenithPreferences
    @Environment(SettingsStatus.self) private var status

    var body: some View {
        SettingsForm(page: .system) {
            Section("Battery") {
                FeatureToggle(symbol: "bolt.fill", color: .orange, isOn: $prefs.batteryEnabled, title: "Charging and battery alerts", subtitle: "Plugging in, fully charged, low battery and Low Power Mode.")
                Group {
                    Picker("Warn at", selection: $prefs.batteryLowThreshold) {
                        Text("10%").tag(10)
                        Text("20%").tag(20)
                        Text("30%").tag(30)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Play sounds", isOn: $prefs.batterySounds)
                }
                .disabled(!prefs.batteryEnabled)
            }

            Section("Headphones and speakers") {
                FeatureToggle(symbol: "earbuds", color: .blue, isOn: $prefs.bluetoothDevicesEnabled, title: "Bluetooth", subtitle: "AirPods, earbuds and speakers connecting, with battery where they report it. macOS asks for Bluetooth access.")
                FeatureToggle(symbol: "cable.connector", color: .teal, isOn: $prefs.wiredDevicesEnabled, title: "Wired", subtitle: "USB-C earphones, DACs and the headphone jack.")
            }

            Section("Privacy and Focus") {
                FeatureToggle(symbol: "video.fill", color: .green, isOn: $prefs.privacyIndicatorEnabled, title: "Camera and microphone in use", subtitle: "A green or orange glyph beside the camera while an app records.")
                FeatureToggle(symbol: "moon.fill", color: .indigo, isOn: $prefs.focusEnabled, title: "Focus", subtitle: "Which Focus is on, in its own colour. Reading it needs Full Disk Access; nothing leaves your Mac.")
                if prefs.focusEnabled, status.focusNeedsAccess {
                    PermissionWarning(text: "Allow Zenith in Full Disk Access, then come back.",
                                      buttonTitle: "Open Full Disk Access…") { openPrivacy("Privacy_AllFiles") }
                }
            }
        }
    }
}

// MARK: - Utilities

struct UtilitiesPage: View {
    @Bindable var prefs: ZenithPreferences
    var shelf: FileShelf = .shared

    var body: some View {
        SettingsForm(page: .utilities) {
            Section {
                FeatureToggle(symbol: "timer", color: .orange, isOn: $prefs.timerSounds, title: "Timers and Pomodoro", subtitle: "Start one from the menu bar or by right-clicking the island. A sound plays when time's up.")
                FeatureToggle(symbol: "cup.and.saucer.fill", color: .brown, isOn: $prefs.keepAwakeDisplay, title: "Keep Awake keeps the display on", subtitle: "Off: the Mac stays awake but the screen can dim.")
                FeatureToggle(symbol: "bell.fill", color: .yellow, isOn: $prefs.hourlyChime, title: "Hourly chime", subtitle: "A soft sound on the hour, 8:00 to 22:00.")
            } header: {
                Text("Time")
            }

            PomodoroSection(plan: $prefs.pomodoroPlan)

            Section("Files") {
                FeatureToggle(symbol: "arrow.down.circle.fill", color: .blue, isOn: $prefs.downloadsEnabled, title: "Download progress", subtitle: "Downloads into your Downloads folder from Safari, Chrome and other browsers.")
                FeatureToggle(symbol: "tray.fill", color: .mint, isOn: $prefs.fileTrayEnabled, title: "File tray", subtitle: "Drag files to the notch to keep them; drag them out into any app.")
                if !shelf.isEmpty {
                    LabeledContent("In the tray") {
                        HStack(spacing: 10) {
                            Text(shelf.summary).foregroundStyle(.secondary)
                            Button("Clear") { shelf.removeAll() }
                        }
                    }
                }
            }
        }
    }
}

/// Pomodoro lengths: a preset, or any focus/break/rounds combination.
struct PomodoroSection: View {
    @Binding var plan: PomodoroPlan
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var preset: Binding<String> {
        Binding(get: { plan.presetName ?? "Custom" },
                set: { name in if let p = PomodoroPlan.presets.first(where: { $0.name == name }) { plan = p.plan } })
    }

    var body: some View {
        Section {
            Picker(selection: preset) {
                ForEach(PomodoroPlan.presets, id: \.name) { p in
                    Text(p.name).tag(p.name)
                }
                if plan.presetName == nil {
                    Divider()
                    Text("Custom").tag("Custom")
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Preset")
                    Text(plan.summary)
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: Double(plan.focus)))
                }
            }
            .accessibilityLabel("Pomodoro preset")
            .accessibilityHint(plan.spokenSummary)
            MinutesStepper(title: "Focus", value: $plan.focus, range: PomodoroPlan.focusRange, step: 5)
            MinutesStepper(title: "Short break", value: $plan.shortBreak, range: PomodoroPlan.shortBreakRange, step: 1)
            MinutesStepper(title: "Long break", value: $plan.longBreak, range: PomodoroPlan.longBreakRange, step: 5)
            MinutesStepper(title: "Rounds before a long break", value: $plan.rounds, range: PomodoroPlan.roundsRange, step: 1, unit: .rounds)
        } header: {
            Text("Pomodoro")
        } footer: {
            Text("Changes apply from the next phase. Start one from the menu bar or the island's right-click menu.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: plan)
    }
}

/// A labelled stepper: the value in tabular figures, then the arrows, so the arrows share the
/// right-hand column with the picker above (as in System Settings).
struct MinutesStepper: View {
    enum Unit { case minutes, rounds }
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    var unit: Unit = .minutes

    private var text: String {
        switch unit {
        case .minutes: "\(value) min"
        case .rounds: "\(value) round\(value == 1 ? "" : "s")"
        }
    }
    private var spoken: String { unit == .minutes ? "\(value) minute\(value == 1 ? "" : "s")" : text }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(text)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(value)))
                    .accessibilityHidden(true)
                Stepper(title, value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }),
                        in: range, step: step)
                    .labelsHidden()
                    .accessibilityLabel(title)
                    .accessibilityValue(spoken)
            }
        }
    }
}

// MARK: - Integrations

struct IntegrationsPage: View {
    @Bindable var prefs: ZenithPreferences
    let pulse: PulseStatus?
    @Environment(SettingsStatus.self) private var status
    @State private var error: String?
    @State private var buildError: String?
    @State private var copied: String?
    @State private var spotifyError: String?
    @State private var connectingSpotify = false

    /// Android's green, darkened a little so the white glyph reads on it.
    static let spotifyGreen = Color(red: 0.11, green: 0.60, blue: 0.30)
    static let gradleGreen = Color(red: 0.16, green: 0.66, blue: 0.40)
    static let example = #"zenith show build "Building" --trailing 42% --progress 0.42 --symbol hammer"#

    var body: some View {
        SettingsForm(page: .integrations) {
            Section {
                FeatureToggle(symbol: "point.3.connected.trianglepath.dotted", color: .gray, isOn: $prefs.activityAPIEnabled, title: "Activity API", subtitle: "A local socket only your user account can reach. Nothing listens on the network.")
                .onChange(of: prefs.activityAPIEnabled) { status.refresh(pulse, after: 300) }
                if prefs.activityAPIEnabled, !status.apiRunning {
                    Label("Couldn't start the Activity API. Turn it off and on again; if that fails, quit and reopen Zenith.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }

            Section {
                HStack(spacing: 12) {
                    IconTile(symbol: "sparkle", color: SettingsPage.integrations.color, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claude Code").font(.headline)
                        Text(!prefs.activityAPIEnabled ? "Turn on the Activity API first."
                             : status.hooksInstalled ? "Connected. Your sessions show in the island."
                             : "Shows when Claude is working, needs you, or is done.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if status.hooksInstalled, prefs.activityAPIEnabled {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.green)
                            .font(.callout.weight(.medium))
                    }
                }
                .padding(.vertical, 2)
                HStack {
                    if status.hooksInstalled {
                        Button("Remove Hooks", role: .destructive) { error = run(pulse?.removeClaudeHooks) }
                        Button("Send a Test") { pulse?.sendTestActivity() }
                    } else {
                        Button("Install Hooks") { error = run(pulse?.installClaudeHooks) }
                            .buttonStyle(.borderedProminent)
                    }
                    Spacer()
                }
                .disabled(!prefs.activityAPIEnabled)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Toggle("Play a sound when Claude finishes", isOn: $prefs.claudeDoneSound)
                    .disabled(!prefs.activityAPIEnabled)
            } footer: {
                Text("Adds Zenith to the hooks in ~/.claude/settings.json and keeps a backup next to it. Remove takes out only Zenith's entries.")
                    .foregroundStyle(.secondary)
            }

            Section {
                FeatureToggle(symbol: "hammer.fill", color: .blue, isOn: $prefs.xcodeBuildsEnabled, title: "Xcode builds",
                              subtitle: "Shows builds from Xcode and xcodebuild as they run. Nothing to install.")
                HStack(spacing: 10) {
                    IconTile(symbol: "hammer.fill", color: Self.gradleGreen, size: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gradle builds")
                        Text(gradleSubtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    if status.gradleInstalled {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.green)
                            .font(.callout.weight(.medium))
                        Button("Remove", role: .destructive) { buildError = run(pulse?.removeGradleHooks) }
                            .accessibilityLabel("Remove Gradle builds")
                    } else {
                        Button("Install") { buildError = run(pulse?.installGradleHooks) }
                            .accessibilityLabel("Install Gradle builds")
                            .disabled(!prefs.activityAPIEnabled)
                    }
                }
                if let buildError {
                    Label(buildError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Toggle("Play a sound when a build finishes", isOn: $prefs.buildSound)
                    .disabled(!prefs.xcodeBuildsEnabled && !(status.gradleInstalled && prefs.activityAPIEnabled))
            } header: {
                Text("Builds")
            } footer: {
                Text("Install adds zenith-builds.gradle to ~/.gradle/init.d (Gradle 8.1 or newer). It never fails or slows a build. Xcode builds with a custom DerivedData folder don't show.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 12) {
                    IconTile(symbol: "music.note.list", color: Self.spotifyGreen, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Spotify queue").font(.headline)
                        Text(status.spotifyConnected ? "Connected. Up next shows in the player while Spotify plays."
                             : "Shows the next songs in the player. Needs your own free Spotify app (steps below).")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if status.spotifyConnected {
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.green)
                            .font(.callout.weight(.medium))
                    }
                }
                .padding(.vertical, 2)
                if status.spotifyConnected {
                    Toggle("Show Up next in the player", isOn: $prefs.upNextEnabled)
                    HStack {
                        Button("Disconnect", role: .destructive) {
                            pulse?.disconnectSpotify()
                            status.refresh(pulse)
                        }
                        Spacer()
                    }
                } else {
                    TextField("Client ID", text: $prefs.spotifyClientID)
                        .font(.system(.body, design: .monospaced))
                        .autocorrectionDisabled()
                        .accessibilityLabel("Spotify Client ID")
                    HStack {
                        Button(connectingSpotify ? "Waiting for Spotify…" : "Connect") {
                            connectingSpotify = true
                            spotifyError = nil
                            Task { @MainActor in
                                spotifyError = await pulse?.connectSpotify()
                                connectingSpotify = false
                                status.refresh(pulse)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(connectingSpotify || prefs.spotifyClientID.trimmingCharacters(in: .whitespaces).isEmpty)
                        Spacer()
                    }
                    if let p = pulse, !p.spotifyRedirectURI.isEmpty {
                        CopyRow(label: "Redirect URI", text: p.spotifyRedirectURI, copied: $copied)
                    }
                }
                if let spotifyError {
                    Label(spotifyError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Spotify")
            } footer: {
                Text("Create an app at developer.spotify.com/dashboard, add the redirect URI above to it, and paste its Client ID. Zenith asks only to read your playback state and keeps the sign-in in your Keychain.")
                    .foregroundStyle(.secondary)
            }

            Section {
                if let path = pulse?.cliPath(), !path.isEmpty {
                    CopyRow(label: "Command", text: path, copied: $copied)
                }
                CopyRow(label: "Example", text: Self.example, copied: $copied)
            } header: {
                Text("Your own scripts")
            } footer: {
                Text("Run zenith --help for show, peek and end. Or write one JSON object per line to ~/Library/Application Support/Zenith/zenith.sock.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!prefs.activityAPIEnabled)
        }
    }

    private var gradleSubtitle: String {
        switch (prefs.activityAPIEnabled, status.gradleInstalled) {
        case (false, true): "Installed. Turn on the Activity API to see builds."
        case (false, false): "Turn on the Activity API first."
        case (true, true): "Connected. Your builds show in the island."
        case (true, false): "Shows Android Studio and command-line builds as they run."
        }
    }

    /// Runs an install or remove; returns its error (nil when it worked).
    @discardableResult
    private func run(_ action: (@MainActor () -> String?)?) -> String? {
        let e = action?()
        status.refresh(pulse)
        return e
    }
}

/// Monospaced text with a Copy button that confirms itself.
struct CopyRow: View {
    let label: String
    let text: String
    @Binding var copied: String?

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                Text(text)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    withAnimation(.easeOut(duration: 0.15)) { copied = text }
                } label: {
                    Image(systemName: copied == text ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 16)
                }
                .buttonStyle(.borderless)
                .help("Copy")
                .accessibilityLabel(copied == text ? "Copied" : "Copy \(label)")
            }
        }
    }
}

// MARK: - Phone Sharing

struct PhoneSharingPage: View {
    @Bindable var prefs: ZenithPreferences
    let pulse: PulseStatus?
    @Environment(SettingsStatus.self) private var status

    var body: some View {
        SettingsForm(page: .sharing) {
            Section {
                FeatureToggle(symbol: "smartphone", color: SettingsPage.sharing.color, isOn: $prefs.phoneSharing, title: "Share with Android phones",
                              subtitle: "Drag a file to the notch and scan the code with your phone’s camera. Both need the same Wi‑Fi; the phone needs no app.")
                if prefs.phoneSharing, status.shareBlocked {
                    LabeledContent {
                        Button("Open System Settings") { pulse?.openNetworkSettings() }
                    } label: {
                        Label("macOS is blocking the local network", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Turn on Zenith under Privacy & Security › Local Network.")
                    }
                }
            }
            if prefs.phoneSharing {
                Section {
                    LabeledContent {
                        Button("Open System Settings") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") { NSWorkspace.shared.open(u) }
                        }
                    } label: {
                        Text("Zenith in the Share menu")
                        Text("macOS keeps new entries off. Turn on Zenith under Extensions › Sharing, then use Share › Zenith on any file.")
                    }
                }
                Section("Receiving") {
                    Toggle(isOn: $prefs.phoneSharingVisible) {
                        Text("Phones can find this Mac")
                        Text("Every file still asks first, and shows a PIN to compare.")
                    }
                    LabeledContent("Save files to") {
                        HStack {
                            Text(prefs.phoneSharingFolderURL.lastPathComponent)
                            Button("Change…", action: pickFolder)
                        }
                    }
                    Toggle("Keep received files in the tray too", isOn: $prefs.phoneSharingToTray)
                        .disabled(!prefs.fileTrayEnabled)
                }
            }
        }
    }

    private func pickFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = prefs.phoneSharingFolderURL
        if p.runModal() == .OK, let u = p.url { prefs.phoneSharingFolder = u.path }
    }
}

// MARK: - About

struct AboutPage: View {
    let version: String

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            PreviewClock { phase in
                MaterialScene(material: .glass, phase: phase)
            }
                .frame(width: 300, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
            VStack(spacing: 4) {
                Text("Zenith")
                    .font(.largeTitle.weight(.bold))
                    .tracking(-0.5)
                Text("The top of your Mac, alive.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Text("Version \(version)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("Free and open source under the MIT licence.\nNo account, no telemetry, nothing leaves your Mac.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Link("github.com/Redfox-OSS/Zenith", destination: URL(string: "https://github.com/Redfox-OSS/Zenith")!)
                .font(.callout)
            Spacer(minLength: 0)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
