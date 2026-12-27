import CryptoKit
import Foundation
import Network
import UniformTypeIdentifiers

/// Mac → phone.
public final class Sender: Channel, @unchecked Sendable {
    /// Keys are agreed: the PIN both screens show.
    public var paired: @Sendable (String) -> Void = { _ in }
    public var accepted: @Sendable () -> Void = {}
    private enum Step { case serverInit, response, pairing, pairingResult, consent, sending, waitingForClose }
    private var step = Step.serverInit
    private let files: [URL], link: URL?, linkID = Int64.random(in: .min ... .max), qr: QRKey?, myName: String
    private let key = P256.KeyAgreement.PrivateKey()
    private var clientInit = Data(), clientFinish = Data()
    private var queueOut: [(url: URL, id: Int64, size: Int64)] = []
    private var sent: Int64 = 0, total: Int64 = 0, began = Date()
    public var progress: @Sendable (Double) -> Void = { _ in }

    public init(to endpoint: NWEndpoint, files: [URL], link: URL? = nil, qr: QRKey?, myName: String) {
        self.link = link; self.files = files; self.qr = qr; self.myName = myName
        let tcp = NWProtocolTCP.Options(); tcp.noDelay = true; tcp.connectionTimeout = 15
        super.init(NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp)), server: false)
    }

    override func ready() throws {
        var r = Offline()
        r.version = .v1; r.v1.type = .connectionRequest
        r.v1.connectionRequest.endpointID = Discovery.randomID()
        r.v1.connectionRequest.endpointName = myName
        r.v1.connectionRequest.endpointInfo = EndpointInfo(name: myName, type: 3).data
        r.v1.connectionRequest.mediums = [.wifiLan]
        sendRaw(try r.serializedData())

        var fin = Securegcm_Ukey2ClientFinished(), m = Securegcm_Ukey2Message()
        fin.publicKey = try Self.publicKey(key)
        m.messageType = .clientFinish; m.messageData = try fin.serializedData()
        clientFinish = try m.serializedData()

        var ci = Securegcm_Ukey2ClientInit(), c = Securegcm_Ukey2ClientInit.CipherCommitment()
        ci.version = 1; ci.random = .random(32); ci.nextProtocol = "AES_256_CBC-HMAC_SHA256"
        c.handshakeCipher = .p256Sha512; c.commitment = Data(SHA512.hash(data: clientFinish))
        ci.cipherCommitments = [c]
        m = Securegcm_Ukey2Message(); m.messageType = .clientInit; m.messageData = try ci.serializedData()
        clientInit = try m.serializedData()
        sendRaw(clientInit)
        expect(15, .lost)
    }

    override func handlePlain(_ raw: Data) throws {
        if step == .serverInit {
            let m = try Securegcm_Ukey2Message(serializedBytes: raw)
            guard m.messageType == .serverInit else { throw QSError("handshake refused: \(m.messageType)") }
            let s = try Securegcm_Ukey2ServerInit(serializedBytes: m.messageData)
            guard s.version == 1, s.random.count == 32, s.handshakeCipher == .p256Sha512 else { throw QSError("handshake version not supported") }
            try derive(key, peer: try .init(serializedBytes: s.publicKey), clientInit: clientInit, serverInit: raw)
            sendRaw(clientFinish)
            try sendAccept()
            step = .response
            log("keys agreed"); paired(pin)
            return
        }
        let f = try Offline(serializedBytes: raw)
        guard f.v1.type == .connectionResponse else { return log("ignored early frame: \(f.v1.type)") }
        guard f.v1.connectionResponse.response == .accept else { throw Failure.declined }
        encrypted = true; startKeepAlive()
        try sendPairing(signature: try qr.map { try $0.signing.signature(for: authKey).rawRepresentation })
        step = .pairing
        expect(20, .lost)
    }

    override func handleShare(_ f: Share) throws {
        log("phone sent: \(f.v1.type)")
        if f.v1.type == .cancel { return end(.cancelledThere) }
        switch (step, f.v1.type) {
        case (.pairing, .pairedKeyEncryption): try sendPairingResult(); step = .pairingResult
        case (.pairingResult, .pairedKeyResult): log("pairing result: \(f.v1.pairedKeyResult.status)"); try introduce()
        case (.consent, .response):
            switch f.v1.connectionResponse.status {
            case .accept: step = .sending; accepted(); began = Date(); expect(60, .lost)
                if let link { try sendBytes(Data(link.absoluteString.utf8), id: linkID) }
                try nextFile()
            case .reject: end(.declined)
            case .notEnoughSpace: end(.noSpaceThere)
            case .timedOut: end(.noAnswer)
            default: end(.unsupported)
            }
        default: break
        }
    }

    private func introduce() throws {
        var f = Self.share(.introduction)
        for link in files {
            let u = link.resolvingSymlinksInPath() // a link's own size is only the length of its path
            var m = Sharing_Nearby_FileMetadata()
            m.name = link.lastPathComponent.replacingOccurrences(of: "[/\\\\?%*:|\"<>=]", with: "_", options: .regularExpression)
            m.size = Int64(try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            m.mimeType = UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            m.type = m.mimeType.hasPrefix("image/") ? .image : m.mimeType.hasPrefix("video/") ? .video : m.mimeType.hasPrefix("audio/") ? .audio
                : u.pathExtension.lowercased() == "apk" ? .androidApp : .unknown
            m.payloadID = .random(in: .min ... .max)
            f.v1.introduction.fileMetadata.append(m)
            queueOut.append((u, m.payloadID, m.size)); total += m.size
        }
        if let link {
            var m = Sharing_Nearby_TextMetadata()
            m.type = .url; m.textTitle = link.host ?? "Link"; m.size = Int64(link.absoluteString.utf8.count); m.payloadID = linkID
            f.v1.introduction.textMetadata = [m]
        }
        try sendShare(f)
        step = .consent
        expect(90, .noAnswer)
    }

    private func nextFile() throws {
        guard !queueOut.isEmpty else {
            // The phone hangs up when it has saved everything. Closing first could cut the end off.
            step = .waitingForClose
            let s = max(0.001, Date().timeIntervalSince(began))
            log(String(format: "all %lld bytes sent in %.2f s (%.1f MB/s)", total, s, Double(total) / s / 1e6))
            return expect(90, .lost)
        }
        let f = queueOut.removeFirst()
        try send(try FileHandle(forReadingFrom: f.url), f.id, f.size, 0)
    }

    private func send(_ h: FileHandle, _ id: Int64, _ size: Int64, _ offset: Int64) throws {
        guard offset < size else {
            guard try h.read(upToCount: 1)?.isEmpty ?? true else { throw QSError("the file changed while sending") }
            try h.close()
            try sendSecure(Self.chunk(id: id, type: .file, total: size, offset: size, body: nil, last: true)) { [weak self] in self?.run { try self?.nextFile() } }
            return
        }
        guard let d = try h.read(upToCount: Int(min(512 << 10, size - offset))), !d.isEmpty else { throw QSError("the file changed while sending") }
        try sendSecure(Self.chunk(id: id, type: .file, total: size, offset: offset, body: d, last: false)) { [weak self] in
            guard let self else { return }
            self.sent += Int64(d.count); self.progress(Double(self.sent) / Double(max(1, self.total)))
            self.expect(60, .lost)
            self.run { try self.send(h, id, size, offset + Int64(d.count)) }
        }
    }

    override func peerClosed() { step == .waitingForClose ? end(nil) : super.peerClosed() }
}
