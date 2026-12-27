import CoreServices
import CryptoKit
import Foundation
import Network

/// What a phone wants to send. Only names, sizes and kinds exist before the person accepts.
public struct Offer: Equatable, Sendable {
    public struct File: Equatable, Sendable { public let name: String, size: Int64, mime: String }
    public enum Text: Equatable, Sendable { case link, text }
    public let device: String?, pin: String, files: [File], text: Text?
    public var total: Int64 { files.reduce(0) { $0 + $1.size } }
    /// For previews.
    public static let sample = Offer(device: "dèbz S23", pin: "4522", files: [.init(name: "Miho sunset.mov", size: 48_200_000, mime: "video/quicktime")], text: nil)
}

/// Phone → Mac. Nothing is written before `accept`, and a file appears under its name only when it is whole.
public final class Receiver: Channel, @unchecked Sendable {
    public var offered: @Sendable (Offer) -> Void = { _ in }
    public var progress: @Sendable (Double) -> Void = { _ in }
    public private(set) var saved: [URL] = []
    public private(set) var text: String?
    /// Free bytes at a folder; replaced in tests.
    public var freeSpace: (URL) -> Int64 = {
        (try? $0.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max
    }

    private enum Step { case request, clientInit, clientFinish, response, pairing, pairingResult, introduction, asking, receiving, done }
    private struct Incoming { let name: String, size: Int64; var got: Int64 = 0, part: URL, handle: FileHandle }
    private var step = Step.request
    private let key = P256.KeyAgreement.PrivateKey()
    private var clientInit = Data(), serverInit = Data(), commitment = Data()
    private var device: String?, offer: Offer?
    private var wanted: [Int64: Offer.File] = [:], open: [Int64: Incoming] = [:], textID: Int64?
    private var folder = URL(fileURLWithPath: "/"), got: Int64 = 0

    public init(_ c: NWConnection) { super.init(c, server: true) }

    override func handlePlain(_ raw: Data) throws {
        switch step {
        case .request:
            let f = try Offline(serializedBytes: raw)
            guard f.v1.type == .connectionRequest, let i = EndpointInfo(f.v1.connectionRequest.endpointInfo) else { throw QSError("not a connection request") }
            device = i.name; step = .clientInit
            expect(15, .lost)
        case .clientInit:
            let m = try Securegcm_Ukey2Message(serializedBytes: raw)
            let ci = try Securegcm_Ukey2ClientInit(serializedBytes: m.messageData)
            guard m.messageType == .clientInit, ci.version == 1, ci.random.count == 32, ci.nextProtocol == "AES_256_CBC-HMAC_SHA256",
                  let c = ci.cipherCommitments.first(where: { $0.handshakeCipher == .p256Sha512 }) else { throw QSError("handshake not supported") }
            clientInit = raw; commitment = c.commitment
            var s = Securegcm_Ukey2ServerInit(), r = Securegcm_Ukey2Message()
            s.version = 1; s.random = .random(32); s.handshakeCipher = .p256Sha512; s.publicKey = try Self.publicKey(key)
            r.messageType = .serverInit; r.messageData = try s.serializedData()
            serverInit = try r.serializedData(); sendRaw(serverInit); step = .clientFinish
        case .clientFinish:
            let m = try Securegcm_Ukey2Message(serializedBytes: raw)
            // The commitment stops a machine in the middle from choosing its key after seeing ours.
            guard m.messageType == .clientFinish, Data(SHA512.hash(data: raw)) == commitment else { throw QSError("commitment is wrong") }
            let fin = try Securegcm_Ukey2ClientFinished(serializedBytes: m.messageData)
            try derive(key, peer: try .init(serializedBytes: fin.publicKey), clientInit: clientInit, serverInit: serverInit)
            step = .response
        default:
            let f = try Offline(serializedBytes: raw)
            guard f.v1.type == .connectionResponse else { return log("ignored early frame: \(f.v1.type)") }
            guard f.v1.connectionResponse.response == .accept else { throw Failure.cancelledThere }
            try sendAccept()
            encrypted = true; startKeepAlive()
            try sendPairing(signature: nil); step = .pairing
        }
    }

    override func handleShare(_ f: Share) throws {
        if f.v1.type == .cancel { return end(.cancelledThere) }
        switch (step, f.v1.type) {
        case (.pairing, .pairedKeyEncryption): try sendPairingResult(); step = .pairingResult
        case (.pairingResult, .pairedKeyResult): step = .introduction
        case (.introduction, .introduction): try introduction(f.v1.introduction)
        default: log("ignored: \(f.v1.type)")
        }
    }

    private func introduction(_ i: Sharing_Nearby_IntroductionFrame) throws {
        for m in i.fileMetadata {
            guard m.size >= 0, wanted[m.payloadID] == nil else { throw QSError("bad file list") }
            wanted[m.payloadID] = .init(name: Self.safeName(m.name), size: m.size, mime: m.mimeType)
        }
        guard wanted.values.reduce(into: (0 as Int64, false), { let r = $0.0.addingReportingOverflow($1.size); $0 = (r.partialValue, $0.1 || r.overflow) }).1 == false else { throw QSError("sizes overflow") }
        var kind: Offer.Text?
        if wanted.isEmpty, let t = i.textMetadata.first { textID = t.payloadID; kind = t.type == .url ? .link : .text }
        guard !wanted.isEmpty || kind != nil else { try respond(.unsupportedAttachmentType); return end(.unsupported) }
        let o = Offer(device: device, pin: pin, files: i.fileMetadata.map { wanted[$0.payloadID]! }, text: kind)
        offer = o; step = .asking
        expect(120, .noAnswer) // phones give up on their own before this
        offered(o)
    }

    private func respond(_ s: Sharing_Nearby_ConnectionResponseFrame.Status) throws {
        var r = Self.share(.response); r.v1.connectionResponse.status = s; try sendShare(r)
    }

    public func decline() {
        queue.async { [self] in guard step == .asking, !ended else { return }; run { try respond(.reject); end(.cancelledHere) } }
    }

    public func accept(into dir: URL) {
        queue.async { [self] in
            guard step == .asking, !ended, let offer else { return }
            run {
                guard freeSpace(dir) > offer.total + 50_000_000 else { try respond(.notEnoughSpace); return end(.noSpaceHere) }
                folder = dir
                for (id, f) in wanted {
                    let part = dir.appendingPathComponent(".\(UUID().uuidString).part")
                    let fd = Darwin.open(part.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
                    guard fd >= 0 else { throw QSError("can't write in \(dir.path): \(String(cString: strerror(errno)))") }
                    open[id] = Incoming(name: f.name, size: f.size, part: part, handle: FileHandle(fileDescriptor: fd, closeOnDealloc: true))
                }
                step = .receiving; expect(60, .lost)
                try respond(.accept)
            }
        }
    }

    override func handleFile(_ p: Location_Nearby_Connections_PayloadTransferFrame) throws {
        try write(p.payloadHeader.id, p.payloadChunk.body, at: p.payloadChunk.offset, last: p.payloadChunk.flags & 1 == 1)
    }

    override func handleBytes(_ id: Int64, _ d: Data) throws -> Bool {
        if step == .receiving, id == textID {
            guard let s = String(data: d, encoding: .utf8) else { throw QSError("text is not UTF-8") }
            text = s; finish(); return true
        }
        guard open[id] != nil else { return false } // small files can come as one message
        try write(id, d, at: 0, last: true); return true
    }

    private func write(_ id: Int64, _ d: Data, at offset: Int64, last: Bool) throws {
        guard step == .receiving, var f = open[id] else { throw QSError("a file nobody asked for") }
        guard offset == f.got, f.got + Int64(d.count) <= f.size else { throw QSError("\(f.name): chunk doesn't fit") }
        if !d.isEmpty { try f.handle.write(contentsOf: d) }
        f.got += Int64(d.count); got += Int64(d.count); open[id] = f
        expect(60, .lost)
        progress(Double(got) / Double(max(1, offer?.total ?? 1)))
        guard last else { return }
        guard f.got == f.size else { throw QSError("\(f.name) is short: \(f.got) of \(f.size)") }
        try f.handle.close(); open[id] = nil
        saved.append(try Self.place(f.part, as: f.name, in: folder))
        if open.isEmpty { finish() }
    }

    private func finish() { step = .done; try? sendGoodbye(); end(nil) }

    override func end(_ error: Failure?) {
        if !ended { for f in open.values { try? f.handle.close(); try? FileManager.default.removeItem(at: f.part) }; open = [:] }
        super.end(error)
    }

    // MARK: Names

    /// Shown by macOS when a received app is first opened.
    nonisolated(unsafe) public static var agentName = "Quick Share"

    /// A name from another device, made safe: no folders, no hidden files, no control characters.
    static func safeName(_ s: String) -> String {
        let bad = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
        var n = String(String.UnicodeScalarView(s.unicodeScalars.map { bad.contains($0) ? "_" : $0 }))
        n = String(n.drop { $0 == "." || $0 == " " })
        let ext = (n as NSString).pathExtension, limit = 200
        if n.utf8.count > limit {
            var stem = (n as NSString).deletingPathExtension
            while stem.utf8.count + ext.utf8.count + 1 > limit, !stem.isEmpty { stem.removeLast() }
            n = ext.isEmpty || stem.isEmpty ? String(n.prefix(50)) : "\(stem).\(ext)"
        }
        return n.isEmpty ? "File" : n
    }

    /// Gives a finished file its name, without ever replacing one that is there, and marks it as downloaded.
    static func place(_ part: URL, as name: String, in dir: URL) throws -> URL {
        var v = URLResourceValues(), part = part
        v.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload, kLSQuarantineAgentNameKey as String: agentName]
        try? part.setResourceValues(v)
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        for n in 1...9999 {
            let u = dir.appendingPathComponent(n == 1 ? name : ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            if renamex_np(part.path, u.path, UInt32(RENAME_EXCL)) == 0 { return u }
            guard errno == EEXIST else { // no exclusive rename on this disk
                if errno == ENOTSUP, !FileManager.default.fileExists(atPath: u.path) { try FileManager.default.moveItem(at: part, to: u); return u }
                throw QSError("can't save \(name): \(String(cString: strerror(errno)))")
            }
        }
        throw QSError("too many files called \(name)")
    }
}

/// Makes this Mac show up on phones, and hands over the connections they make.
/// Used from the main queue; its callbacks arrive there too.
public final class Advertiser: @unchecked Sendable {
    /// Our own entry on the network; another app on this Mac can use the same name.
    public let id = Discovery.serviceName()
    private var listener: NWListener?, name = "", wanted = false
    private var retry: DispatchWorkItem?
    public var connection: @Sendable (Receiver) -> Void = { _ in }
    public var problem: @Sendable (Failure) -> Void = { _ in }
    public var ready: @Sendable (UInt16) -> Void = { _ in }
    public var log: @Sendable (String) -> Void = { _ in }
    public init() {}

    public func start(name: String) { self.name = name; wanted = true; restart() }
    public func stop() { wanted = false; retry?.cancel(); listener?.cancel(); listener = nil }

    /// Also for after sleep or a change of network, when the old announcement may be gone.
    public func restart() {
        retry?.cancel(); listener?.stateUpdateHandler = nil; listener?.cancel(); listener = nil
        guard wanted else { return }
        do {
            let l = try NWListener(using: .tcp)
            l.service = .init(name: id, type: Discovery.type, txtRecord: NWTXTRecord(["n": EndpointInfo(name: name, type: 3).data.urlBase64]))
            l.newConnectionHandler = { [weak self] c in self?.connection(Receiver(c)) }
            l.stateUpdateHandler = { [weak self, weak l] s in
                guard let self else { return }
                switch s {
                case .ready: self.log("visible on port \(l?.port?.rawValue ?? 0)"); self.ready(l?.port?.rawValue ?? 0)
                case .waiting(let e): if e == .dns(-65570) { self.problem(.networkBlocked) }
                case .failed(let e): self.log("listener failed: \(e)"); if e == .dns(-65570) { self.problem(.networkBlocked) }; self.later()
                default: break
                }
            }
            l.start(queue: .main); listener = l
        } catch { log("listener: \(error)"); later() }
    }

    private func later() {
        let w = DispatchWorkItem { [weak self] in self?.restart() }
        retry = w; DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }
}
