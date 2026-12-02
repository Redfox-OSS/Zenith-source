import Darwin
import Foundation
import IslandCore
import os

/// Zenith's local Activity API: a Unix socket that scripts, CLIs and Claude Code hooks write
/// JSON lines to (ActivityMessage). Only this user can connect: the socket lives in a 0700
/// folder in Application Support and is itself 0600. Nothing listens on the network.
///
/// A client that sends `subscribe` keeps its connection, and Zenith writes `ActivityEvent` lines back:
/// a press on an API activity's card button, or its removal with the card's ×, reaches every subscriber (ADR 0016).
///
/// Cost: one listening socket; a dispatch source wakes only when something connects. A subscriber
/// adds a read source that wakes only when that client writes, and nothing while it's quiet.
@MainActor
public final class ActivityServer {
    public static var socketURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Zenith", isDirectory: true)
            .appendingPathComponent("zenith.sock")
    }
    /// Subscribed clients kept at once; a new one beyond this replaces the oldest.
    public static let maxSubscribers = 8

    private weak var sink: ActivitySink?
    public let claude: ClaudeSessions
    /// Gradle builds from Zenith's init script (handled by the app's build provider).
    public var onBuild: ((GradleBuildEvent) -> Void)?
    private let url: URL
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var expiries: [String: Task<Void, Never>] = [:]
    /// The button title of each live API activity that has one, so an action event can say which label was pressed.
    private var actionTitles: [String: String] = [:]
    private var subscribers: [Subscriber] = []
    private let log = Logger(subsystem: "dev.debz.zenith", category: "api")
    public private(set) var isRunning = false

    /// `socketURL` is for tests; the app always uses the default.
    public init(sink: ActivitySink, socketURL: URL = ActivityServer.socketURL) {
        self.sink = sink
        url = socketURL
        claude = ClaudeSessions(sink: sink)
    }

    var subscriberCount: Int { subscribers.count }

    public func start() {
        guard !isRunning else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir.path, 0o700)
        unlink(url.path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { log.error("api: socket failed"); return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = url.path
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); log.error("api: path too long"); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: path.utf8)
            buf[path.utf8.count] = 0
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            log.error("api: bind/listen failed \(errno)")
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        listenFD = fd
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.acceptAll() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        acceptSource = src
        isRunning = true
        log.notice("api: listening")
    }

    public func stop() {
        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1
        unlink(url.path)
        expiries.values.forEach { $0.cancel() }
        expiries.removeAll()
        actionTitles.removeAll()
        subscribers.forEach { $0.cancel() }
        subscribers.removeAll()
        claude.stop()
        isRunning = false
    }

    private func acceptAll() {
        while true {
            let c = accept(listenFD, nil, nil)
            guard c >= 0 else { return }
            // Same user only (the folder is 0700 already; belt and braces).
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); continue }
            read(from: c)
        }
    }

    /// Reads one client off the main thread (a slow writer can't stall the island), then handles
    /// its lines on the main actor. Messages are small; reading stops at 64 KB.
    private func read(from fd: Int32) {
        // Accepted sockets inherit the listener's O_NONBLOCK on macOS: without clearing it, a client
        // that connects and then writes a moment later (a JVM, a slow script) read as empty and
        // got hung up on. Blocking reads, bounded by the 2 s timeout below, wait for it.
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var data = Data()
            var buf = [UInt8](repeating: 0, count: 8192)
            // A message ends at a newline: close as soon as a write ends in one, so clients like
            // `nc -U` (which wait for the other side to hang up) return at once.
            while data.count < 65_536 {
                let n = Darwin.read(fd, &buf, buf.count)
                if n <= 0 { break }
                data.append(buf, count: n)
                if data.last == UInt8(ascii: "\n") { break }
            }
            // Parsing is pure, so it happens here too: only a client that subscribed keeps its connection.
            let parse = { (line: Data) in Result { () throws(ActivityMessage.ParseError) in try ActivityMessage.parse(line) } }
            var lines = data.split(separator: UInt8(ascii: "\n"))
            let rest = data.last == UInt8(ascii: "\n") ? Data() : lines.popLast() ?? Data()
            var results = lines.map(parse)
            let subscribes = results.contains { if case .success(.subscribe) = $0 { true } else { false } }
            if !subscribes {
                if !rest.isEmpty { results.append(parse(rest)) } // a one-shot client's last line needs no newline
                close(fd)
            }
            Task { @MainActor in
                guard let self else {
                    if subscribes { close(fd) }
                    return
                }
                results.forEach(self.apply)
                if subscribes { self.subscribe(fd, buffered: rest) } // the start of its next line, if any
            }
        }
    }

    public func handle(_ line: Data) {
        apply(Result { () throws(ActivityMessage.ParseError) in try ActivityMessage.parse(line) })
    }

    private func apply(_ result: Result<ActivityMessage, ActivityMessage.ParseError>) {
        let message: ActivityMessage
        switch result {
        case .success(let m): message = m
        case .failure(let error):
            log.error("api: bad message (\(String(describing: error), privacy: .public))")
            return
        }
        switch message {
        case .upsert(let a, let ttl):
            sink?.upsert(a)
            actionTitles[a.id] = a.actionTitle
            expiries[a.id]?.cancel()
            if let ttl {
                expiries[a.id] = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(ttl))
                    guard !Task.isCancelled else { return }
                    self?.sink?.end(a.id)
                    self?.expiries[a.id] = nil
                    self?.actionTitles[a.id] = nil
                }
            }
        case .peek(let a, let seconds):
            sink?.peek(a, duration: .milliseconds(Int(seconds * 1000)))
        case .end(let id):
            expiries.removeValue(forKey: id)?.cancel()
            actionTitles[id] = nil
            sink?.end(id)
        case .claude(let e):
            claude.handle(e)
        case .build(let e):
            onBuild?(e)
        case .subscribe:
            break // a socket client's subscription is taken in read(from:); a line handed in directly has no connection
        }
    }

    // MARK: - Events

    /// The open card's button was pressed. API activities tell every subscriber; others aren't the API's.
    public func performAction(_ activityID: String) {
        guard activityID.hasPrefix(ActivityMessage.idPrefix) else { return }
        guard !subscribers.isEmpty else {
            log.notice("api: \(activityID, privacy: .public) pressed with no subscriber")
            return
        }
        let event = ActivityEvent.action(id: activityID, title: actionTitles[activityID])
        for s in subscribers { send(event, to: s) }
    }

    /// The open card's ×: the activity ends here, and subscribers are told so a client that keeps updating it can stop.
    public func dismiss(_ activityID: String) {
        guard activityID.hasPrefix(ActivityMessage.idPrefix) else { return }
        apply(.success(.end(id: activityID)))
        for s in subscribers { send(.dismissed(id: activityID), to: s) }
    }

    private func subscribe(_ fd: Int32, buffered: Data) {
        guard isRunning else { close(fd); return }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        // Clients that left after half-closing are only noticed on a write: check them before making room, so the
        // oldest live subscriber is replaced only when all of them are still there.
        subscribers.filter { !$0.isConnected }.forEach(drop)
        if subscribers.count >= Self.maxSubscribers { drop(subscribers[0]) }
        let s = Subscriber(fd: fd)
        s.buffer = buffered
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        src.setEventHandler { [weak self, weak s] in
            MainActor.assumeIsolated {
                guard let self, let s else { return }
                self.readable(s)
            }
        }
        src.setCancelHandler { close(fd) }
        s.source = src
        subscribers.append(s)
        src.resume()
        if send(.subscribed, to: s) { log.notice("api: subscriber joined (\(self.subscribers.count))") }
    }

    /// A subscriber's own lines are messages like any other. End of input means it stopped writing, not that it
    /// left: `nc` closes its sending side when its input ends and keeps reading.
    private func readable(_ s: Subscriber) {
        var buf = [UInt8](repeating: 0, count: 4096)
        var ended = false
        // At most 64 KB per wake: the source fires again while more is waiting, so a client that never stops
        // writing can't hold the main thread.
        for _ in 0..<16 {
            let n = Darwin.read(s.fd, &buf, buf.count)
            if n > 0 { s.buffer.append(buf, count: n); continue }
            if n < 0, errno == EINTR { continue }
            ended = n == 0 || errno != EAGAIN
            break
        }
        while let nl = s.buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = Data(s.buffer[s.buffer.startIndex..<nl])
            s.buffer.removeSubrange(s.buffer.startIndex...nl)
            if !line.isEmpty { handle(line) }
        }
        if s.buffer.count > 65_536 { drop(s); return } // no newline in 64 KB: not a client of this API
        guard ended else { return }
        if !s.buffer.isEmpty { handle(s.buffer); s.buffer = Data() } // a last line needs no newline, as for one-shot clients
        s.stopReading()
        if !s.isConnected { drop(s) } // gone altogether; a half-closed one stays for events
    }

    /// Never blocks: a client that's gone, or so far behind that its socket buffer is full (a short write), is
    /// dropped instead of waited for.
    @discardableResult
    private func send(_ event: ActivityEvent, to s: Subscriber) -> Bool {
        let line = event.line
        var n: Int
        repeat { n = line.withUnsafeBytes { Darwin.write(s.fd, $0.baseAddress, $0.count) } } while n < 0 && errno == EINTR
        let ok = n == line.count
        if !ok { drop(s) }
        return ok
    }

    private func drop(_ s: Subscriber) {
        guard let i = subscribers.firstIndex(where: { $0 === s }) else { return }
        subscribers.remove(at: i)
        s.cancel()
        log.notice("api: subscriber left (\(self.subscribers.count))")
    }
}

/// A connection that sent `subscribe`. Its read source owns the descriptor and closes it when cancelled.
@MainActor
private final class Subscriber {
    let fd: Int32
    var source: DispatchSourceRead?
    var buffer = Data()
    private var suspended = false

    init(fd: Int32) { self.fd = fd }

    /// A zero-byte send fails (EPIPE) once the client has closed its end, and succeeds while it's connected or only
    /// half-closed. Measured on macOS 26; covered by `halfClosedStaysAndClosedLeaves`.
    var isConnected: Bool {
        var none: UInt8 = 0
        return Darwin.send(fd, &none, 0, 0) >= 0
    }

    /// After end of input the source would fire forever; suspended, it costs nothing until `cancel`.
    func stopReading() {
        guard let source, !suspended else { return }
        source.suspend()
        suspended = true
    }

    func cancel() {
        guard let source else { return }
        self.source = nil
        source.cancel()
        if suspended { source.resume() } // a suspended source runs its cancel handler (the close) only once resumed
    }
}
