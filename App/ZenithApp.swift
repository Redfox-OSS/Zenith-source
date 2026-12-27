import AppKit
import IslandCore
import IslandRender
import IslandUI
import Providers
import SwiftUI

/// Zenith is an agent app (`LSUIElement`): no Dock icon, no main menu, never activates itself
/// except to show its Settings window.
@main
@MainActor
enum ZenithMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let coordinator = IslandCoordinator()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private let welcome = WelcomeController()
    private lazy var demo = DemoActivities(coordinator: coordinator)
    private lazy var pulse = PulseController(coordinator: coordinator, prefs: coordinator.preferences)
    #if DEBUG
    private var overlay: DebugOverlay?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        // One island at a time. A copy just opened from the disk image replaces the running one
        // (the person is installing or updating); any other second launch steps aside.
        if !Installer.otherInstances.isEmpty {
            if Installer.shouldOfferMove {
                Task { await Installer.quitOtherInstances() }
            } else {
                Installer.otherInstances.first?.activate()
                NSApp.terminate(nil)
                return
            }
        }
        coordinator.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        coordinator.onOpenSettings = { [weak self] in self?.showSettings() }
        coordinator.onActivityAction = { [weak self] id in self?.pulse.performAction(for: id) }
        coordinator.onActivityDismiss = { [weak self] id in self?.pulse.dismissActivity(id) }
        coordinator.onStateChange = { [weak self] state in
            if state == .expanded { self?.pulse.panelOpened() }
        }
        coordinator.start()
        pulse.openUtilitiesSettings = { [weak self] in
            SettingsRouter.shared.requested = "utilities"
            self?.showSettings()
        }
        if !defaults.bool(forKey: "ZenithNoProviders") { pulse.start() } // isolates the bare surface in measurements
        coordinator.setShowsOutline(defaults.bool(forKey: "ZenithOutline"))
        coordinator.setAllowsCapture(defaults.bool(forKey: "ZenithAllowCapture"))
        installStatusItem()
        observeMenuBarIcon()
        NSApp.servicesProvider = self
        Task.detached(priority: .utility) {
            ClaudeHooks.refreshScriptsIfInstalled()
            GradleHooks.refreshIfInstalled()
        }
        welcome.accessibilityGranted = { AXIsProcessTrusted() }
        welcome.requestAccessibility = { [pulse] in pulse.requestAccessibility() }
        welcome.onAccessibilityGranted = { [coordinator] in coordinator.preferences.replaceSystemHUDs = true }
        welcome.onFinish = { [coordinator] in
            // The island answers from the notch the window just flew into.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                coordinator.peek(Activity(id: "welcome", priority: .hud, title: "Zenith", subtitle: "Ready",
                                          symbol: "sparkles", tint: .orange), duration: .milliseconds(2600))
            }
        }
        if defaults.bool(forKey: "ZenithMoved"), defaults.bool(forKey: WelcomeController.shownKey) {
            // An update moved into place: confirm it, since no welcome follows.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                coordinator.peek(Activity(id: "welcome.moved", priority: .hud, title: "Zenith", subtitle: "Moved to Applications",
                                          symbol: "checkmark.circle.fill", tint: .green), duration: .milliseconds(2600))
            }
        }
        welcome.showIfNeeded()
        #if DEBUG
        overlay = DebugOverlay(coordinator: coordinator)
        if defaults.bool(forKey: "ZenithDebugOverlay") { overlay?.toggle() }
        if defaults.bool(forKey: "ZenithOpenSettings") { showSettings() }
        // Screenshot helpers: `-ZenithPreviewLevel 0.62` shows a volume HUD, `-ZenithPreviewExpanded YES` opens the panel.
        if let v = defaults.object(forKey: "ZenithPreviewLevel") as? String, let value = Double(v) {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                self.coordinator.showLevel(Activity(id: "hud.level", priority: .hud, title: "Volume", subtitle: "\(Int(value * 100))%",
                                                    symbol: LevelState(kind: .volume, value: value).symbol, progress: value,
                                                    level: LevelState(kind: .volume, value: value)))
            }
        }
        // `-ZenithPreviewCalendar YES`: sample events (no Calendar access needed) for screenshots.
        if defaults.bool(forKey: "ZenithPreviewCalendar") {
            let now = Date()
            let cal = Calendar.current
            func at(_ dayOffset: Int, _ minutes: Double) -> Date {
                cal.date(byAdding: .day, value: dayOffset, to: now)!.addingTimeInterval(minutes * 60)
            }
            let blue = ActivityTint(red: 0.25, green: 0.62, blue: 1.0), green = ActivityTint(red: 0.2, green: 0.84, blue: 0.29)
            let review = CalendarEvent(id: "a", title: "Design review", start: at(0, 8), end: at(0, 38), color: blue,
                                       location: "Room 4", meetingURL: URL(string: "https://meet.google.com/abc-defg-hij"))
            let events = [review,
                          CalendarEvent(id: "b", title: "Gym", start: at(0, 180), end: at(0, 240), color: green),
                          CalendarEvent(id: "c", title: "1:1 with Anna", start: at(2, 60), end: at(2, 90), color: blue),
                          CalendarEvent(id: "d", title: "Dentist", start: at(-3, 0), end: at(-3, 30), color: green)]
            coordinator.setCalendar(.events(CalendarSnapshot.group(events + (defaults.bool(forKey: "ZenithPreviewCalendarBusy")
                ? [CalendarEvent(id: "e", title: "Standup", start: at(0, 30), end: at(0, 45), color: green),
                   CalendarEvent(id: "f", title: "Lunch with the team", start: at(0, 120), end: at(0, 180), color: blue)] : []), month: now)))
            if defaults.bool(forKey: "ZenithPreviewCalendarActivity") {
                coordinator.upsert(Activity(id: "calendar.next", priority: .timerEnding, title: review.title,
                                            subtitle: "\(review.start.formatted(date: .omitted, time: .shortened)) · Room 4",
                                            symbol: "video.fill", trailingText: "8m", tint: blue, calendarEvent: review))
            }
        }
        if defaults.bool(forKey: "ZenithPreviewLift") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                self.coordinator.setHoverLiftForTesting(true)
            }
        }
        // `-ZenithPreviewPeek airpods|focus|charging|lowpower|keepawake|link|longname`: one alert, for screenshots.
        if let kind = defaults.string(forKey: "ZenithPreviewPeek") {
            let pink = ActivityTint(red: 1.0, green: 0.42, blue: 0.55)
            let a: Activity = switch kind {
            case "focus": Activity(id: "p", priority: .hud, title: "Work", subtitle: "Focus", symbol: "headphones", trailingText: "On", tint: pink)
            case "charging": Activity(id: "p", priority: .hud, title: "Charging", subtitle: "82%", symbol: "battery.100percent.bolt", progress: 0.82, tint: .green)
            case "lowpower": Activity(id: "p", priority: .hud, title: "Low Power Mode", symbol: "leaf.fill", trailingText: "On", tint: .yellow)
            case "keepawake": Activity(id: "p", priority: .hud, title: "Keep Awake", symbol: "cup.and.saucer.fill", trailingText: "Ended", tint: .orange)
            case "link": Activity(id: "p", priority: .hud, title: "Song link", subtitle: "Copied", symbol: "link")
            case "oppo": Activity(id: DeviceArt.idPrefix + "p", priority: .hud, title: "OPPO Enco Air5 Pro", subtitle: "Connected", symbol: DeviceArt.symbol(name: "OPPO Enco Air5 Pro"), tint: .green)
            case "wired": Activity(id: DeviceArt.idPrefix + "p", priority: .hud, title: "Earphones", subtitle: "Connected", symbol: DeviceArt.symbol(.wiredEarphones), tint: .green)
            case "longname": Activity(id: "p", priority: .hud, title: "Debayan's AirPods Pro Max", subtitle: "Disconnected", symbol: "airpodsmax")
            default: Activity(id: "p", priority: .hud, title: "AirPods Pro", subtitle: "82%", symbol: "airpodspro", progress: 0.82, tint: .green)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                self.coordinator.peek(a, duration: .seconds(10))
            }
        }
        if let to = defaults.string(forKey: "ZenithDropProbe") {
            Task { @MainActor in try? await Task.sleep(for: .seconds(2.5)); await self.coordinator.probeDropForTesting(to: to); NSApp.terminate(nil) }
        }
        // `-ZenithPicture <path>`: after 4 s the island draws itself to a file and the app quits.
        if let to = defaults.string(forKey: "ZenithPicture") {
            Task { @MainActor in try? await Task.sleep(for: .seconds(4)); self.coordinator.drawForTesting(to: to); NSApp.terminate(nil) }
        }
        // `-ZenithPreviewShare scan|waiting|sending|sent|offer|receiving|received|failed` (with `-ZenithPreviewShareFile <path>`).
        if let s = defaults.string(forKey: "ZenithPreviewShare") {
            let file = defaults.string(forKey: "ZenithPreviewShareFile").map { URL(fileURLWithPath: $0) }
            Task { @MainActor in try? await Task.sleep(for: .seconds(1)); self.pulse.previewShare(s, file: file) }
        }
        if let s = defaults.string(forKey: "ZenithShareSend") {
            Task { @MainActor in try? await Task.sleep(for: .seconds(1)); self.pulse.sendToPhone(s.split(separator: "|").map { URL(fileURLWithPath: String($0)) }) }
        }
        if defaults.bool(forKey: "ZenithFocusProbe") { FocusProbe.shared.start() }
        if let m = defaults.string(forKey: "ZenithTimer"), let minutes = Int(m) { pulse.startTimer(minutes: minutes) }
        if defaults.bool(forKey: "ZenithPomodoro") { pulse.startPomodoro() }
        if let m = defaults.string(forKey: "ZenithKeepAwake"), let minutes = Int(m) {
            pulse.startKeepAwake(minutes: minutes)
        }
        // `-ZenithPreviewTray none|approaching|targeted` (with `-ZenithPreviewTrayFiles "a:b"` to fill it).
        if let mode = defaults.string(forKey: "ZenithPreviewTray") {
            if let paths = defaults.string(forKey: "ZenithPreviewTrayFiles") {
                FileShelf.shared.add(paths.split(separator: ":").map { URL(fileURLWithPath: String($0)) })
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                self.coordinator.showTrayForTesting(mode == "targeted" ? .targeted : mode == "approaching" ? .approaching : .none)
            }
        }
        if defaults.bool(forKey: "ZenithPreviewExpanded") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                self.coordinator.toggleFromKeyboard()
                // `-ZenithPreviewFlip N`: flip N pages forward after opening.
                for _ in 0..<defaults.integer(forKey: "ZenithPreviewFlip") {
                    try? await Task.sleep(for: .milliseconds(700))
                    self.coordinator.flipPageForTesting(forward: true)
                }
            }
        }
        #endif

        if defaults.bool(forKey: "ZenithDemo") {
            demo.startAll()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1500))
                self.demo.peekAirPods()
            }
        }

        // Measurement driver: `-ZenithBenchmarkCycles N -ZenithBenchmarkIntervalMs MS [-ZenithBenchmarkQuit YES]`.
        let cycles = defaults.integer(forKey: "ZenithBenchmarkCycles")
        if cycles > 0 {
            let ms = max(defaults.integer(forKey: "ZenithBenchmarkIntervalMs"), 50)
            let delay = defaults.integer(forKey: "ZenithBenchmarkDelayMs")
            let quit = defaults.bool(forKey: "ZenithBenchmarkQuit")
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(delay))
                let seq = defaults.string(forKey: "ZenithBenchmarkSequence")?.split(separator: ",").map(String.init)
                self.coordinator.runBenchmark(cycles: cycles, interval: .milliseconds(ms), sequence: seq) {
                    if quit { NSApp.terminate(nil) }
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pulse.stopAll() // the helper also exits on its own when its stdin closes
    }

    /// The Share menu extension put files on its own pasteboard and says so with `zenith://send`. The link carries
    /// nothing, so a web page opening it can't pick files; the pasteboard is emptied once read.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == "zenith" && $0.host() == "send" }) else { return }
        let pb = NSPasteboard(name: NSPasteboard.Name("dev.debz.zenith.share"))
        let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        pb.clearContents()
        sendToPhone(files)
    }

    /// "Send with Zenith" in Finder's right-click menu (a macOS service).
    @objc func sendFiles(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        sendToPhone(pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
    }

    /// With phone sharing off, shows where to turn it on.
    private func sendToPhone(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard coordinator.preferences.phoneSharing else {
            SettingsRouter.shared.requested = "phone"
            return showSettings()
        }
        pulse.sendToPhone(files)
    }

    /// Opening Zenith again (Finder, Spotlight, Launchpad) shows Settings: the way back in when the
    /// menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    // MARK: - Menu bar extra

    private func observeMenuBarIcon() {
        withObservationTracking {
            statusItem?.isVisible = coordinator.preferences.showMenuBarIcon
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeMenuBarIcon() }
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let symbol = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "Zenith")
            ?? NSImage(systemSymbolName: "circle.tophalf.filled", accessibilityDescription: "Zenith")
        symbol?.isTemplate = true
        item.button?.image = symbol
        item.button?.setAccessibilityLabel("Zenith")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// Rebuilt on open so checkmarks are always current (no observation needed).
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for i in makeMenu().items {
            i.menu?.removeItem(i)
            menu.addItem(i)
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let prefs = coordinator.preferences
        let media = pulse.mediaMenuItems()
        if !media.isEmpty {
            media.forEach(menu.addItem)
            menu.addItem(.separator())
        }
        menu.addItem(ClosureMenuItem("Toggle Island", key: " ", modifiers: [.control, .option]) { [weak self] in
            self?.coordinator.toggleFromKeyboard()
        })
        if coordinator.hiddenUntil != nil {
            menu.addItem(ClosureMenuItem("Show Island Again") { [weak self] in self?.coordinator.unhide() })
        } else {
            menu.addItem(ClosureMenuItem("Hide for 1 Hour") { [weak self] in self?.coordinator.hide(for: .seconds(3600)) })
        }
        if pulse.hudNeedsAccessibility {
            menu.addItem(ClosureMenuItem("Allow Accessibility for Volume & Brightness…") { [weak self] in
                self?.pulse.requestAccessibility()
            })
        }
        if prefs.phoneSharing {
            menu.addItem(ClosureMenuItem("Send Files to a Phone…") { [weak self] in self?.pulse.chooseFilesToSend() })
        }
        menu.addItem(pulse.keepAwakeMenuItem())
        pulse.timerMenuItems().forEach(menu.addItem)
        menu.addItem(.separator())
        let pause = ClosureMenuItem("Pause Live Activities") { prefs.isPaused.toggle() }
        pause.state = prefs.isPaused ? .on : .off
        menu.addItem(pause)

        let demoMenu = NSMenu()
        demoMenu.addItem(ClosureMenuItem("Start Sample Activities") { [weak self] in self?.demo.startAll() })
        demoMenu.addItem(ClosureMenuItem("Show a Peek: AirPods") { [weak self] in self?.demo.peekAirPods() })
        demoMenu.addItem(ClosureMenuItem("Show a Peek: Volume") { [weak self] in self?.demo.peekVolume() })
        demoMenu.addItem(ClosureMenuItem("Raise a Critical Alert") { [weak self] in self?.demo.criticalAlert() })
        demoMenu.addItem(.separator())
        demoMenu.addItem(ClosureMenuItem("End All Sample Activities") { [weak self] in self?.demo.endAll() })
        let demoItem = NSMenuItem(title: "Preview Activities", action: nil, keyEquivalent: "")
        demoItem.submenu = demoMenu
        menu.addItem(demoItem)

        #if DEBUG
        let dev = NSMenu()
        let outline = ClosureMenuItem("Show Outline") { [weak self] in
            guard let self else { return }
            self.coordinator.setShowsOutline(!self.coordinator.showsOutline)
        }
        outline.state = coordinator.showsOutline ? .on : .off
        dev.addItem(outline)
        let capture = ClosureMenuItem("Allow Screen Capture") { [weak self] in
            guard let self else { return }
            self.coordinator.setAllowsCapture(!self.coordinator.allowsScreenCapture)
        }
        capture.state = coordinator.allowsScreenCapture ? .on : .off
        dev.addItem(capture)
        dev.addItem(ClosureMenuItem("Debug Overlay", key: "p", modifiers: [.control, .option, .command]) { [weak self] in
            self?.overlay?.toggle()
        })
        let devItem = NSMenuItem(title: "Developer", action: nil, keyEquivalent: "")
        devItem.submenu = dev
        menu.addItem(devItem)
        #endif

        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Settings…", key: ",", modifiers: [.command]) { [weak self] in self?.showSettings() })
        menu.addItem(ClosureMenuItem("Quit Zenith", key: "q", modifiers: [.command]) { NSApp.terminate(nil) })
        return menu
    }

    // MARK: - Settings

    private func showSettings() {
        if settingsWindow == nil {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
            let pulse = self.pulse
            var status = PulseStatus(
                hudActive: { !pulse.hudNeedsAccessibility },
                requestAccessibility: { pulse.requestAccessibility() },
                waveformDenied: { pulse.waveformDenied },
                calendars: { pulse.calendarChoices() },
                calendarDenied: { pulse.calendarDenied },
                focusNeedsAccess: { pulse.retryPermissions(); return pulse.focusNeedsAccess },
                lookUpCity: { await pulse.setWeatherCity($0) }
            )
            status.apiRunning = { pulse.apiRunning }
            status.shareBlocked = { pulse.shareBlocked }
            status.openNetworkSettings = { ShareProvider.openNetworkSettings() }
            status.claudeHooksInstalled = { ClaudeHooks.isInstalled }
            status.installClaudeHooks = {
                do { try ClaudeHooks.install(); return nil } catch { return error.localizedDescription }
            }
            status.removeClaudeHooks = {
                do { try ClaudeHooks.uninstall(); return nil } catch { return error.localizedDescription }
            }
            status.gradleHooksInstalled = { GradleHooks.isInstalled }
            status.installGradleHooks = {
                do { try GradleHooks.install(); return nil } catch { return error.localizedDescription }
            }
            status.removeGradleHooks = {
                do { try GradleHooks.uninstall(); return nil } catch { return error.localizedDescription }
            }
            status.cliPath = { FileManager.default.fileExists(atPath: ClaudeHooks.cliURL.path) ? ClaudeHooks.cliURL.path : "" }
            status.sendTestActivity = { pulse.sendTestActivity() }
            status.spotifyConnected = { pulse.spotifyConnected }
            status.connectSpotify = { await pulse.connectSpotify() }
            status.disconnectSpotify = { pulse.disconnectSpotify() }
            status.spotifyRedirectURI = SpotifyAuthRules.redirectURI
            let controller = NSHostingController(rootView: SettingsView(prefs: coordinator.preferences, version: version, pulse: status))
            controller.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: controller)
            window.title = "Zenith Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            // Frosted all the way through (SettingsView draws the material).
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

/// NSMenuItem that runs a closure (keeps menus free of @objc selector plumbing).
@MainActor
final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = [], handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
