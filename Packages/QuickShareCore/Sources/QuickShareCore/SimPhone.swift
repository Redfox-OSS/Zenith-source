import CryptoKit
import Foundation
import Network

/// A stand-in phone for testing without one: scans the code, advertises hidden, accepts and saves.
public final class SimPhone: Channel, @unchecked Sendable {
    public enum Answer: String { case accept, reject, full, vanish }
    private var answer = Answer.accept
    private let key = P256.KeyAgreement.PrivateKey(), qrData: Data, dir: URL
    private var step = 0, clientInit = Data(), serverInit = Data(), commitment = Data()
    private var open: [Int64: (name: String, size: Int64, got: Int64, h: FileHandle)] = [:]
    private var links = Set<Int64>()
    nonisolated(unsafe) private static var listener: NWListener?, live: SimPhone?

    public static func run(qrURL: String, hidden: Bool, dir: URL, answer: Answer = .accept, log: @escaping @Sendable (String) -> Void, finished: @escaping @Sendable (Failure?) -> Void) throws {
        guard let k = qrURL.components(separatedBy: "#key=").last.flatMap({ Data(urlBase64: $0) }) else { throw QSError("bad QR link") }
        let token = QRKey.token(k)
        let rec = hidden ? try AES.GCM.seal(Data("Pretend S23".utf8), using: QRKey.nameKey(k), authenticating: token).combined! : token
        let l = try NWListener(using: .tcp)
        // Advertise with no QR record first, then update it: the order a phone already on the network uses.
        func service(_ qr: Data?) -> NWListener.Service {
            NWListener.Service(name: name, type: Discovery.type, txtRecord: NWTXTRecord(["n": EndpointInfo(name: hidden ? nil : "Pretend S23", type: 1, qr: qr).data.urlBase64]))
        }
        let name = Discovery.serviceName()
        l.service = service(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { log("scanned the code"); l.service = service(rec) }
        l.newConnectionHandler = { c in let p = SimPhone(c, qr: k, dir: dir); p.answer = answer; p.log = log; p.finished = finished; live = p; p.start() }
        l.start(queue: .main); listener = l
    }

    /// A phone that shows its name and has scanned nothing.
    public static func runVisible(name: String, dir: URL, answer: Answer = .accept, log: @escaping @Sendable (String) -> Void, finished: @escaping @Sendable (Failure?) -> Void) throws {
        let l = try NWListener(using: .tcp)
        l.service = .init(name: Discovery.serviceName(), type: Discovery.type, txtRecord: NWTXTRecord(["n": EndpointInfo(name: name, type: 1).data.urlBase64]))
        l.newConnectionHandler = { c in let p = SimPhone(c, qr: Data(), dir: dir); p.answer = answer; p.log = log; p.finished = finished; live = p; p.start() }
        l.start(queue: .main); listener = l
    }

    private init(_ c: NWConnection, qr: Data, dir: URL) { qrData = qr; self.dir = dir; super.init(c, server: true) }

    override func handlePlain(_ raw: Data) throws {
        step += 1
        switch step {
        case 1:
            let f = try Offline(serializedBytes: raw)
            guard f.v1.type == .connectionRequest, let i = EndpointInfo(f.v1.connectionRequest.endpointInfo) else { throw QSError("bad request") }
            log("request from \(i.name ?? "?"), type \(i.type)")
        case 2:
            clientInit = raw
            let ci = try Securegcm_Ukey2ClientInit(serializedBytes: try Securegcm_Ukey2Message(serializedBytes: raw).messageData)
            commitment = ci.cipherCommitments[0].commitment
            var s = Securegcm_Ukey2ServerInit(), m = Securegcm_Ukey2Message()
            s.version = 1; s.random = .random(32); s.handshakeCipher = .p256Sha512; s.publicKey = try Self.publicKey(key)
            m.messageType = .serverInit; m.messageData = try s.serializedData()
            serverInit = try m.serializedData(); sendRaw(serverInit)
        case 3:
            guard Data(SHA512.hash(data: raw)) == commitment else { throw QSError("commitment is wrong") }
            let fin = try Securegcm_Ukey2ClientFinished(serializedBytes: try Securegcm_Ukey2Message(serializedBytes: raw).messageData)
            try derive(key, peer: try .init(serializedBytes: fin.publicKey), clientInit: clientInit, serverInit: serverInit)
            log("PIN \(pin)"); try sendAccept()
        default: encrypted = true; expect(30, .lost); try sendPairing(signature: nil)
        }
    }

    override func handleShare(_ f: Share) throws {
        switch f.v1.type {
        case .pairedKeyEncryption:
            guard !qrData.isEmpty else { return try sendPairingResult() }
            // Decompress the key exactly as it stands in the code, as a phone does.
            let pub = try P256.Signing.PublicKey(compressedRepresentation: qrData.dropFirst(2))
            let ok = (try? P256.Signing.ECDSASignature(rawRepresentation: f.v1.pairedKeyEncryption.qrCodeHandshakeData)).map { pub.isValidSignature($0, for: authKey) } ?? false
            guard ok else { throw QSError("QR signature is wrong") }
            log("QR signature is valid"); try sendPairingResult()
        case .introduction:
            for m in f.v1.introduction.fileMetadata {
                let u = dir.appendingPathComponent((m.name as NSString).lastPathComponent)
                FileManager.default.createFile(atPath: u.path, contents: nil)
                open[m.payloadID] = (m.name, m.size, 0, try FileHandle(forWritingTo: u))
                log("offered \(m.name), \(m.size) bytes, \(m.mimeType)")
            }
            for t in f.v1.introduction.textMetadata { links.insert(t.payloadID); log("offered a link, \(t.size) bytes") }
            var r = Self.share(.response); r.v1.connectionResponse.status = answer == .reject ? .reject : answer == .full ? .notEnoughSpace : .accept; try sendShare(r)
        default: break
        }
    }

    override func handleBytes(_ id: Int64, _ d: Data) throws -> Bool {
        guard links.remove(id) != nil else { return false }
        try d.write(to: dir.appendingPathComponent("link.txt")); log("got link")
        try finishIfDone(); return true
    }

    private func finishIfDone() throws { if open.isEmpty, links.isEmpty { try sendGoodbye(); end(nil) } }

    override func handleFile(_ p: Location_Nearby_Connections_PayloadTransferFrame) throws {
        guard var f = open[p.payloadHeader.id] else { throw QSError("unknown file") }
        guard p.payloadChunk.offset == f.got else { throw QSError("chunk out of order") }
        if answer == .vanish, f.got > 1_000_000 { conn.forceCancel(); return end(.lost) }
        try f.h.write(contentsOf: p.payloadChunk.body); f.got += Int64(p.payloadChunk.body.count)
        open[p.payloadHeader.id] = f
        guard p.payloadChunk.flags & 1 == 1 else { return }
        guard f.got == f.size else { throw QSError("\(f.name) is short: \(f.got) of \(f.size)") }
        try f.h.close(); open[p.payloadHeader.id] = nil; log("saved \(f.name)")
        try finishIfDone()
    }
}
