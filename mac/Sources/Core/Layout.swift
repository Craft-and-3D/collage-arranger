// SPEC.md §1-4: pages, boxes, dividers and crops. Pure Swift, no AppKit.

import Foundation

enum LayoutMode: String, Codable, Sendable { case masonry, justified }

struct Settings: Equatable, Sendable {
    var mode = LayoutMode.masonry
    var perPage = 9
    var strips = 0
    var width = 210.0, height = 297.0
    var landscape = false
    var gap = 2.0, margin = 6.0
    var color = "#ffffff"

    var pageSize: (w: Double, h: Double) { landscape ? (height, width) : (width, height) }
    func pageCount(_ photos: Int) -> Int { max(1, (photos + perPage - 1) / perPage) }
    /// The photos on a page, as positions in the whole list.
    func range(page: Int, of photos: Int) -> Range<Int> {
        let from = min(photos, max(0, page) * perPage)
        return from..<min(photos, from + perPage)
    }

    static let sides = 50.0...1000.0, gaps = 0.0...10.0, margins = 0.0...20.0
}

struct Box: Equatable, Sendable { var x, y, w, h: Double }
struct Crop: Equatable, Sendable { var zoom = 1.0, x = 0.5, y = 0.5 }
typealias Offsets = [String: Double]

/// A border between two neighbors that can be dragged: `pos` is its middle, `cross` and
/// `span` where it starts and how long it is, `lo...hi` how far its offset can go.
struct Edge: Equatable, Identifiable, Sendable {
    var id: String
    var vertical, full: Bool
    var pos, cross, span, offset, lo, hi: Double
}

enum LayoutEngine {
    private static func half(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }

    /// Names one arrangement of one page, for its divider offsets (§3).
    static func key(_ s: Settings, ratios: [Double], page: Int) -> String {
        let size = s.pageSize
        let lengths = [size.w, size.h, s.gap, s.margin].map { half($0 * 100) }
        let shapes = ratios[s.range(page: page, of: ratios.count)].map { half($0 * 10000) }
        return ([String(page), s.mode.rawValue, String(s.perPage), String(s.strips)] + (lengths + shapes).map(String.init)).joined(separator: "|")
    }

    static func page(_ s: Settings, ratios all: [Double], page: Int, offsets: Offsets = [:]) -> (boxes: [Box], edges: [Edge]) {
        let ratios = Array(all[s.range(page: page, of: all.count)])
        guard !ratios.isEmpty else { return ([], []) }
        let rows = s.mode == .justified, size = s.pageSize, m = s.margin
        let W = (rows ? size.h : size.w) - 2 * m, H = (rows ? size.w : size.h) - 2 * m
        let a = ratios.map { rows ? $0 : 1 / $0 }
        let automatic = half((W / H * a.reduce(0, +)).squareRoot())
        let k = min(ratios.count, s.strips > 0 ? s.strips : max(1, automatic))
        var gap = min(s.gap, W / Double(2 * k), H * Double(k) / Double(2 * ratios.count))

        var strips = [(sum: Double, list: [Int])](repeating: (0, []), count: k)
        for (i, length) in a.enumerated() {
            var best = 0
            for j in strips.indices where strips[j].sum < strips[best].sum { best = j }
            strips[best].list.append(i)
            strips[best].sum += length
        }
        gap = min(gap, H / Double(2 * strips.map(\.list.count).max()!))

        var edges: [Edge] = []
        func split(_ sizes: [Double], _ base: String, cross: Double, span: Double, vertical: Bool, full: Bool) -> [(pos: Double, size: Double)] {
            func run(_ at: (Int) -> Double) -> [(pos: Double, size: Double)] {
                var start = m
                return sizes.enumerated().map { i, size in
                    let pos = start + (i > 0 ? at(i) : 0)
                    let end = start + size + (i < sizes.count - 1 ? at(i + 1) : 0)
                    start += size + gap
                    return (pos, end - pos)
                }
            }
            var cells = run { offsets[base + String($0)] ?? 0 }
            let used = cells.allSatisfy { $0.size > 0 }
            if !used { cells = run { _ in 0 } }
            for i in cells.indices.dropFirst() {
                let offset = used ? offsets[base + String(i)] ?? 0 : 0
                let least = min(8, sizes[i - 1] * 0.4, sizes[i] * 0.4)
                edges.append(Edge(id: base + String(i), vertical: vertical, full: full, pos: cells[i].pos - gap / 2, cross: cross, span: span,
                                  offset: offset, lo: offset - cells[i - 1].size + least, hi: offset + cells[i].size - least))
            }
            return cells
        }

        let bands = split([Double](repeating: (W - Double(k - 1) * gap) / Double(k), count: k), "band", cross: m, span: H, vertical: !rows, full: true)
        var boxes = [Box](repeating: Box(x: 0, y: 0, w: 0, h: 0), count: ratios.count)
        for (j, strip) in strips.enumerated() {
            let room = H - gap * Double(strip.list.count - 1)
            let cells = split(strip.list.map { room * a[$0] / strip.sum }, "cell\(j)-", cross: bands[j].pos, span: bands[j].size, vertical: rows, full: false)
            for (i, c) in zip(strip.list, cells) {
                boxes[i] = rows ? Box(x: c.pos, y: bands[j].pos, w: c.size, h: bands[j].size)
                                : Box(x: bands[j].pos, y: c.pos, w: bands[j].size, h: c.size)
            }
        }
        return (boxes, edges)
    }

    /// Where the whole photo is drawn, relative to its box (§4).
    static func frame(ratio r: Double, _ c: Crop, w: Double, h: Double) -> Box {
        let W = max(w, h * r) * c.zoom, H = W / r
        return Box(x: (w - W) * c.x, y: (h - H) * c.y, w: W, h: H)
    }
}

extension Crop {
    private static func unit(_ v: Double) -> Double { min(1, max(0, v)) }

    /// Zooms, keeping the point (u, v) of the box (0 to 1) over the same spot of the photo.
    func zoomed(to z: Double, ratio r: Double, w: Double, h: Double, u: Double = 0.5, v: Double = 0.5) -> Crop {
        let a = LayoutEngine.frame(ratio: r, self, w: w, h: h)
        var next = self
        next.zoom = min(4, max(1, (z * 100).rounded() / 100))
        let b = LayoutEngine.frame(ratio: r, next, w: w, h: h)
        next.x = b.w - w > 1e-7 ? Self.unit(((u * w - a.x) * b.w / a.w - u * w) / (b.w - w)) : 0.5
        next.y = b.h - h > 1e-7 ? Self.unit(((v * h - a.y) * b.h / a.h - v * h) / (b.h - h)) : 0.5
        return next
    }

    /// Moves the photo by (dx, dy), in the box's units.
    func moved(_ dx: Double, _ dy: Double, ratio r: Double, w: Double, h: Double) -> Crop {
        let f = LayoutEngine.frame(ratio: r, self, w: w, h: h)
        var next = self
        if f.w - w > 1e-3 { next.x = Self.unit(x - dx / (f.w - w)) }
        if f.h - h > 1e-3 { next.y = Self.unit(y - dy / (f.h - h)) }
        return next
    }
}
