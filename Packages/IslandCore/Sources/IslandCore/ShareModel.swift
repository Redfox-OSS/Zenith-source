import CoreGraphics
import Foundation

/// A file going to or coming from a phone, as the island shows it (ADR 0019).
public struct ShareState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable { case choose, scan, waiting, sending, sent, offer, receiving, received, failed }

    /// A device that announces its name, so it can be picked without a code.
    public struct Target: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable { case phone, tablet, computer }
        public let id: String, name: String, kind: Kind
        public init(id: String, name: String, kind: Kind) { self.id = id; self.name = name; self.kind = kind }
    }

    public var phase: Phase
    /// Who can be sent to by name, for `choose` and `scan`. Most phones hide theirs.
    public var targets: [Target] = []
    /// Still actively looking; a phone that turns up later is added all the same.
    public var searching = false
    /// The phone's name; unknown until it has scanned the code.
    public var device: String?
    /// The four digits both screens show.
    public var pin = ""
    /// The file's name, or "3 files".
    public var title = ""
    /// Its size, already written out.
    public var size = ""
    public var progress = 0.0
    public var timeLeft: String?
    public var grid: ShareGrid
    /// The file's picture. For a file on its way in there is none until it has arrived.
    public var picture: ActivityImage?
    /// Received files, to drag out.
    public var files: [URL] = []
    /// What happened, for `failed` and `received`.
    public var headline: String?
    public var detail: String?
    public var canRetry = false
    /// The local network is off for Zenith: the button opens System Settings.
    public var needsNetworkAccess = false

    public init(phase: Phase, grid: ShareGrid) { self.phase = phase; self.grid = grid }

    /// The island stays open by itself while the person has to do something: they are holding the
    /// phone, not the pointer.
    public var holdsOpen: Bool { [.choose, .scan, .waiting, .offer].contains(phase) }
    /// Nothing has been sent and no phone has answered yet.
    public var isOpenEnded: Bool { phase == .choose || phase == .scan }
}

public enum ShareAction: Sendable, Equatable { case send(to: String), showCode, showTargets, refresh, cancel, accept, decline, again, close, reveal, openNetworkSettings }

/// The square grid the card is built on. For a sent file it is the QR code itself, with the four
/// empty modules the standard asks for on every side.
public struct ShareGrid: Sendable, Equatable {
    public static let quiet = 4
    /// Squares per side, border included.
    public let side: Int
    private let dark: [Bool]

    /// `modules`: a code's modules row by row, without a border.
    public init(modules: [Bool]) {
        let n = Int(Double(modules.count).squareRoot()), side = n + 2 * Self.quiet
        var d = [Bool](repeating: false, count: side * side)
        for y in 0..<n { for x in 0..<n where modules[y * n + x] { d[(y + Self.quiet) * side + x + Self.quiet] = true } }
        self.side = side; dark = d
    }
    /// No code: a file coming in.
    public static let blank = ShareGrid(modules: [Bool](repeating: false, count: 37 * 37))

    public func isDark(_ x: Int, _ y: Int) -> Bool { dark[y * side + x] }

    /// Whether a square has turned at `progress`: from the bottom up, with a ragged edge. Never
    /// turns back as progress grows; none at 0, all at 1.
    public func hasTurned(_ x: Int, _ y: Int, progress: Double) -> Bool {
        guard progress > 0 else { return false }
        return (1 - (Double(y) + 0.5) / Double(side)) * 0.86 + Self.noise(x, y) * 0.14 <= progress
    }

    /// 0…1, the same for a square every time.
    static func noise(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663) &* 0x9E37_79B9_7F4A_7C15
        h ^= h >> 32
        return Double(h & 0xFFFF) / 65_535
    }
}

/// The grid as pictures.
public enum ShareArt {
    public enum Base: Sendable { case code, connected, blank, stopped }

    /// Pixels per square in the pictures of the code: exactly what a 4.5 pt square covers at 2x, so its edges stay sharp.
    static let squarePixels = 9

    private static func image(_ squares: Int, pixels k: Int, _ colour: (Int, Int) -> (UInt8, UInt8)) -> CGImage? { // grey, alpha (premultiplied)
        let side = squares * k
        var px = [UInt8](repeating: 0, count: side * side * 4)
        for sy in 0..<squares { for sx in 0..<squares {
            let (g, a) = colour(sx, sy)
            for y in sy * k..<(sy + 1) * k { for x in sx * k..<(sx + 1) * k {
                let i = (y * side + x) * 4
                px[i] = g; px[i + 1] = g; px[i + 2] = g; px[i + 3] = a
            } }
        } }
        guard let p = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    public static func base(_ g: ShareGrid, _ b: Base) -> CGImage? {
        image(g.side, pixels: squarePixels) { x, y in
            let d = g.isDark(x, y)
            return switch b {
            case .code: (d ? 0 : 255, 255)
            case .connected: (d ? 72 : 142, 255)
            case .stopped: (d ? 58 : 28, 255)
            case .blank: (28, 255)
            }
        }
    }
    /// Opaque where squares have turned. One pixel per square: it is remade as a file moves, and the layer scales it up unsmoothed.
    public static func mask(_ g: ShareGrid, progress: Double) -> CGImage? { image(g.side, pixels: 1) { x, y in g.hasTurned(x, y, progress: progress) ? (255, 255) : (0, 0) } }
    /// What fills the grid while the picture isn't known yet.
    public static func static_(_ g: ShareGrid) -> CGImage? { image(g.side, pixels: squarePixels) { x, y in (ShareGrid.noise(y, x) > 0.5 ? 244 : 141, 255) } }

    /// The whole thing small, for the closed island's ear.
    public static func mini(_ g: ShareGrid, base: Base, picture: CGImage?, progress: Double, pixels: Int = 60) -> CGImage? {
        guard let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        c.interpolationQuality = .none
        if let b = self.base(g, base) { c.draw(b, in: r) }
        let u = CGFloat(pixels) / CGFloat(g.side)
        for y in 0..<g.side { for x in 0..<g.side where g.hasTurned(x, y, progress: progress) { c.addRect(CGRect(x: CGFloat(x) * u, y: CGFloat(g.side - 1 - y) * u, width: u + 0.5, height: u + 0.5)) } }
        guard progress > 0 else { return c.makeImage() }
        c.clip()
        if let p = picture {
            let s = max(r.width / CGFloat(p.width), r.height / CGFloat(p.height)), w = CGFloat(p.width) * s, h = CGFloat(p.height) * s
            c.interpolationQuality = .medium; c.draw(p, in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
        } else if let n = static_(g) { c.draw(n, in: r) }
        return c.makeImage()
    }
}

public enum ShareRules {
    /// "4 s left", "3 min left", from how long the first part took. nil until there is enough to go on.
    public static func timeLeft(elapsed: Double, progress: Double) -> String? {
        guard progress > 0.01, elapsed > 0.7, progress < 1 else { return nil }
        let s = max(1, Int((elapsed / progress * (1 - progress)).rounded(.up)))
        return s < 60 ? "\(s) s left" : s < 3600 ? "\((s + 59) / 60) min left" : "\(s / 3600) h \(s % 3600 / 60) min left"
    }
    public static func kind(mimes: [String], isLink: Bool) -> String {
        guard mimes.count == 1 else { return mimes.isEmpty ? (isLink ? "a link" : "some text") : "\(mimes.count) files" }
        return mimes[0].hasPrefix("video/") ? "a video" : mimes[0].hasPrefix("image/") ? "a picture" : mimes[0].hasPrefix("audio/") ? "a sound" : "a file"
    }
}
