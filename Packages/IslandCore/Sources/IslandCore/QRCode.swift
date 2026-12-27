import Foundation

/// QR codes for short links (ISO/IEC 18004: byte mode, error correction M, versions 1 to 6, up to 106 bytes).
/// Core Image can make them too, but loading it keeps 5 MB in memory for a 37-square grid.
public enum QRCode {
    /// Error correction bytes per block, blocks, data bytes per block, for versions 1…6 at level M.
    private static let versions = [(10, 1, 16), (16, 1, 28), (26, 1, 44), (18, 2, 32), (24, 2, 43), (16, 4, 27)]

    /// Modules row by row, without a border; nil when `text` is too long.
    public static func modules(_ text: String) -> [Bool]? {
        let bytes = Array(text.utf8)
        guard let v = versions.firstIndex(where: { bytes.count + 2 <= $0.1 * $0.2 }) else { return nil }
        let (ec, blocks, per) = versions[v], capacity = blocks * per, n = 21 + 4 * v

        // Mode, length, the bytes, then padding.
        var bits: [Bool] = []
        func put(_ value: Int, _ count: Int) { for i in (0..<count).reversed() { bits.append(value >> i & 1 == 1) } }
        put(0b0100, 4); put(bytes.count, 8); bytes.forEach { put(Int($0), 8) }
        put(0, min(4, capacity * 8 - bits.count))
        while bits.count % 8 != 0 { bits.append(false) }
        var data = stride(from: 0, to: bits.count, by: 8).map { i in bits[i..<i + 8].reduce(UInt8(0)) { $0 << 1 | ($1 ? 1 : 0) } }
        var pad: UInt8 = 0xEC
        while data.count < capacity { data.append(pad); pad ^= 0xEC ^ 0x11 }

        // Blocks are interleaved, so damage in one place is shared between them.
        let parts = (0..<blocks).map { Array(data[$0 * per..<($0 + 1) * per]) }, checks = parts.map { remainder($0, ec) }
        let stream = (0..<per).flatMap { i in parts.map { $0[i] } } + (0..<ec).flatMap { i in checks.map { $0[i] } }

        var grid = [Bool](repeating: false, count: n * n), fixed = grid
        func set(_ x: Int, _ y: Int, _ dark: Bool) { grid[y * n + x] = dark; fixed[y * n + x] = true }
        for (cx, cy) in [(3, 3), (n - 4, 3), (3, n - 4)] { // finders with their light border
            for dy in -4...4 { for dx in -4...4 where (0..<n).contains(cx + dx) && (0..<n).contains(cy + dy) {
                let r = max(abs(dx), abs(dy)); set(cx + dx, cy + dy, r != 2 && r != 4)
            } }
        }
        if v > 0 { let c = n - 7; for dy in -2...2 { for dx in -2...2 { set(c + dx, c + dy, max(abs(dx), abs(dy)) != 1) } } }
        for i in 8..<n - 8 { set(i, 6, i % 2 == 0); set(6, i, i % 2 == 0) }
        func format(_ mask: Int) { // level M is 00
            var r = mask
            for _ in 0..<10 { r = r << 1 ^ (r >> 9) * 0x537 }
            let f = (mask << 10 | r) ^ 0x5412
            func bit(_ i: Int) -> Bool { f >> i & 1 == 1 }
            for i in 0...5 { set(8, i, bit(i)) }
            set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8))
            for i in 9..<15 { set(14 - i, 8, bit(i)) }
            for i in 0..<8 { set(n - 1 - i, 8, bit(i)) }
            for i in 8..<15 { set(8, n - 15 + i, bit(i)) }
            set(8, n - 8, true)
        }
        format(0)

        // The bits run up and down in pairs of columns from the right, around what is already there.
        var i = 0, right = n - 1
        while right > 0 {
            if right == 6 { right = 5 }
            for step in 0..<n { for x in [right, right - 1] {
                let y = (right + 1) & 2 == 0 ? n - 1 - step : step
                guard !fixed[y * n + x] else { continue }
                if i < stream.count * 8 { grid[y * n + x] = stream[i >> 3] >> (7 - UInt8(i & 7)) & 1 == 1 }
                i += 1
            } }
            right -= 2
        }

        // Of the eight masks, the one that looks least like a finder and has the fewest big plain areas.
        let plain = grid
        var best: ([Bool], Int)?
        for mask in 0..<8 {
            grid = plain
            for y in 0..<n { for x in 0..<n where !fixed[y * n + x] && flips(mask, x, y) { grid[y * n + x].toggle() } }
            format(mask)
            let p = penalty(grid, n)
            if best == nil || p < best!.1 { best = (grid, p) }
        }
        return best?.0
    }

    private static func flips(_ mask: Int, _ x: Int, _ y: Int) -> Bool {
        switch mask {
        case 0: (x + y) % 2 == 0
        case 1: y % 2 == 0
        case 2: x % 3 == 0
        case 3: (x + y) % 3 == 0
        case 4: (x / 3 + y / 2) % 2 == 0
        case 5: x * y % 2 + x * y % 3 == 0
        case 6: (x * y % 2 + x * y % 3) % 2 == 0
        default: ((x + y) % 2 + x * y % 3) % 2 == 0
        }
    }

    private static func penalty(_ g: [Bool], _ n: Int) -> Int {
        var p = 0
        let finder: [[Bool]] = [[true, false, true, true, true, false, true, false, false, false, false], [false, false, false, false, true, false, true, true, true, false, true]]
        for line in 0..<n { for across in [true, false] {
            let row = (0..<n).map { across ? g[line * n + $0] : g[$0 * n + line] }
            var run = 1
            for i in 1...n {
                if i < n, row[i] == row[i - 1] { run += 1 } else { if run >= 5 { p += run - 2 }; run = 1 }
            }
            for i in 0...n - 11 where finder.contains(Array(row[i..<i + 11])) { p += 40 }
        } }
        for y in 0..<n - 1 { for x in 0..<n - 1 { let c = g[y * n + x]; if g[y * n + x + 1] == c, g[(y + 1) * n + x] == c, g[(y + 1) * n + x + 1] == c { p += 3 } } }
        return p + abs(g.count(where: { $0 }) * 20 - n * n * 10) / (n * n) * 10
    }

    /// Reed–Solomon check bytes.
    private static func remainder(_ data: [UInt8], _ count: Int) -> [UInt8] {
        func times(_ a: UInt8, _ b: UInt8) -> UInt8 {
            var r = 0
            for i in (0..<8).reversed() { r = r << 1 ^ (r >> 7) * 0x11D; r ^= Int(b >> UInt8(i) & 1) * Int(a) }
            return UInt8(r)
        }
        var divisor = [UInt8](repeating: 0, count: count), root: UInt8 = 1
        divisor[count - 1] = 1
        for _ in 0..<count {
            for j in 0..<count { divisor[j] = times(divisor[j], root); if j + 1 < count { divisor[j] ^= divisor[j + 1] } }
            root = times(root, 2)
        }
        var r = [UInt8](repeating: 0, count: count)
        for b in data { let f = b ^ r.removeFirst(); r.append(0); for j in 0..<count { r[j] ^= times(divisor[j], f) } }
        return r
    }
}
