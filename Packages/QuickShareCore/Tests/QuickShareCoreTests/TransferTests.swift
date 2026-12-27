import CryptoKit
import Network
import XCTest
@testable import QuickShareCore

/// Whole transfers over real sockets on this Mac.
final class TransferTests: XCTestCase {
    var dir: URL!, out: URL!, listener: NWListener!, receiver: Receiver?
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("flapdrop-\(UUID())"); out = dir.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }
    override func tearDown() { listener?.cancel(); try? FileManager.default.removeItem(at: dir) }

    func file(_ n: String, _ size: Int) throws -> URL { let u = dir.appendingPathComponent(n); let block = Data.random(min(size, 1 << 20)); var d = Data(capacity: size)
        while d.count < size { d += withUnsafeBytes(of: d.count) { Data($0) } + block } // numbered blocks, so swapped chunks are noticed
        try d.prefix(size).write(to: u); return u }

    /// Sends, answering the offer with `answer`; returns how each side ended.
    func transfer(_ files: [URL], link: URL? = nil, setUp: @escaping (Receiver) -> Void = { _ in }, tune: (Sender) -> Void = { _ in }, answer: @escaping (Receiver, Offer) -> Void) throws -> (Failure?, Failure?) {
        let ready = expectation(description: "ready"), a = expectation(description: "sender"), b = expectation(description: "receiver")
        var ends: (Failure?, Failure?)
        listener = try NWListener(using: .tcp)
        listener.newConnectionHandler = { c in
            let r = Receiver(c); self.receiver = r; setUp(r)
            r.offered = { answer(r, $0) }; r.finished = { ends.1 = $0; b.fulfill() }; r.start()
        }
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.start(queue: .main); wait(for: [ready], timeout: 5)
        let s = Sender(to: .hostPort(host: "127.0.0.1", port: listener.port!), files: files, link: link, qr: nil, myName: "Test phone")
        tune(s); s.finished = { ends.0 = $0; a.fulfill() }; s.start()
        wait(for: [a, b], timeout: 20); return ends
    }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? []).sorted() }

    func testFilesArriveWhole() throws {
        let f = [try file("photo.jpg", 3_000_001), try file("empty.txt", 0), try file("naïve ünï.pdf", 512 << 10)]
        var offer: Offer?
        let e = try transfer(f) { r, o in offer = o; r.accept(into: self.out) }
        XCTAssertNil(e.0); XCTAssertNil(e.1)
        XCTAssertEqual(offer?.device, "Test phone"); XCTAssertEqual(offer?.files.map(\.size), [3_000_001, 0, 512 << 10]); XCTAssertEqual(offer?.pin.count, 4)
        for u in f { XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent(u.lastPathComponent)), try Data(contentsOf: u)) }
        XCTAssertEqual(names.count, 3) // no part files left
    }
    func testNeverReplacesAFile() throws {
        try Data("mine".utf8).write(to: out.appendingPathComponent("a.txt"))
        let e = try transfer([try file("a.txt", 10)]) { r, _ in r.accept(into: self.out) }
        XCTAssertNil(e.1); XCTAssertEqual(names, ["a 2.txt", "a.txt"])
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("a.txt")), Data("mine".utf8))
    }
    func testReceivedFilesAreMarkedAsDownloaded() throws {
        _ = try transfer([try file("a.zip", 10)]) { r, _ in r.accept(into: self.out) }
        XCTAssertNotNil(try out.appendingPathComponent("a.zip").resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
    }
    func testDecline() throws {
        let e = try transfer([try file("a.txt", 10)]) { r, _ in r.decline() }
        XCTAssertEqual(e.0, .declined); XCTAssertEqual(e.1, .cancelledHere); XCTAssertEqual(names, [])
    }
    func testNoSpace() throws {
        let e = try transfer([try file("a.txt", 10)], setUp: { $0.freeSpace = { _ in 5 } }) { r, _ in r.accept(into: self.out) }
        XCTAssertEqual(e.0, .noSpaceThere); XCTAssertEqual(e.1, .noSpaceHere); XCTAssertEqual(names, [])
    }
    func testStoppingHalfwayLeavesNothingBehind() throws {
        let e = try transfer([try file("big.bin", 60_000_000)], setUp: { r in r.progress = { if $0 > 0.2 { r.cancel() } } }) { r, _ in r.accept(into: self.out) }
        XCTAssertEqual(e.1, .cancelledHere); XCTAssertNotNil(e.0); XCTAssertEqual(names, [])
    }
    func testSenderStopping() throws {
        let e = try transfer([try file("big.bin", 60_000_000)], tune: { s in s.progress = { if $0 > 0.2 { s.cancel() } } }) { r, _ in r.accept(into: self.out) }
        XCTAssertEqual(e.0, .cancelledHere); XCTAssertNotNil(e.1); XCTAssertEqual(names, [])
    }
    func testLink() throws {
        var kind: Offer.Text?
        let e = try transfer([], link: URL(string: "https://example.com/a?b=c")!) { r, o in kind = o.text; r.accept(into: self.out) }
        XCTAssertNil(e.0); XCTAssertNil(e.1); XCTAssertEqual(kind, .link); XCTAssertEqual(receiver?.text, "https://example.com/a?b=c")
    }
    func testGarbageIsDropped() throws {
        let ready = expectation(description: "ready"), over = expectation(description: "over")
        listener = try NWListener(using: .tcp)
        listener.newConnectionHandler = { let r = Receiver($0); self.receiver = r; r.finished = { XCTAssertNotNil($0); over.fulfill() }; r.start() }
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.start(queue: .main); wait(for: [ready], timeout: 5)
        let c = NWConnection(host: "127.0.0.1", port: listener.port!, using: .tcp); c.start(queue: .main)
        c.send(content: Data([0, 0, 0, 40]) + .random(40), completion: .idempotent)
        wait(for: [over], timeout: 5); c.cancel()
    }
}

final class PartsTests: XCTestCase {
    func testNamesFromOutsideStayInsideTheFolder() {
        XCTAssertEqual(Receiver.safeName("../../etc/passwd"), "_.._etc_passwd")
        XCTAssertEqual(Receiver.safeName(".zshrc"), "zshrc"); XCTAssertEqual(Receiver.safeName("a/b:c\\d\u{0}.txt"), "a_b_c_d_.txt")
        XCTAssertEqual(Receiver.safeName(".."), "File"); XCTAssertEqual(Receiver.safeName("Fuji 富士山.jpg"), "Fuji 富士山.jpg")
        let long = Receiver.safeName(String(repeating: "富", count: 300) + ".jpg"); XCTAssertLessThanOrEqual(long.utf8.count, 200); XCTAssertTrue(long.hasSuffix(".jpg"))
    }
    func testQRKeysOfBothKinds() throws {
        var kinds = Set<UInt8>()
        for _ in 0..<40 {
            let k = QRKey(); XCTAssertEqual(k.data.count, 35); kinds.insert(k.data[2])
            // The code must carry enough to rebuild the exact key, or the phone can't check our signature.
            XCTAssertEqual(try P256.Signing.PublicKey(compressedRepresentation: k.data.dropFirst(2)).rawRepresentation, k.signing.publicKey.rawRepresentation)
        }
        XCTAssertEqual(kinds, [2, 3])
    }
    func testOnlyThePhoneThatScannedMatches() throws {
        let k = QRKey(), other = QRKey()
        XCTAssertTrue(k.match(k.token).matched); XCTAssertFalse(k.match(other.token).matched)
        let sealed = try AES.GCM.seal(Data("dèbz S23".utf8), using: QRKey.nameKey(k.data), authenticating: k.token).combined!
        XCTAssertEqual(k.match(sealed).hiddenName, "dèbz S23"); XCTAssertFalse(other.match(sealed).matched)
    }
    func testEndpointInfoSurvivesAnyBytes() {
        XCTAssertEqual(EndpointInfo(EndpointInfo(name: "dèbz S23", type: 1, qr: Data([1, 2])).data)?.name, "dèbz S23")
        for n in 0..<400 { _ = EndpointInfo(.random(n % 80)) }
    }
}
