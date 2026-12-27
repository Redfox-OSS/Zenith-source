import CoreGraphics
import IslandCore
import Testing
import Vision

/// Our codes, read back by Apple's barcode reader.
struct QRCodeTests {
    private func read(_ text: String) throws -> String? {
        let grid = ShareGrid(modules: try #require(QRCode.modules(text)))
        let r = VNDetectBarcodesRequest()
        r.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: try #require(ShareArt.base(grid, .code))).perform([r])
        return r.results?.first?.payloadStringValue
    }

    @Test func everyVersionReadsBack() throws {
        for n in [1, 14, 15, 26, 27, 42, 43, 62, 63, 84, 85, 106] {
            let t = String((0..<n).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_/#=:.".randomElement()! })
            #expect(try read(t) == t, "\(n) bytes")
        }
    }

    @Test func manyShareLinksReadBack() throws {
        for _ in 0..<60 {
            let key = String((0..<47).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_".randomElement()! })
            let link = "https://quickshare.google/qrcode#key=" + key
            #expect(QRCode.modules(link)?.count == 37 * 37) // the size the card is built for
            #expect(try read(link) == link)
        }
    }

    @Test func tooLongIsRefused() { #expect(QRCode.modules(String(repeating: "a", count: 107)) == nil) }
}
