// A TrueType font with only some of its glyphs, which keep their numbers, so its other tables still fit.

import Foundation

enum CutFont {
    private struct Table { var tag: [UInt8], data: [UInt8] }
    private static func u16(_ d: [UInt8], _ at: Int) -> Int { Int(d[at]) << 8 | Int(d[at + 1]) }
    private static func u32(_ d: [UInt8], _ at: Int) -> Int { u16(d, at) << 16 | u16(d, at + 2) }
    private static func bytes(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: v >> $0) } }
    private static func padded(_ n: Int) -> Int { (n + 3) & ~3 }
    private static func sum(_ d: [UInt8]) -> Int {
        stride(from: 0, to: d.count, by: 4).reduce(0) { total, i in (total + (0..<4).reduce(0) { $0 << 8 | (i + $1 < d.count ? Int(d[i + $1]) : 0) }) & 0xFFFF_FFFF }
    }

    /// For the app's own files: nothing here checks for damage.
    static func make(_ file: Data, keeping glyphs: [Int]) -> Data {
        let d = [UInt8](file), count = u16(d, 4)
        var tables = (0..<count).map { i in
            let row = 12 + 16 * i, from = u32(d, row + 8)
            return Table(tag: Array(d[row..<row + 4]), data: Array(d[from..<from + u32(d, row + 12)]))
        }
        func index(_ tag: String) -> Int { tables.firstIndex { $0.tag == Array(tag.utf8) }! }
        let glyf = index("glyf"), loca = index("loca"), head = index("head"), total = u16(tables[index("maxp")].data, 4)
        let shapes = tables[glyf].data, places = tables[loca].data, long = u16(tables[head].data, 50) == 1
        func place(_ g: Int) -> Int { long ? u32(places, 4 * g) : 2 * u16(places, 2 * g) }

        // Some glyphs are made of others.
        var used: Set<Int> = [0], next = glyphs
        while let g = next.popLast() {
            guard used.insert(g).inserted, place(g + 1) > place(g), shapes[place(g)] >= 0x80 else { continue }
            var p = place(g) + 10, flags = 0x20
            while flags & 0x20 != 0 {
                flags = u16(shapes, p)
                next.append(u16(shapes, p + 2))
                p += 4 + (flags & 1 != 0 ? 4 : 2) + (flags & 8 != 0 ? 2 : flags & 0x40 != 0 ? 4 : flags & 0x80 != 0 ? 8 : 0)
            }
        }
        var kept: [UInt8] = [], at: [UInt8] = []
        for g in 0..<total {
            at += bytes(kept.count)
            guard used.contains(g) else { continue }
            kept += shapes[place(g)..<place(g + 1)]
            kept += [UInt8](repeating: 0, count: padded(kept.count) - kept.count)
        }
        at += bytes(kept.count)
        tables[glyf].data = kept
        tables[loca].data = at
        tables[head].data.replaceSubrange(50..<52, with: [0, 1])
        tables[head].data.replaceSubrange(8..<12, with: [0, 0, 0, 0])

        var out = Array(d[0..<12]), body: [UInt8] = [], start = 12 + 16 * count, headAt = 0
        for (i, t) in tables.enumerated() {
            if i == head { headAt = start }
            out += t.tag + bytes(sum(t.data)) + bytes(start) + bytes(t.data.count)
            body += t.data + [UInt8](repeating: 0, count: padded(t.data.count) - t.data.count)
            start += padded(t.data.count)
        }
        out += body
        out.replaceSubrange(headAt + 8..<headAt + 12, with: bytes(0xB1B0_AFBA - sum(out)))
        return Data(out)
    }
}
