@testable import ActivityAPI
import Darwin
import Foundation
import IslandCore
import Testing

/// Card buttons on API activities and the events they send to subscribed clients (ADR 0016).
@MainActor
struct ActivityEventsTests {
    private func upsert(_ json: String) throws -> Activity? {
        guard case .upsert(let a, _) = try ActivityMessage.parse(Data(json.utf8)) else { return nil }
        return a
    }

    @Test func upsertCarriesAButtonTitle() throws {
        #expect(try upsert(#"{"op":"upsert","id":"focus","title":"Focus","action":"  Pause "}"#)?.actionTitle == "Pause")
        #expect(try upsert(#"{"op":"upsert","id":"focus","title":"Focus"}"#)?.dismissible == true) // always removable
        #expect(try upsert(#"{"op":"show","id":"focus","title":"Focus","action":"   "}"#)?.actionTitle == nil)
        #expect(try upsert(#"{"op":"show","id":"focus","title":"Focus","action":42}"#)?.actionTitle == nil)
        let long = try upsert(#"{"op":"show","id":"x","title":"X","action":"A very long button title indeed"}"#)
        #expect(long?.actionTitle?.count == ActivityMessage.maxActionLength)
        guard case .peek(let p, _) = try ActivityMessage.parse(Data(#"{"op":"peek","id":"x","title":"X","action":"Go"}"#.utf8))
        else { Issue.record("not a peek"); return }
        #expect(p.actionTitle == nil) // a peek has no card to put a button on
        #expect(!p.dismissible)
    }

    @Test func subscribeIsAnOp() throws {
        #expect(try ActivityMessage.parse(Data(#"{"op":"subscribe"}"#.utf8)) == .subscribe)
    }

    @Test func eventLinesUseTheClientsIDs() throws {
        #expect(String(decoding: ActivityEvent.subscribed.line, as: UTF8.self) == "{\"event\":\"subscribed\"}\n")
        let line = ActivityEvent.action(id: "api.focus/1", title: "Pause").line
        #expect(line.last == UInt8(ascii: "\n"))
        let o = try JSONSerialization.jsonObject(with: line) as? [String: String]
        #expect(o == ["event": "action", "id": "focus/1", "action": "Pause"])
        let bare = try JSONSerialization.jsonObject(with: ActivityEvent.action(id: "api.x", title: nil).line) as? [String: String]
        #expect(bare == ["event": "action", "id": "x"])
        #expect(String(decoding: ActivityEvent.dismissed(id: "api.x").line, as: UTF8.self) == "{\"event\":\"dismissed\",\"id\":\"x\"}\n")
    }

    // MARK: - Over a real socket (a temporary one, never Zenith's own)

    private func makeServer() -> (ActivityServer, RecordingSink, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zt-" + UUID().uuidString.prefix(8), isDirectory: true)
        let sink = RecordingSink()
        let server = ActivityServer(sink: sink, socketURL: dir.appendingPathComponent("z.sock"))
        server.start()
        return (server, sink, dir)
    }

    /// Waits while the main actor (the server) keeps running.
    private func until(_ timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now > end { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }

    @Test func pressReachesEverySubscriber() async throws {
        let (server, sink, dir) = makeServer()
        defer { server.stop(); try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("z.sock")

        let a = try #require(TestClient(url)), b = try #require(TestClient(url))
        a.write(#"{"op":"subscribe"}"#)
        b.write(#"{"op":"subscribe"}"#)
        #expect(await a.line() == #"{"event":"subscribed"}"#)
        #expect(await b.line() == #"{"event":"subscribed"}"#)
        #expect(server.subscriberCount == 2)

        // A one-shot client still gets hung up on after its line.
        let once = try #require(TestClient(url))
        once.write(#"{"op":"show","id":"focus","title":"Focus","action":"Pause"}"#)
        #expect(await once.closed())
        #expect(await until { sink.live["api.focus"]?.actionTitle == "Pause" })

        server.performAction("api.focus")
        for c in [a, b] {
            let o = try JSONSerialization.jsonObject(with: Data(#require(await c.line()).utf8)) as? [String: String]
            #expect(o == ["event": "action", "id": "focus", "action": "Pause"])
        }

        // Built-in activities aren't the API's: nothing is sent.
        server.performAction("timer")
        #expect(await a.line(within: .milliseconds(150)) == nil)
        #expect(!a.isClosed)

        // A subscriber's own lines are messages too; once the activity ends, the event has no title.
        a.write(#"{"op":"end","id":"focus"}"#)
        #expect(await until { sink.live["api.focus"] == nil })
        server.performAction("api.focus")
        #expect(await b.line() == #"{"event":"action","id":"focus"}"#)
        #expect(await a.line() == #"{"event":"action","id":"focus"}"#)
    }

    @Test func removingWithTheCrossEndsItAndTellsSubscribers() async throws {
        let (server, sink, dir) = makeServer()
        defer { server.stop(); try? FileManager.default.removeItem(at: dir) }
        let c = try #require(TestClient(dir.appendingPathComponent("z.sock")))
        c.write(#"{"op":"subscribe"}"#)
        #expect(await c.line() == #"{"event":"subscribed"}"#)

        server.handle(Data(#"{"op":"show","id":"focus","title":"Focus","action":"Pause","ttl":600}"#.utf8))
        #expect(sink.live["api.focus"]?.dismissible == true)
        server.dismiss("api.focus")
        #expect(sink.live["api.focus"] == nil)
        #expect(await c.line() == #"{"event":"dismissed","id":"focus"}"#)
        server.performAction("api.focus") // its title went with it
        #expect(await c.line() == #"{"event":"action","id":"focus"}"#)

        // Built-in activities have no ×: nothing ends, nothing is sent.
        sink.upsert(Activity(id: "timer", priority: .ambient, title: "Timer", symbol: "timer"))
        server.dismiss("timer")
        #expect(sink.live["timer"] != nil)
        #expect(await c.line(within: .milliseconds(150)) == nil)
    }

    @Test func halfClosedStaysAndClosedLeaves() async throws {
        let (server, _, dir) = makeServer()
        defer { server.stop(); try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("z.sock")

        // Like `nc`: stops sending once its input ends, keeps reading.
        let half = try #require(TestClient(url))
        half.write(#"{"op":"subscribe"}"#)
        #expect(await half.line() == #"{"event":"subscribed"}"#)
        half.shutdownWrite()
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.subscriberCount == 1)
        server.performAction("api.x")
        #expect(await half.line() == #"{"event":"action","id":"x"}"#)

        // Gone after the half-close: noticed at the next event.
        half.close()
        server.performAction("api.x")
        #expect(server.subscriberCount == 0)

        // Gone without a half-close first: noticed at once.
        let gone = try #require(TestClient(url))
        gone.write(#"{"op":"subscribe"}"#)
        #expect(await gone.line() == #"{"event":"subscribed"}"#)
        gone.close()
        #expect(await until { server.subscriberCount == 0 })
    }

    @Test func goneSubscribersMakeRoomBeforeTheOldestLiveOne() async throws {
        let (server, _, dir) = makeServer()
        defer { server.stop(); try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("z.sock")

        // A full house of `watch`-like clients (half-closed), all but the first of which then go away unnoticed.
        var clients: [TestClient] = []
        for _ in 0..<ActivityServer.maxSubscribers {
            let c = try #require(TestClient(url))
            c.write(#"{"op":"subscribe"}"#)
            #expect(await c.line() == #"{"event":"subscribed"}"#)
            c.shutdownWrite()
            clients.append(c)
        }
        try await Task.sleep(for: .milliseconds(100))
        clients.dropFirst().forEach { $0.close() }
        #expect(server.subscriberCount == ActivityServer.maxSubscribers)

        let late = try #require(TestClient(url))
        late.write(#"{"op":"subscribe"}"#)
        #expect(await late.line() == #"{"event":"subscribed"}"#)
        #expect(server.subscriberCount == 2)
        #expect(!clients[0].isClosed)
        server.performAction("api.x")
        #expect(await clients[0].line() == #"{"event":"action","id":"x"}"#)
    }

    @Test func aFloodIsCutOffAndALastLineNeedsNoNewline() async throws {
        let (server, sink, dir) = makeServer()
        defer { server.stop(); try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("z.sock")

        // A subscriber's last line counts without a newline, as a one-shot client's does.
        let tail = try #require(TestClient(url))
        tail.write(#"{"op":"subscribe"}"#)
        #expect(await tail.line() == #"{"event":"subscribed"}"#)
        tail.write(#"{"op":"show","id":"tail","title":"Tail"}"#, newline: false)
        tail.shutdownWrite()
        #expect(await until { sink.live["api.tail"] != nil })

        // 64 KB without a newline isn't a client of this API: it's dropped, a slice at a time on the main actor.
        let flood = try #require(TestClient(url))
        flood.write(#"{"op":"subscribe"}"#)
        #expect(await flood.line() == #"{"event":"subscribed"}"#)
        await flood.flood(bytes: 300_000)
        #expect(await flood.closed())
        #expect(server.subscriberCount == 1)
    }

    @Test func oldestSubscriberMakesRoomAndStopClosesAll() async throws {
        let (server, _, dir) = makeServer()
        defer { server.stop(); try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("z.sock")

        var clients: [TestClient] = []
        for _ in 0...ActivityServer.maxSubscribers {
            let c = try #require(TestClient(url))
            c.write(#"{"op":"subscribe"}"#)
            #expect(await c.line() == #"{"event":"subscribed"}"#)
            clients.append(c)
        }
        #expect(server.subscriberCount == ActivityServer.maxSubscribers)
        #expect(await clients[0].closed())
        #expect(!clients[1].isClosed)

        server.stop()
        #expect(server.subscriberCount == 0)
        for c in clients.dropFirst() { #expect(await c.closed()) }
    }
}

/// A test client on a non-blocking socket: it waits with short sleeps, so the server on the main actor keeps running.
@MainActor
private final class TestClient {
    private let fd: Int32
    private var buffer = Data()
    private(set) var isClosed = false

    init?(_ url: URL) {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = url.path
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: path.utf8)
            buf[path.utf8.count] = 0
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard fd >= 0, ok == 0 else { Darwin.close(fd); return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    }

    func write(_ line: String, newline: Bool = true) {
        let d = Data((line + (newline ? "\n" : "")).utf8)
        _ = d.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
    }

    /// Writes `bytes` with no newline as fast as the socket takes them, until done or the server hangs up.
    func flood(bytes: Int) async {
        let chunk = [UInt8](repeating: UInt8(ascii: "x"), count: 8192)
        var sent = 0
        while sent < bytes {
            let n = Darwin.write(fd, chunk, chunk.count)
            if n > 0 { sent += n; continue }
            if n < 0, errno != EAGAIN, errno != EINTR { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// The next line, or nil if none came in time or the server hung up.
    func line(within timeout: Duration = .seconds(2)) async -> String? {
        let end = ContinuousClock.now + timeout
        while true {
            if let nl = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let l = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...nl)
                return l
            }
            pump()
            if buffer.contains(UInt8(ascii: "\n")) { continue }
            if isClosed || ContinuousClock.now > end { return nil }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// True once the server has hung up (lines it sent before are kept).
    func closed(within timeout: Duration = .seconds(2)) async -> Bool {
        let end = ContinuousClock.now + timeout
        while !isClosed && ContinuousClock.now < end {
            pump()
            if !isClosed { try? await Task.sleep(for: .milliseconds(5)) }
        }
        return isClosed
    }

    func shutdownWrite() { Darwin.shutdown(fd, SHUT_WR) }
    func close() { Darwin.close(fd); isClosed = true }

    private func pump() {
        guard !isClosed else { return }
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = Darwin.read(fd, &buf, buf.count)
            if n > 0 { buffer.append(buf, count: n); continue }
            if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) { isClosed = true }
            return
        }
    }
}
