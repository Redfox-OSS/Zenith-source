import CommonCrypto
import CryptoKit
import Foundation

/// The other side broke the protocol, or something on this Mac failed. For logs, not for people.
public struct QSError: Error, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ d: String) { description = d }
}

/// How a transfer ended early, in terms a person can act on.
public enum Failure: Error, Equatable, Sendable {
    case cancelledHere, cancelledThere, declined, noAnswer, noSpaceThere, noSpaceHere, unsupported
    /// The connection dropped, or was never made.
    case lost
    /// macOS keeps this app off the local network.
    case networkBlocked
    case broken(String)
}

public extension Data {
    var urlBase64: String {
        base64EncodedString().replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
    }
    init?(urlBase64 s: String) {
        var t = s.replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "-", with: "+")
        while t.count % 4 != 0 { t += "=" }
        self.init(base64Encoded: t)
    }
    static func random(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) } // SystemRandomNumberGenerator is a CSPRNG
    /// Java BigInteger bytes: no leading zeros, but one 0 when the top bit is set.
    var signedInteger: Data {
        let t = Data(drop { $0 == 0 })
        return (t.first ?? 0) & 0x80 != 0 || t.isEmpty ? Data([0]) + t : t
    }
    /// Back to a fixed 32-byte coordinate.
    var coordinate: Data { let t = Data(suffix(32)); return Data(count: 32 - t.count) + t }
}

func hkdf(_ key: Data, salt: Data, info: Data, _ n: Int = 32) -> Data {
    HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: key), salt: salt, info: info, outputByteCount: n).withUnsafeBytes { Data($0) }
}

func aesCBC(_ op: Int, key: Data, iv: Data, _ input: Data) throws -> Data {
    guard iv.count == 16 else { throw QSError("bad IV length \(iv.count)") }
    var out = Data(count: input.count + 16), n = 0
    let cap = out.count
    let st = out.withUnsafeMutableBytes { o in input.withUnsafeBytes { i in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
        CCCrypt(CCOperation(op), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), k.baseAddress, key.count,
                v.baseAddress, i.baseAddress, input.count, o.baseAddress, cap, &n) } } } }
    guard st == kCCSuccess else { throw QSError("AES error \(st)") }
    return out.prefix(n)
}

/// The key behind a Quick Share QR code.
public struct QRKey: Sendable {
    public let signing: P256.Signing.PrivateKey
    /// Two version bytes, then the compressed public key. Its first byte is 2 or 3 depending on the
    /// key; always writing 2 gives the phone the wrong key half the time.
    public let data: Data
    public init(_ k: P256.Signing.PrivateKey = .init()) { signing = k; data = Data([0, 0]) + k.publicKey.compressedRepresentation }
    public var url: String { "https://quickshare.google/qrcode#key=\(data.urlBase64)" }
    public var token: Data { Self.token(data) }
    static func token(_ d: Data) -> Data { hkdf(d, salt: Data(), info: Data("advertisingContext".utf8), 16) }
    static func nameKey(_ d: Data) -> SymmetricKey { SymmetricKey(data: hkdf(d, salt: Data(), info: Data("encryptionKey".utf8), 16)) }

    /// nil when `record` was not made from this code; otherwise the phone's name if it sent one.
    public func match(_ record: Data) -> (matched: Bool, hiddenName: String?) {
        if record == token { return (true, nil) }
        guard record.count > 28, let box = try? AES.GCM.SealedBox(combined: record),
              let n = try? AES.GCM.open(box, using: Self.nameKey(data), authenticating: token) else { return (false, nil) }
        return (true, String(data: n, encoding: .utf8))
    }
}

/// What a device says about itself in mDNS and in the connection request.
public struct EndpointInfo: Sendable {
    public var name: String?
    public var type: UInt8
    public var qr: Data?
    public init(name: String?, type: UInt8, qr: Data? = nil) { self.name = name; self.type = type; self.qr = qr }
    public init?(_ raw: Data) {
        let d = [UInt8](raw)
        guard d.count >= 17 else { return nil }
        type = (d[0] >> 1) & 7
        var o = 17
        if d[0] & 0x10 == 0 {
            guard d.count > 17, d.count >= 18 + Int(d[17]) else { return nil }
            name = String(bytes: d[18..<18 + Int(d[17])], encoding: .utf8); o = 18 + Int(d[17])
        }
        while d.count - o >= 2 {
            let t = d[o], n = Int(d[o + 1]); o += 2
            guard d.count - o >= n else { break }
            if t == 1 { qr = Data(d[o..<o + n]) }
            o += n
        }
    }
    public var data: Data {
        var d = Data([type << 1 | (name == nil ? 0x10 : 0)]) + Data.random(16)
        if let name { let n = Data(name.utf8.prefix(255)); d += Data([UInt8(n.count)]) + n }
        if let qr { d += Data([1, UInt8(qr.count)]) + qr }
        return d
    }
}
