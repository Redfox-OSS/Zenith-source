import AppKit
import ServiceManagement
import IslandCore
import SwiftUI

/// Live state the Settings window shows but doesn't own (permission status lives in the app).
public struct PulseStatus {
    /// Phone sharing is on, but macOS keeps Zenith off the local network.
    public var shareBlocked: () -> Bool = { false }
    public var openNetworkSettings: () -> Void = {}
    public var hudActive: @MainActor () -> Bool
    public var requestAccessibility: @MainActor () -> Void
    public var waveformDenied: @MainActor () -> Bool
    /// Calendars to choose from (empty until access is granted).
    public var calendars: @MainActor () -> [CalendarChoice]
    public var calendarDenied: @MainActor () -> Bool
    /// Focus is on but Zenith can't read the Focus database yet (no Full Disk Access).
    public var focusNeedsAccess: @MainActor () -> Bool
    /// Weather: look up a typed city and keep it; returns its name, or nil if not found.
    public var lookUpCity: @MainActor (String) async -> String?
    /// Activity API: whether the socket is listening.
    public var apiRunning: @MainActor () -> Bool = { false }
    /// Claude Code hooks: installed?, install (nil = ok, else the error), remove.
    public var claudeHooksInstalled: @MainActor () -> Bool = { false }
    public var installClaudeHooks: @MainActor () -> String? = { nil }
    public var removeClaudeHooks: @MainActor () -> String? = { nil }
    /// Gradle build reporting (an init script in ~/.gradle/init.d): installed?, install, remove.
    public var gradleHooksInstalled: @MainActor () -> Bool = { false }
    public var installGradleHooks: @MainActor () -> String? = { nil }
    public var removeGradleHooks: @MainActor () -> String? = { nil }
    /// Spotify "Up next": connected?, sign in (nil = ok, else the error), sign out, and the redirect URI to register.
    public var spotifyConnected: @MainActor () -> Bool = { false }
    public var connectSpotify: @MainActor () async -> String? = { nil }
    public var disconnectSpotify: @MainActor () -> Void = {}
    public var spotifyRedirectURI = ""
    /// Where the `zenith` command-line tool was put (installed with the hooks).
    public var cliPath: @MainActor () -> String = { "" }
    /// Shows a sample activity, so you can see the API work.
    public var sendTestActivity: @MainActor () -> Void = {}

    public init(hudActive: @escaping @MainActor () -> Bool, requestAccessibility: @escaping @MainActor () -> Void,
                waveformDenied: @escaping @MainActor () -> Bool = { false },
                calendars: @escaping @MainActor () -> [CalendarChoice] = { [] },
                calendarDenied: @escaping @MainActor () -> Bool = { false },
                focusNeedsAccess: @escaping @MainActor () -> Bool = { false },
                lookUpCity: @escaping @MainActor (String) async -> String? = { _ in nil }) {
        self.lookUpCity = lookUpCity
        self.focusNeedsAccess = focusNeedsAccess
        self.hudActive = hudActive
        self.requestAccessibility = requestAccessibility
        self.waveformDenied = waveformDenied
        self.calendars = calendars
        self.calendarDenied = calendarDenied
    }
}

public struct CalendarChoice: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let color: ActivityTint

    public init(id: String, title: String, color: ActivityTint) {
        self.id = id
        self.title = title
        self.color = color
    }
}

struct HUDSettings: View {
    @Bindable var prefs: ZenithPreferences
    let status: PulseStatus?
    @State private var hudActive = true
    @State private var kind: LevelState.Kind = .volume
    @State private var previewBumps = 0
    @State private var previewValue = 0.62

    private var style: Binding<HUDStyle> {
        Binding(get: { prefs.hudStyle(for: kind) }, set: { prefs.setHUDStyle($0, for: kind) })
    }

    private var previewLevel: LevelState {
        LevelState(kind: kind, value: previewValue,
                   deviceName: kind == .volume ? "MacBook Pro Speakers" : (kind == .brightness ? "Built-in Retina Display" : nil),
                   decibels: kind == .volume ? -14 : nil, bump: previewValue >= 1 ? 1 : 0, bumpCount: previewBumps)
    }

    var body: some View {
        SettingsForm(page: .huds) {
            Section {
                FeatureToggle(symbol: "speaker.wave.2.fill", color: .indigo, isOn: $prefs.replaceSystemHUDs,
                              title: "Replace the volume and brightness pop-ups",
                              subtitle: "Volume, display and keyboard-light keys show their level in the island.")
                if prefs.replaceSystemHUDs, !hudActive {
                    PermissionWarning(text: "Needs Accessibility to see the volume keys. Until then, macOS shows its own pop-up.",
                                      buttonTitle: "Open Accessibility…") { status?.requestAccessibility() }
                }
            } footer: {
                Text("Hold ⌥⇧ for quarter steps. ⌥ alone still opens Sound or Displays settings.")
                    .foregroundStyle(.secondary)
            }

            Group {
                Section {
                    HUDPreview(level: previewLevel, style: prefs.hudStyle(for: kind))
                        .frame(height: 52)
                        .listRowInsets(EdgeInsets())
                        .contentShape(Rectangle())
                        .onTapGesture(perform: playBounce)
                        .accessibilityAction(named: "Play the bounce", playBounce)
                        .help("Click to play the bounce")
                    if prefs.hudStyle(for: kind).overshoot {
                        Text("Click the preview to see the bounce.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Toggle("Same style for every HUD", isOn: $prefs.linkHUDStyles)
                    Picker(prefs.linkHUDStyles ? "Preview" : "Editing", selection: $kind) {
                        Text("Volume").tag(LevelState.Kind.volume)
                        Text("Brightness").tag(LevelState.Kind.brightness)
                        Text("Keyboard").tag(LevelState.Kind.keyboard)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Style") {
                    Picker("Colour", selection: style.color) {
                        Text("White").tag(HUDStyle.Color.white)
                        Text("Accent").tag(HUDStyle.Color.accent)
                        Text("Coloured").tag(HUDStyle.Color.colored)
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: style.glow) {
                        Text("Glow")
                        if prefs.hudStyle(for: kind).color == .accent {
                            Text("Accent follows the album art while music plays.")
                        }
                    }
                    Toggle("Gradient", isOn: style.gradient)
                }

                Section {
                    Picker("Label", selection: style.label) {
                        Text("Name").tag(HUDStyle.Label.title)
                        Text("Device").tag(HUDStyle.Label.device)
                        Text("None").tag(HUDStyle.Label.none)
                    }
                    Picker("Value", selection: style.value) {
                        Text("None").tag(HUDStyle.Value.none)
                        Text("Percentage").tag(HUDStyle.Value.percent)
                        Text("Decibels").tag(HUDStyle.Value.decibels)
                    }
                    Toggle(isOn: style.overshoot) {
                        Text("Bounce at 0% and 100%")
                        Text("The bar stretches when you press past either end.")
                    }
                } header: {
                    Text("Content")
                } footer: {
                    Text("Device shows the output (speakers, AirPods) or display. Decibels applies to volume; brightness shows a percentage.")
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(!prefs.replaceSystemHUDs)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: prefs.replaceSystemHUDs) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                refresh()
            }
        }
        .onChange(of: prefs.hudStyle(for: kind).overshoot) { _, on in if on { playBounce() } }
    }

    /// Show the bounce where it really happens: at 100%, then back to the sample level.
    private func playBounce() {
        guard prefs.hudStyle(for: kind).overshoot else { return }
        previewValue = 1
        previewBumps += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.linear(duration: 0.08)) { previewValue = 0.62 }
        }
    }

    private func refresh() { hudActive = status?.hudActive() ?? true }
}

/// The HUD ears on a mock menu bar, at this Mac's real notch size and the real ear width,
/// scaled down to fit the card with menu bar showing on both sides.
struct HUDPreview: View {
    let level: LevelState
    let style: HUDStyle

    var body: some View {
        let real = NSScreen.screens.first.map { NotchGeometry.compute(for: ScreenMetrics(screen: $0)) }
        let notchSize = real.flatMap { $0.kind == .notch ? $0.rect.size : nil } ?? CGSize(width: 185, height: 32)
        let ear = HUDMetrics.earWidth(style: style, level: level)
        let notch = NotchGeometry(kind: .notch, rect: CGRect(origin: .zero, size: notchSize),
                                  screenFrame: CGRect(x: 0, y: 0, width: 1000, height: notchSize.height + 20))
        let spec = IslandLayout(notch: notch, peekStyle: .ears(width: ear)).spec(for: .peek)
        GeometryReader { geo in
            let scale = min(1, geo.size.width * 0.86 / max(1, spec.topWidth))
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(white: 0.30), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: notchSize.height * scale) // menu bar
                ZStack(alignment: .top) {
                    Canvas { ctx, size in
                        ctx.fill(Path(IslandPathBuilder.path(for: spec, centerX: size.width / 2)), with: .color(.black))
                    }
                    .frame(width: spec.topWidth + 4, height: spec.height + 2)
                    LevelEarsView(level: level, style: style, cameraWidth: notchSize.width)
                        .frame(width: spec.bodyWidth, height: notchSize.height)
                        .environment(\.colorScheme, .dark)
                        .foregroundStyle(.white)
                }
                .frame(width: spec.topWidth + 4)
                .scaleEffect(scale, anchor: .top)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top) // centred, overflow trimmed by the scale
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A static preview of the island in its compact state, drawn with the real path builder.
struct IslandPreview: View {
    let showBubbles: Bool

    var body: some View {
        let notch = NotchGeometry(kind: .notch, rect: CGRect(x: 0, y: 0, width: 120, height: 22),
                                  screenFrame: CGRect(x: 0, y: 0, width: 400, height: 100))
        let layout = IslandLayout(notch: notch)
        let spec = layout.spec(for: .compact)
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(white: 0.30), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                let cx = size.width / 2
                ctx.fill(Path(IslandPathBuilder.path(for: spec, centerX: cx)), with: .color(.black))
                if showBubbles {
                    let d = layout.bubbleDiameter
                    for i in 0..<2 {
                        let c = layout.bubbleCenter(index: i, centerX: cx)
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(.black))
                    }
                }
                let leftEar = CGPoint(x: cx - spec.bodyWidth / 2 + IslandLayout.compactEarWidth / 2, y: notch.height / 2)
                let rightEar = CGPoint(x: cx + spec.bodyWidth / 2 - IslandLayout.compactEarWidth / 2, y: notch.height / 2)
                if let wave = ctx.resolveSymbol(id: 0) { ctx.draw(wave, at: leftEar) }
                if let time = ctx.resolveSymbol(id: 1) { ctx.draw(time, at: rightEar) }
            } symbols: {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(IslandTokens.Color.accent).frame(width: 14, height: 14).tag(0)
                HStack(spacing: 1.5) {
                    ForEach([0.5, 0.9, 0.65, 0.35], id: \.self) { h in
                        Capsule().fill(IslandTokens.Color.accent).frame(width: 2, height: 11 * h)
                    }
                }
                .frame(height: 11)
                .tag(1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("Preview of the island playing music")
    }
}

/// Launch at login through `SMAppService` (no helper app). The state lives in macOS, not in our
/// preferences, so it's read back on appear, whenever Zenith comes forward, and after every change.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failed = false

    var body: some View {
        FeatureToggle(symbol: "power", color: .green, isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: set),
                      title: "Open at login",
                      subtitle: failed ? "macOS didn't accept the change. Move Zenith to the Applications folder, then try again." : nil)
        .accessibilityValue(status == .requiresApproval ? "Waiting for approval" : "")
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        if status == .requiresApproval {
            PermissionWarning(text: "Allow Zenith in Login Items so it can open when you log in.",
                              buttonTitle: "Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
        }
    }

    private func refresh() {
        status = SMAppService.mainApp.status
        failed = false
    }

    private func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            failed = false
        } catch {
            failed = true
        }
        status = SMAppService.mainApp.status
    }
}

/// An orange warning line with a button that fixes it (permissions, approvals).
struct PermissionWarning: View {
    let text: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(buttonTitle, action: action)
        }
    }
}


/// City for the weather: typed, looked up on Return, and shown as the place it resolved to.
struct WeatherCityField: View {
    @Bindable var prefs: ZenithPreferences
    let lookUp: (@MainActor (String) async -> String?)?
    @State private var text = ""
    @State private var searching = false
    @State private var notFound = false

    var body: some View {
        LabeledContent("City") {
            HStack(spacing: 8) {
                if searching { ProgressView().controlSize(.small) }
                TextField("City", text: $text, prompt: Text("e.g. Kolkata"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 200)
                    .onSubmit(search)
            }
        }
        .onAppear { text = prefs.weatherPlace.components(separatedBy: ",").first ?? "" }
        if notFound {
            Text("Couldn't find \u{201C}\(text)\u{201D}. Try the city's English name, or check you're online.")
                .font(.callout)
                .foregroundStyle(.red)
        } else if !prefs.weatherPlace.isEmpty {
            Label(prefs.weatherPlace, systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.multicolor)
        } else if prefs.weatherEnabled, prefs.weatherPlace.isEmpty {
            Text("Type your city and press Return.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func search() {
        guard let lookUp, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        searching = true
        notFound = false
        Task { @MainActor in
            let name = await lookUp(text)
            searching = false
            if name == nil { notFound = true }
        }
    }
}

/// Accent colour: follow macOS, one of the system hues, or any colour from the colour panel.
/// Whatever is picked is lifted to 4.5:1 on black (`ActivityTint.readableOnBlack`), so the swatch
/// shows the colour as the island will actually draw it.
struct AccentPicker: View {
    @Bindable var prefs: ZenithPreferences

    static let presets: [(name: String, hex: String)] = [
        ("Blue", "#0A84FF"), ("Purple", "#BF5AF2"), ("Pink", "#FF375F"), ("Red", "#FF453A"),
        ("Orange", "#FF9F0A"), ("Yellow", "#FFD60A"), ("Green", "#30D158"), ("Mint", "#66D4CF"), ("Graphite", "#98989D"),
    ]

    /// Any colour: a swatch like the others that opens the macOS colour panel.
    private var customSwatch: some View {
        let custom = isPreset || prefs.accentHex.isEmpty ? nil : ActivityTint(hex: prefs.accentHex)?.readableOnBlack
        return Button { ColorPanelBridge.shared.open(current: ActivityTint(hex: prefs.accentHex)) { prefs.accentHex = $0.hex } } label: {
            Group {
                if let custom {
                    Circle().fill(Color(.sRGB, red: custom.red, green: custom.green, blue: custom.blue))
                } else {
                    Circle().fill(Color.primary.opacity(0.12))
                        .overlay(Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary))
                }
            }
            .frame(width: 16, height: 16)
            .padding(4)
            .overlay { if custom != nil { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Any colour…")
        .accessibilityLabel("Custom colour")
        .accessibilityAddTraits(custom != nil ? .isSelected : [])
    }

    private var isPreset: Bool { Self.presets.contains { $0.hex == prefs.accentHex } }

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                swatch(nil, name: "Follow macOS")
                ForEach(Self.presets, id: \.hex) { p in swatch(p.hex, name: p.name) }
                customSwatch
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Accent colour")
        } label: {
            Text("Accent colour")
            Text(prefs.accentHex.isEmpty ? "Follows macOS."
                 : (ActivityTint(hex: prefs.accentHex).map { $0.contrastOnBlack < 4.5 } ?? false) ? "Lightened a little so it reads on black."
                 : "Bars, glyphs and HUDs without their own colour.")
        }
    }

    private func swatch(_ hex: String?, name: String) -> some View {
        let selected = (hex ?? "") == prefs.accentHex
        return Button { prefs.accentHex = hex ?? "" } label: {
            Group {
                if let hex, let t = ActivityTint(hex: hex)?.readableOnBlack {
                    Circle().fill(Color(.sRGB, red: t.red, green: t.green, blue: t.blue))
                } else {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center))
                }
            }
            .frame(width: 16, height: 16)
            .overlay { Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5) }
            .padding(4)
            .overlay { if selected { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Opens the shared colour panel and reports picks (SwiftUI's ColorPicker draws a large well).
@MainActor
final class ColorPanelBridge: NSObject {
    static let shared = ColorPanelBridge()
    private var onPick: ((ActivityTint) -> Void)?

    func open(current: ActivityTint?, onPick: @escaping (ActivityTint) -> Void) {
        self.onPick = onPick
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        if let c = current { panel.color = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1) }
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        guard let c = sender.color.usingColorSpace(.sRGB) else { return }
        onPick?(ActivityTint(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent))
    }
}

public extension Notification.Name {
    /// Something Settings shows changed outside it.
    static let zenithStatusChanged = Notification.Name("ZenithStatusChanged")
}
