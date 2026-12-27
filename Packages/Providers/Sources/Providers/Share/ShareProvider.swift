import AppKit
import IslandCore
import Network
import os
import QuickLookThumbnailing
import QuickShareCore
import SystemConfiguration

/// Files to and from Android phones over Wi-Fi, with Google's Quick Share protocol (ADR 0019).
///
/// Cost: while phones can find this Mac, one listening socket and an mDNS record that macOS's own responder
/// answers for; nothing wakes until a phone connects. Searching for phones runs only while a code is on show.
/// With the feature off nothing here exists.
@MainActor
public final class ShareProvider {
    public static let activityID = "share"

    /// Opens the island on the card; closes it if the pointer is elsewhere; is the pointer on it?
    public var present: () -> Void = {}
    public var settle: () -> Void = {}
    public var isPointerOnCard: () -> Bool = { false }
    /// Where received files go, and what happens to them there.
    public var folder: () -> URL = { .downloadsDirectory }
    public var received: ([URL]) -> Void = { _ in }
    /// macOS keeps Zenith off the local network (shown in Settings). nil until something was tried.
    public private(set) var networkBlocked: Bool?
    public var onNetworkChange: () -> Void = {}

    private weak var sink: ActivitySink?
    private let log = Logger(subsystem: "dev.debz.zenith", category: "share")
    private let advertiser = Advertiser()
    private var paths: NWPathMonitor?, path = "", wakeObserver: NSObjectProtocol?
    private var running = false, visible = false

    private var state: ShareState? { didSet { show() } }
    /// An unscanned code steps aside for an incoming file and comes back after it.
    private var parked: ShareState?
    // Sending
    private var key: QRKey?, files: [URL] = [], temporary: [URL] = [], discovery: Discovery?, sender: Sender?
    private var scanned: (endpoint: NWEndpoint, name: String?)?
    private var named: [String: NWEndpoint] = [:], looking: Task<Void, Never>?, tidying: Task<Void, Never>?
    // Receiving
    private var connections: [ObjectIdentifier: Receiver] = [:], queue: [(receiver: Receiver, offer: Offer)] = [], receiver: Receiver?
    private var began = Date(), miniStep = -1, mini: ActivityImage?, closing: Task<Void, Never>?

    public init(sink: ActivitySink) {
        self.sink = sink
        Receiver.agentName = "Zenith"
    }

    // MARK: - On and off

    public func start() {
        guard !running else { return }
        running = true
        advertiser.log = { [log] m in log.info("\(m, privacy: .public)") }
        advertiser.connection = { [weak self] r in Self.main { self?.incoming(r) } }
        advertiser.ready = { [weak self] _ in Self.main { self?.checkNetwork() } }
        advertiser.problem = { [weak self] f in Self.main { if f == .networkBlocked { self?.setBlocked(true) } } }
        // The announcement goes stale after sleep and on another network.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.advertiser.restart() }
        }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] p in
            let now = p.availableInterfaces.map(\.name).joined() + p.gateways.map { "\($0)" }.joined()
            Self.main {
                guard let self else { return }
                if !self.path.isEmpty, self.path != now { self.advertiser.restart() }
                self.path = now
            }
        }
        m.start(queue: .global(qos: .utility))
        paths = m
        updateVisibility()
    }

    public func stop() {
        guard running else { return }
        running = false
        advertiser.stop()
        paths?.cancel(); paths = nil; path = ""
        if let w = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(w) }
        wakeObserver = nil
        stopSending(); parked = nil
        connections.values.forEach { $0.cancel() }
        connections = [:]; queue = []; receiver = nil
        networkBlocked = nil
        finish()
    }

    public func setVisible(_ on: Bool) { visible = on; if running { updateVisibility() } }
    private func updateVisibility() { if visible { advertiser.start(name: Self.macName) } else { advertiser.stop(); checkNetwork() } }

    static var macName: String {
        #if DEBUG
        if let n = UserDefaults.standard.string(forKey: "ZenithShareName") { return n }
        #endif
        return (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
    }

    /// Looks around once. macOS has no way to ask whether the local network is allowed; a search says so.
    private func checkNetwork() {
        guard discovery == nil else { return }
        let d = Discovery(); discovery = d
        let id = advertiser.id
        d.start({ [weak self] l in Self.main { if l.contains(where: { $0.service == id }) { self?.setBlocked(false) } } },
                problem: { [weak self] f in Self.main { if f == .networkBlocked { self?.setBlocked(true) } } })
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, self.discovery === d, self.key == nil else { return }
            d.stop(); self.discovery = nil
        }
    }
    private func setBlocked(_ b: Bool) { guard networkBlocked != b else { return }; networkBlocked = b; onNetworkChange() }

    // MARK: - Showing

    private static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    private func show() {
        guard let s = state else { return }
        var a = Activity(id: Self.activityID, priority: .call, title: "", symbol: "smartphone")
        let who = s.device ?? "phone"
        a.title = switch s.phase {
        case .choose, .scan: "Scan to send \(s.title)"
        case .waiting: "Waiting for \(who)"
        case .sending: "Sending to \(who)"
        case .sent: "Sent to \(who)"
        case .offer: "\(s.device ?? "A phone") wants to send \(s.title)"
        case .receiving: "Receiving from \(who)"
        case .received: "Received from \(who)"
        case .failed: s.headline ?? "Not sent"
        }
        a.trailingText = switch s.phase {
        case .sending, .receiving: "\(Int(s.progress * 100))%"
        case .choose: "Send"
        case .scan: "Scan"
        case .waiting, .offer: s.pin
        case .sent: "Sent"
        case .received: "Saved"
        case .failed: "Failed"
        }
        // The ear's little grid, redrawn every few percent.
        let step = Int(s.progress * 25) + 100 * Self.order(s.phase)
        if step != miniStep || mini == nil {
            miniStep = step
            let base: ShareArt.Base = s.isOpenEnded ? .code : s.phase == .failed ? .stopped : [.waiting, .sending].contains(s.phase) ? .connected : .blank
            let whole = s.phase == .sent || s.phase == .received
            mini = ShareArt.mini(s.grid, base: base, picture: s.phase == .receiving ? nil : s.picture?.image, progress: whole ? 1 : s.progress).map { ActivityImage(id: "share.\(step)", image: $0) }
        }
        a.artwork = s.phase == .offer ? nil : mini
        a.share = s
        sink?.upsert(a)
    }
    private static func order(_ p: ShareState.Phase) -> Int { switch p { case .choose: 0; case .scan: 1; case .waiting: 2; case .sending: 3; case .sent: 4; case .offer: 5; case .receiving: 6; case .received: 7; case .failed: 8 } }

    private func change(_ f: (inout ShareState) -> Void) { guard var s = state else { return }; f(&s); if s != state { state = s } }

    /// Takes the card away after `seconds`, once the pointer isn't on it.
    private func close(after seconds: Double) {
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            while let self, !Task.isCancelled, self.isPointerOnCard() { try? await Task.sleep(for: .seconds(1)) }
            guard let self, !Task.isCancelled else { return }
            self.settle()
            try? await Task.sleep(for: .milliseconds(380)) // the island closes on the card, not on what's behind it
            guard !Task.isCancelled else { return }
            self.finish()
        }
    }

    private func finish() {
        closing?.cancel(); closing = nil
        state = nil; miniStep = -1; mini = nil
        if let p = parked, key != nil {
            parked = nil
            if !nextOffer() { state = p; present(); sendIfScanned() }
            else { parked = p }
            return
        }
        sink?.end(Self.activityID)
        // A transfer leaves emptied buffers behind; give them back once the island has closed and gone quiet.
        if !nextOffer() {
            tidying?.cancel()
            tidying = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { malloc_zone_pressure_relief(nil, 0) } }
        }
    }

    public func perform(_ a: ShareAction) {
        guard let s = state else { return }
        switch a {
        case .cancel:
            if receiver != nil { let r = receiver; receiver = nil; r?.cancel() } else { stopSending() }
            closeNow()
        case .close: stopSending(); closeNow()
        case .accept: accept()
        case .decline: let r = receiver; receiver = nil; r?.decline(); closeNow()
        case .again: post()
        case .send(let id): send(toTarget: id)
        case .showCode: change { $0.phase = .scan }; sendIfScanned()
        case .refresh: if s.isOpenEnded, sender == nil, let key { search(key) }
        case .showTargets: change { $0.phase = .choose }
        case .reveal: NSWorkspace.shared.activateFileViewerSelecting(s.files); closeNow()
        case .openNetworkSettings: Self.openNetworkSettings(); stopSending(); closeNow()
        }
    }
    public static func openNetworkSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { NSWorkspace.shared.open(u) }
    }
    private func closeNow() { finish() }

    // MARK: - Sending

    public var canSend: Bool { running && state == nil }

    public func send(_ urls: [URL]) {
        guard canSend, !urls.isEmpty else { NSSound.beep(); return }
        stopSending()
        Task { [weak self] in
            do {
                let (ready, temp) = try await Task.detached { try Self.prepare(urls) }.value
                guard let self, self.canSend else { return temp.forEach { try? FileManager.default.removeItem(at: $0) } }
                self.files = ready; self.temporary = temp
                self.post()
                if let first = ready.first, let p = await Self.picture(first) { if self.files == ready { self.change { $0.picture = p }; self.parked?.picture = p } }
            } catch {
                guard let self, self.canSend else { return }
                self.log.error("can't read a file: \(error.localizedDescription, privacy: .public)")
                var s = ShareState(phase: .failed, grid: .blank)
                s.headline = "This file can’t be read"; s.detail = "Check that it still exists and that you can open it."
                self.state = s; self.present(); self.close(after: 10)
            }
        }
    }

    /// Phones can't take a folder, so folders go as zip archives.
    private nonisolated static func prepare(_ urls: [URL]) throws -> ([URL], [URL]) {
        var out: [URL] = [], temp: [URL] = []
        for u in urls {
            guard try u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                try FileHandle(forReadingFrom: u).close() // fails now, not halfway
                out.append(u); continue
            }
            var outer: NSError?, inner: Error?
            NSFileCoordinator().coordinate(readingItemAt: u, options: .forUploading, error: &outer) { zip in
                do {
                    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
                    let to = d.appendingPathComponent(u.lastPathComponent + ".zip")
                    try FileManager.default.copyItem(at: zip, to: to)
                    out.append(to); temp.append(d)
                } catch { inner = error }
            }
            if let e = outer ?? inner { throw e }
        }
        return (out, temp)
    }

    /// How long a search is shown as going on. Phones can take several seconds to announce themselves.
    static let lookFor: Duration = .seconds(20)

    /// Opens the card on the phones that announce their name. The code is a button there, never automatic.
    private func post() {
        closing?.cancel()
        sender = nil; discovery?.stop()
        let k = QRKey(); key = k; scanned = nil; named = [:]
        var s = ShareState(phase: .choose, grid: ShareGrid(modules: QRCode.modules(k.url) ?? []))
        let total = files.reduce(Int64(0)) { $0 + Int64((try? $1.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        s.title = files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"; s.size = Self.bytes(total); s.picture = state?.picture
        state = s
        present()
        search(k)
        #if DEBUG
        // Tests: pick a pretend phone by its exact name and nothing else, or go straight to the code.
        if let pick = UserDefaults.standard.string(forKey: "ZenithSharePick") {
            looking?.cancel()
            Task { for _ in 0..<100 { try? await Task.sleep(for: .milliseconds(200)); if let t = self.state?.targets.first(where: { $0.name == pick }) { return self.perform(.send(to: t.id)) } } }
        } else if UserDefaults.standard.bool(forKey: "ZenithShareTest") { perform(.showCode) }
        if UserDefaults.standard.bool(forKey: "ZenithShareTest") { try? k.url.write(toFile: "/tmp/zenith-share-qr.txt", atomically: true, encoding: .utf8) }
        #endif
    }

    /// Asks the network afresh and listens for as long as the card is up.
    private func search(_ k: QRKey) {
        discovery?.stop()
        named = [:]
        change { $0.targets = []; $0.searching = true }
        let d = Discovery(); discovery = d
        d.start({ [weak self] list in
            Self.main {
                guard let self, self.key?.data == k.data, self.discovery === d else { return }
                self.setBlocked(false)
                self.scanned = list.lazy.compactMap { x in x.info.qr.map(k.match).flatMap { $0.matched ? (x.endpoint, $0.hiddenName ?? x.info.name) : nil } }.first
                self.sendIfScanned()
                self.found(list)
            }
        }, problem: { [weak self] f in Self.main { if f == .networkBlocked, self?.key?.data == k.data { self?.setBlocked(true); self?.failSending(f) } } })
        looking?.cancel()
        looking = Task { [weak self] in
            try? await Task.sleep(for: Self.lookFor)
            guard let self, !Task.isCancelled else { return }
            self.change { $0.searching = false }
        }
    }

    /// Devices with a name to pick from. One that hides its name is never listed: it could be anyone's.
    private func found(_ list: [(endpoint: NWEndpoint, service: String, info: EndpointInfo)]) {
        var t: [ShareState.Target] = []
        named = [:]
        for x in list where x.service != advertiser.id {
            guard let n = x.info.name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty, x.info.type != 0 else { continue }
            named[x.service] = x.endpoint
            t.append(.init(id: x.service, name: n, kind: x.info.type == 2 ? .tablet : x.info.type == 3 ? .computer : .phone))
        }
        t.sort { ($0.kind == .computer ? 1 : 0, $0.name) < ($1.kind == .computer ? 1 : 0, $1.name) }
        if state?.isOpenEnded == true { change { $0.targets = t } }
        parked?.targets = t
    }

    /// Picked by name. The phone asks its owner, and both show the PIN.
    private func send(toTarget id: String) {
        guard sender == nil, state?.isOpenEnded == true, let e = named[id], let t = state?.targets.first(where: { $0.id == id }) else { return }
        looking?.cancel()
        connect(e, t.name, key: nil)
    }

    /// Only ever connects to the phone that scanned this code.
    private func sendIfScanned() {
        guard sender == nil, state?.phase == .scan, let key, let to = scanned else { return }
        connect(to.endpoint, to.name, key: key)
    }

    private func connect(_ to: NWEndpoint, _ name: String?, key: QRKey?) {
        let s = Sender(to: to, files: files, qr: key, myName: Self.macName); sender = s
        // Shown at once: a click must be seen to have worked before the phone answers.
        change { $0.device = name; if key == nil { $0.phase = .waiting } }
        s.log = { [log] m in log.info("send: \(m, privacy: .public)") }
        s.paired = { [weak self, weak s] pin in Self.main { if let self, let s, self.sender === s { self.change { $0.phase = .waiting; $0.pin = pin } } } }
        s.accepted = { [weak self, weak s] in Self.main {
            guard let self, let s, self.sender === s else { return }
            self.began = Date(); self.change { $0.phase = .sending }
            self.settleSoon()
        } }
        s.progress = { [weak self, weak s] p in Self.main { if let self, let s, self.sender === s { self.moved(p) } } }
        s.finished = { [weak self, weak s] f in Self.main {
            guard let self, let s, self.sender === s else { return }
            if let f { return self.failSending(f) }
            let done = self.state
            self.stopSending()
            self.change { $0.phase = .sent; $0.progress = 1 }
            if self.isPointerOnCard() { self.close(after: 3) } else { self.settle(); self.finish(); self.announce("Sent", done) }
        } }
        s.start()
    }

    /// The first squares turn where they can be seen, then the island gets out of the way.
    private func settleSoon() { Task { [weak self] in try? await Task.sleep(for: .seconds(2.5)); self?.settle() } }

    /// A short line in the closed island.
    private func announce(_ what: String, _ s: ShareState?) {
        guard let s else { return }
        var a = Activity(id: "share.done", priority: .hud, title: what, subtitle: s.device ?? "phone", symbol: "smartphone")
        a.artwork = ShareArt.mini(s.grid, base: .blank, picture: s.picture?.image, progress: 1).map { ActivityImage(id: UUID().uuidString, image: $0) }
        a.tint = ActivityTint(red: 1, green: 1, blue: 1)
        sink?.peek(a, duration: .milliseconds(2400))
    }

    private func moved(_ p: Double) {
        // Ten times a second is as smooth as the squares get.
        guard p >= 1 || p - (state?.progress ?? 0) > 0.004 else { return }
        change { $0.progress = p; $0.timeLeft = ShareRules.timeLeft(elapsed: Date().timeIntervalSince(began), progress: p) }
    }

    private func failSending(_ f: Failure) {
        log.error("not sent: \(String(describing: f), privacy: .public)")
        let s = sender; sender = nil; discovery?.stop(); discovery = nil; s?.cancel()
        guard f != .cancelledHere else { return finish() }
        if state == nil || state?.phase == .offer { parked = nil; return }
        let at = Int((state?.progress ?? 0) * 100), phone = state?.device ?? "the phone", w = Self.words(f, phone: phone)
        change {
            $0.phase = .failed; $0.headline = w.0; $0.canRetry = f != .networkBlocked; $0.needsNetworkAccess = f == .networkBlocked
            $0.detail = (at > 0 ? "Stopped at \(at)%. Sending again starts from the beginning." : w.1)
        }
        present(); close(after: 30)
    }

    private func stopSending() {
        discovery?.stop(); discovery = nil; key = nil; scanned = nil; parked = nil; named = [:]; looking?.cancel(); looking = nil
        let s = sender; sender = nil; s?.cancel()
        temporary.forEach { try? FileManager.default.removeItem(at: $0) }; temporary = []
    }

    // MARK: - Receiving

    private func incoming(_ r: Receiver) {
        guard running, connections.count < 8 else { return r.cancel() }
        let id = ObjectIdentifier(r); connections[id] = r
        r.log = { [log] m in log.info("receive: \(m, privacy: .public)") }
        r.offered = { [weak self, weak r] o in Self.main { if let self, let r { self.queue.append((r, o)); self.nextOffer() } } }
        r.progress = { [weak self, weak r] p in Self.main { if let self, let r, self.receiver === r { self.moved(p) } } }
        r.finished = { [weak self, weak r] f in Self.main {
            guard let self, let r else { return }
            self.connections[id] = nil; self.queue.removeAll { $0.receiver === r }
            guard self.receiver === r else { return }
            self.receiver = nil
            if let f { self.failReceiving(f) } else { self.arrived(r) }
        } }
        r.start()
    }

    @discardableResult
    private func nextOffer() -> Bool {
        guard receiver == nil, state == nil || state?.isOpenEnded == true && sender == nil, let (r, o) = queue.first else { return false }
        queue.removeFirst()
        if let s = state { parked = s } // comes back on the page it was on
        closing?.cancel()
        receiver = r
        var s = ShareState(phase: .offer, grid: .blank)
        s.device = o.device; s.pin = o.pin; s.size = o.files.isEmpty ? "copied to the clipboard" : Self.bytes(o.total)
        s.title = o.files.count == 1 ? o.files[0].name : ShareRules.kind(mimes: o.files.map(\.mime), isLink: o.text == .link)
        state = s
        log.info("offer: \(o.files.count) files")
        present()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "ZenithShareTest") { Task { try? await Task.sleep(for: .seconds(1)); self.perform(.accept) } }
        #endif
        return true
    }

    private func accept() {
        guard let receiver, state?.phase == .offer else { return }
        began = Date()
        change { $0.phase = .receiving }
        receiver.accept(into: folder())
        settleSoon()
    }

    private func arrived(_ r: Receiver) {
        let saved = r.saved, text = r.text
        received(saved)
        Task { [weak self] in
            var p: ActivityImage?
            if let u = saved.first { p = await Self.picture(u) }
            guard let self, self.state?.phase == .receiving else { return }
            if let text { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
            self.change {
                $0.phase = .received; $0.progress = 1; $0.picture = p; $0.files = saved
                $0.headline = text == nil ? $0.title : "Copied"
                $0.detail = text ?? "From \($0.device ?? "a phone"). Saved to \(self.folder().lastPathComponent)"
            }
            self.present()
            self.close(after: 8)
        }
    }

    private func failReceiving(_ f: Failure) {
        log.error("not received: \(String(describing: f), privacy: .public)")
        guard f != .cancelledHere, !(f == .cancelledThere && state?.phase == .offer), f != .noAnswer else { settle(); return finish() }
        let phone = state?.device ?? "the phone", w = Self.words(f, phone: phone)
        change { $0.phase = .failed; $0.headline = w.0; $0.detail = "Nothing was saved. Send it from the phone again." }
        present(); close(after: 12)
    }

    // MARK: - Words and pictures

    private static func words(_ f: Failure, phone: String) -> (String, String) {
        let Phone = phone.prefix(1).uppercased() + phone.dropFirst()
        return switch f {
        case .networkBlocked: ("macOS is blocking the network", "Turn on Zenith under Local Network in System Settings.")
        case .declined: ("Declined on \(phone)", "Nothing was sent.")
        case .cancelledThere, .cancelledHere: ("Stopped on \(phone)", "Nothing was sent.")
        case .noAnswer: ("Nobody answered on \(phone)", "Keep the phone unlocked and try again.")
        case .noSpaceThere: ("\(Phone) is out of space", "Free some space there and send again.")
        case .noSpaceHere: ("This Mac is out of space", "")
        case .unsupported: ("\(Phone) can’t take this", "Try sending it as a zip file.")
        case .lost: ("The connection dropped", "Check that both are on the same Wi‑Fi.")
        case .broken: ("Something went wrong", "Try sending it again.")
        }
    }

    private static func picture(_ u: URL) async -> ActivityImage? {
        let r = QLThumbnailGenerator.Request(fileAt: u, size: CGSize(width: 203, height: 203), scale: 2, representationTypes: .thumbnail)
        if let t = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r) { return ActivityImage(id: u.path, image: t.cgImage) }
        var box = CGRect(x: 0, y: 0, width: 256, height: 256)
        return NSWorkspace.shared.icon(forFile: u.path).cgImage(forProposedRect: &box, context: nil, hints: nil).map { ActivityImage(id: u.path, image: $0) }
    }

    /// The engine calls back on its own queues; everything here is on the main one, in order.
    private nonisolated static func main(_ f: @escaping @MainActor @Sendable () -> Void) { DispatchQueue.main.async { MainActor.assumeIsolated { f() } } }

    #if DEBUG
    /// Screenshot aid: `-ZenithPreviewShare scan|waiting|sending|sent|offer|receiving|received|failed`.
    public func preview(_ name: String, file: URL?) {
        Task {
            let phases: [String: ShareState.Phase] = ["choose": .choose, "looking": .choose, "none": .choose, "scan": .scan, "waiting": .waiting, "sending": .sending, "sent": .sent, "offer": .offer, "receiving": .receiving, "received": .received, "failed": .failed]
            guard let p = phases[name] else { return }
            var s = ShareState(phase: p, grid: [.offer, .receiving, .received].contains(p) ? .blank : ShareGrid(modules: QRCode.modules(QRKey().url) ?? []))
            s.device = "dèbz S23"; s.pin = "4522"; s.title = "Miho sunset.mov"; s.size = "48.2 MB"; s.progress = [.sending, .failed].contains(p) ? 0.55 : p == .receiving ? 0.45 : 0
            s.timeLeft = "4 s left"; s.canRetry = true; if let file { s.picture = await Self.picture(file); s.files = [file] }
            if name == "looking" { s.searching = true } else if name == "none" {} else if p == .choose {
                s.searching = true
                s.targets = [.init(id: "a", name: "debz's phone", kind: .phone), .init(id: "b", name: "Living room tablet", kind: .tablet), .init(id: "c", name: "Studio Mac", kind: .computer)] }
            if p == .failed { s.headline = "The connection dropped"; s.detail = "Stopped at 55%. Sending again starts from the beginning." }
            if p == .received { s.detail = "From dèbz S23. Saved to Downloads" }
            state = s; present()
        }
    }
    #endif
}
