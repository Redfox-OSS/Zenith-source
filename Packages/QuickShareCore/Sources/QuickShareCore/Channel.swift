import CommonCrypto
import CryptoKit
import Foundation
import Network

typealias Offline = Location_Nearby_Connections_OfflineFrame
typealias Share = Sharing_Nearby_Frame

/// Framing, encryption and payloads, shared by both ends. Everything runs on `queue`, and so do the callbacks:
/// set them before `start`, and hop to your own actor inside them.
public class Channel: @unchecked Sendable {
    let conn: NWConnection
    let queue = DispatchQueue(label: "quickshare.channel", qos: .userInitiated)
    let isServer: Bool
    public var log: @Sendable (String) -> Void = { _ in }
    /// Called once. nil means everything arrived.
    public var finished: @Sendable (Failure?) -> Void = { _ in }
    private(set) var ended = false
    private var blocked = false
    private var keys: (enc: Data, dec: Data, sign: SymmetricKey, verify: SymmetricKey)?
    private(set) var authKey = Data()
    var encrypted = false
    private var sendSeq: Int32 = 0, recvSeq: Int32 = 0
    private var buffers: [Int64: Data] = [:]
    private var body = Data()
    private var keepAlive: DispatchSourceTimer?
    private var watchdog: DispatchWorkItem?

    init(_ c: NWConnection, server: Bool) { conn = c; isServer = server }

    public func start() {
        conn.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready: self.blocked = false; self.log("connected"); self.run { try self.ready() }; self.readHeader()
            case .waiting(let e):
                // Never sit on "Connecting…" without saying why.
                self.blocked = self.conn.currentPath?.unsatisfiedReason == .localNetworkDenied
                self.log("waiting: \(e)\(self.blocked ? ", blocked by macOS" : "")")
            case .failed(let e): self.log("connection failed: \(e)"); self.end(.lost)
            default: break
            }
        }
        expect(20, .lost)
        conn.start(queue: queue)
    }

    func ready() throws {}
    func handlePlain(_ raw: Data) throws {}
    func handleShare(_ f: Share) throws {}
    /// True when `d` was content (a link), not a protocol message.
    func handleBytes(_ id: Int64, _ d: Data) throws -> Bool { false }
    func handleFile(_ p: Location_Nearby_Connections_PayloadTransferFrame) throws {}
    func peerClosed() { end(.lost) }

    /// Stop from this side, telling the other device when the line is up.
    public func cancel() {
        queue.async { [self] in
            guard !ended else { return }
            if encrypted { try? sendShare(Self.share(.cancel)); try? sendGoodbye() }
            end(.cancelledHere)
        }
    }

    /// Fail with `why` unless the next step comes within `s` seconds.
    func expect(_ s: Double, _ why: Failure) {
        watchdog?.cancel()
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; self.end(self.blocked ? .networkBlocked : why) }
        watchdog = w; queue.asyncAfter(deadline: .now() + s, execute: w)
    }

    func run(_ f: () throws -> Void) { do { try f() } catch { log("\(error)"); end(error as? Failure ?? .broken("\(error)")) } }

    func end(_ error: Failure?) {
        guard !ended else { return }
        ended = true; watchdog?.cancel(); keepAlive?.cancel()
        conn.send(content: nil, isComplete: true, completion: .contentProcessed { [conn] _ in conn.cancel() })
        finished(error)
    }

    // MARK: Framing

    private func readHeader() {
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] d, _, _, e in
            guard let self, !self.ended else { return }
            guard let d, d.count == 4 else { return e == nil ? self.peerClosed() : self.end(.lost) }
            let n = d.reduce(0) { $0 << 8 | Int($1) }
            guard n > 0, n <= 5 << 20 else { return self.end(.broken("bad frame length \(n)")) }
            self.body.removeAll(keepingCapacity: true)
            self.readBody(n)
        }
    }

    /// One buffer for every frame of the connection: files arrive in half-megabyte frames made of small reads, and
    /// building each from scratch left tens of megabytes of holes in the heap.
    private func readBody(_ total: Int) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: min(65536, total - body.count)) { [weak self] d, _, _, e in
            guard let self, !self.ended else { return }
            guard let d, !d.isEmpty else { return e == nil ? self.peerClosed() : self.end(.lost) }
            self.body.append(d)
            guard self.body.count == total else { return self.readBody(total) }
            // Frames are parsed and written before the next read, inside a pool so nothing piles up over a long file.
            autoreleasepool { self.run { self.encrypted ? try self.decrypt(self.body) : try self.handlePlain(Data(self.body)) } }
            if !self.ended { self.readHeader() }
        }
    }

    func sendRaw(_ d: Data, then: (() -> Void)? = nil) {
        guard !ended else { return }
        let n = UInt32(d.count).bigEndian
        conn.send(content: withUnsafeBytes(of: n) { Data($0) } + d, completion: .contentProcessed { [weak self] e in
            guard let self, !self.ended else { return }
            if let e { self.log("send error: \(e)"); self.end(.lost) } else { then?() }
        })
    }

    // MARK: Keys

    func derive(_ mine: P256.KeyAgreement.PrivateKey, peer: Securemessage_GenericPublicKey, clientInit: Data, serverInit: Data) throws {
        guard peer.hasEcP256PublicKey else { throw QSError("no P-256 key from the other device") }
        let pub = try P256.KeyAgreement.PublicKey(rawRepresentation: peer.ecP256PublicKey.x.coordinate + peer.ecP256PublicKey.y.coordinate)
        let dh = try mine.sharedSecretFromKeyAgreement(with: pub).withUnsafeBytes { Data($0) }
        let secret = Data(SHA256.hash(data: dh)), info = clientInit + serverInit
        authKey = hkdf(secret, salt: Data("UKEY2 v1 auth".utf8), info: info)
        let next = hkdf(secret, salt: Data("UKEY2 v1 next".utf8), info: info)
        let d2d = Data(SHA256.hash(data: Data("D2D".utf8))), sm = Data(SHA256.hash(data: Data("SecureMessage".utf8)))
        func pair(_ who: String) -> (Data, SymmetricKey) {
            let k = hkdf(next, salt: d2d, info: Data(who.utf8))
            return (hkdf(k, salt: sm, info: Data("ENC:2".utf8)), SymmetricKey(data: hkdf(k, salt: sm, info: Data("SIG:1".utf8))))
        }
        let (me, them) = isServer ? (pair("server"), pair("client")) : (pair("client"), pair("server"))
        keys = (me.0, them.0, me.1, them.1)
    }

    static func publicKey(_ k: P256.KeyAgreement.PrivateKey) throws -> Data {
        let raw = k.publicKey.rawRepresentation
        var p = Securemessage_GenericPublicKey()
        p.type = .ecP256
        p.ecP256PublicKey.x = Data(raw.prefix(32)).signedInteger
        p.ecP256PublicKey.y = Data(raw.suffix(32)).signedInteger
        return try p.serializedData()
    }

    /// The four digits both screens show.
    public var pin: String {
        var h = 0, m = 1
        for b in authKey { h = (h + Int(Int8(bitPattern: b)) * m) % 9973; m = m * 31 % 9973 }
        return String(format: "%04d", abs(h))
    }

    // MARK: Encrypted frames

    func sendSecure(_ f: Offline, then: (() -> Void)? = nil) throws {
        guard let keys else { throw QSError("no keys yet") }
        sendSeq += 1
        var m = Securegcm_DeviceToDeviceMessage()
        m.sequenceNumber = sendSeq; m.message = try f.serializedData()
        var hb = Securemessage_HeaderAndBody(), md = Securegcm_GcmMetadata()
        md.type = .deviceToDeviceMessage; md.version = 1
        let iv = Data.random(16)
        hb.header.encryptionScheme = .aes256Cbc; hb.header.signatureScheme = .hmacSha256
        hb.header.iv = iv; hb.header.publicMetadata = try md.serializedData()
        hb.body = try aesCBC(kCCEncrypt, key: keys.enc, iv: iv, try m.serializedData())
        var s = Securemessage_SecureMessage()
        s.headerAndBody = try hb.serializedData()
        s.signature = Data(HMAC<SHA256>.authenticationCode(for: s.headerAndBody, using: keys.sign))
        sendRaw(try s.serializedData(), then: then)
    }

    private func decrypt(_ raw: Data) throws {
        guard let keys else { throw QSError("no keys yet") }
        let s = try Securemessage_SecureMessage(serializedBytes: raw)
        guard HMAC<SHA256>.isValidAuthenticationCode(s.signature, authenticating: s.headerAndBody, using: keys.verify) else { throw QSError("message signature is wrong") }
        let hb = try Securemessage_HeaderAndBody(serializedBytes: s.headerAndBody)
        let m = try Securegcm_DeviceToDeviceMessage(serializedBytes: try aesCBC(kCCDecrypt, key: keys.dec, iv: hb.header.iv, hb.body))
        recvSeq += 1
        guard m.sequenceNumber == recvSeq else { throw QSError("message \(m.sequenceNumber) arrived, expected \(recvSeq)") }
        let f = try Offline(serializedBytes: m.message)
        switch f.v1.type {
        case .payloadTransfer: try payload(f.v1.payloadTransfer)
        case .keepAlive: if !f.v1.keepAlive.ack { try sendKeepAlive(ack: true) }
        case .disconnection: log("the other device said goodbye"); peerClosed()
        default: log("ignored frame: \(f.v1.type)")
        }
    }

    private func payload(_ p: Location_Nearby_Connections_PayloadTransferFrame) throws {
        guard p.packetType == .data else { return log("payload control frame: \(p.packetType)") }
        guard p.payloadHeader.type == .bytes else { return try handleFile(p) }
        let id = p.payloadHeader.id
        var b = buffers[id] ?? Data()
        guard p.payloadChunk.offset == b.count, b.count + p.payloadChunk.body.count <= 5 << 20 else { throw QSError("bad chunk in message") }
        b += p.payloadChunk.body
        guard p.payloadChunk.flags & 1 == 1 else { buffers[id] = b; return }
        buffers[id] = nil
        if try handleBytes(id, b) { return }
        try handleShare(try Share(serializedBytes: b))
    }

    static func chunk(id: Int64, type: Location_Nearby_Connections_PayloadTransferFrame.PayloadHeader.PayloadType, total: Int64, offset: Int64, body: Data?, last: Bool) -> Offline {
        var f = Offline()
        f.version = .v1; f.v1.type = .payloadTransfer
        f.v1.payloadTransfer.packetType = .data
        f.v1.payloadTransfer.payloadHeader.id = id
        f.v1.payloadTransfer.payloadHeader.type = type
        f.v1.payloadTransfer.payloadHeader.totalSize = total
        f.v1.payloadTransfer.payloadHeader.isSensitive = false
        f.v1.payloadTransfer.payloadChunk.offset = offset
        f.v1.payloadTransfer.payloadChunk.flags = last ? 1 : 0
        if let body { f.v1.payloadTransfer.payloadChunk.body = body }
        return f
    }

    func sendShare(_ f: Share) throws {
        try sendBytes(try f.serializedData(), id: .random(in: .min ... .max))
    }

    func sendBytes(_ d: Data, id: Int64) throws {
        let n = Int64(d.count)
        try sendSecure(Self.chunk(id: id, type: .bytes, total: n, offset: 0, body: d, last: false))
        try sendSecure(Self.chunk(id: id, type: .bytes, total: n, offset: n, body: nil, last: true))
    }

    static func share(_ t: Sharing_Nearby_V1Frame.FrameType) -> Share { var f = Share(); f.version = .v1; f.v1.type = t; return f }

    func sendAccept() throws {
        var f = Offline()
        f.version = .v1; f.v1.type = .connectionResponse
        f.v1.connectionResponse.response = .accept; f.v1.connectionResponse.status = 0
        f.v1.connectionResponse.osInfo.type = .apple
        sendRaw(try f.serializedData())
    }

    func sendPairing(signature: Data?) throws {
        var f = Self.share(.pairedKeyEncryption)
        f.v1.pairedKeyEncryption.secretIDHash = .random(6)
        f.v1.pairedKeyEncryption.signedData = .random(72)
        if let signature { f.v1.pairedKeyEncryption.qrCodeHandshakeData = signature }
        try sendShare(f)
    }

    func sendPairingResult() throws { var f = Self.share(.pairedKeyResult); f.v1.pairedKeyResult.status = .unable; try sendShare(f) }

    func sendGoodbye() throws { var f = Offline(); f.version = .v1; f.v1.type = .disconnection; f.v1.disconnection = .init(); try sendSecure(f) }

    private func sendKeepAlive(ack: Bool) throws { var f = Offline(); f.version = .v1; f.v1.type = .keepAlive; f.v1.keepAlive.ack = ack; try sendSecure(f) }

    func startKeepAlive() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 10, repeating: 10)
        t.setEventHandler { [weak self] in guard let self, !self.ended else { return }; self.run { try self.sendKeepAlive(ack: false) } }
        t.resume(); keepAlive = t
    }
}
