// SPEC.md §1-4: sheets, boxes, dividers and crops. Pure Swift, no AppKit.

import Foundation

enum LayoutMode: String, Codable, Sendable, CaseIterable {
    case masonry, justified, grid, lanes, places
    static let flows: [LayoutMode] = [.masonry, .justified, .grid, .lanes]
}
enum TextFont: String, Codable, Sendable, CaseIterable { case sans, serif, hand }

/// One sheet's layout. `perPage` and `strips` belong to the flowing modes, `places` to `.places`.
struct SheetLayout: Equatable, Sendable {
    var mode = LayoutMode.masonry
    var perPage = 9
    var strips = 0
    var places = ""

    var arrangement: Arrangement? { mode == .places ? Arrangement.named(places) : nil }
    var capacity: Int { arrangement?.cells.count ?? perPage }
}

/// A set arrangement from layouts.json, with each letter's rectangle worked out.
struct Arrangement: Identifiable, Sendable {
    struct Cell: Equatable, Sendable { var columns, rows: Range<Int> }
    let id, name: String
    let areas: [String]
    let columns, rows: Int
    let cells: [Cell]

    private struct Entry: Decodable { var id, name: String, areas: [String] }
    /// Where layouts.json and fonts/ are: the app's resources; the tests point it at the repository.
    nonisolated(unsafe) static var folder = Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")

    static let all: [Arrangement] = {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("layouts.json")), let list = try? JSONDecoder().decode([Entry].self, from: data)
        else { fatalError("layouts.json is missing from the app") }
        return list.map(Arrangement.init)
    }()
    static func named(_ id: String) -> Arrangement? { all.first { $0.id == id } }

    private init(_ e: Entry) {
        let grid = e.areas.map { $0.split(separator: " ").map(String.init) }
        var found: [String: Cell] = [:]
        for (r, row) in grid.enumerated() {
            for (c, letter) in row.enumerated() {
                let old = found[letter]
                found[letter] = Cell(columns: min(old?.columns.lowerBound ?? c, c)..<max(old?.columns.upperBound ?? 0, c + 1),
                                     rows: min(old?.rows.lowerBound ?? r, r)..<max(old?.rows.upperBound ?? 0, r + 1))
            }
        }
        (id, name, areas, columns, rows) = (e.id, e.name, e.areas, grid[0].count, grid.count)
        cells = found.sorted { $0.key < $1.key }.map(\.value)
    }
}

struct CaptionStyle: Equatable, Codable, Sendable {
    var font = TextFont.sans
    var size = 9.0
    var color = "#333333"
}

/// A layout for every so many sheets, in place of the usual one.
struct Alternating: Equatable, Sendable {
    var every: Int
    var layout: SheetLayout
}

struct Settings: Equatable, Sendable {
    /// Every sheet that has no other.
    var base = SheetLayout()
    var alternating: [Alternating] = []
    /// Sheets with a layout of their own, by number from 0.
    var own: [Int: SheetLayout] = [:]
    var width = 210.0, height = 297.0
    var landscape = false
    var gap = 2.0, margin = 6.0
    var color = "#ffffff"
    var captions = CaptionStyle()

    var pageSize: (w: Double, h: Double) { landscape ? (height, width) : (width, height) }
    /// The alternating layout due on a sheet: the rarer one where several meet, and of equal ones the last.
    func alternate(_ page: Int) -> Alternating? {
        alternating.filter { (page + 1) % $0.every == 0 }.reduce(nil) { best, a in best.map { $0.every > a.every } == true ? best : a }
    }
    func layout(_ page: Int) -> SheetLayout { own[page] ?? alternate(page)?.layout ?? base }

    /// The items on each sheet, as positions in the whole list.
    func sheets(_ items: Int) -> [Range<Int>] { Self.sheets(items, layout: layout) }
    static func sheets(_ items: Int, layout: (Int) -> SheetLayout) -> [Range<Int>] {
        var out: [Range<Int>] = [], at = 0
        repeat {
            let to = min(items, at + layout(out.count).capacity)
            out.append(at..<to)
            at = to
        } while at < items
        return out
    }

    static let every = 2...100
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

/// One sheet's boxes, and how they came to be (for the HTML export's CSS grid).
struct Plan: Equatable, Sendable {
    var boxes: [Box] = []
    var edges: [Edge] = []
    var gap = 0.0
    /// The items of each column or row; empty for places.
    var strips: [[Int]] = []
    /// Places: the sizes of the columns and rows.
    var columns: [Double] = [], rows: [Double] = []
}

enum LayoutEngine {
    private static func half(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }

    /// Names one arrangement of one sheet, for its divider offsets (§3).
    static func key(_ s: Settings, ratios: [Double], page: Int) -> String {
        let size = s.pageSize, l = s.layout(page)
        let lengths = [size.w, size.h, s.gap, s.margin].map { half($0 * 100) }, shapes = ratios.map { half($0 * 10000) }
        let places = l.mode == .places
        return ([String(page), places ? "places:\(l.places)" : l.mode.rawValue, String(l.capacity), String(places ? 0 : l.strips)] + (lengths + shapes).map(String.init)).joined(separator: "|")
    }

    private struct Track { var from, to: Double; var size: Double { to - from } }
    private struct Strip { var sum = 0.0, list: [Int] = [] }

    /// Each item goes to the strip that is shortest so far.
    private static func deal(_ a: [Double], _ k: Int) -> [Strip] {
        var strips = [Strip](repeating: Strip(), count: k)
        for (i, length) in a.enumerated() {
            var best = 0
            for j in strips.indices where strips[j].sum < strips[best].sum { best = j }
            strips[best].list.append(i)
            strips[best].sum += length
        }
        return strips
    }

    /// Lays sizes end to end from `start`. The offsets move their boundaries, unless that
    /// leaves a track without a size. `edge` describes the border before track `i`, if it has one.
    private static func lay(_ sizes: [Double], gap: Double, from start: Double, offsets: Offsets, name: String, into edges: inout [Edge],
                            edge: (Int) -> (vertical: Bool, full: Bool, cross: Double, span: Double)?) -> [Track] {
        func run(_ at: (Int) -> Double) -> [Track] {
            var pos = start
            return sizes.enumerated().map { i, size in
                defer { pos += size + gap }
                return Track(from: pos + (i > 0 ? at(i) : 0), to: pos + size + (i < sizes.count - 1 ? at(i + 1) : 0))
            }
        }
        var tracks = run { offsets[name + String($0)] ?? 0 }
        let used = tracks.allSatisfy { $0.size > 0 }
        if !used { tracks = run { _ in 0 } }
        for i in tracks.indices.dropFirst() {
            guard let e = edge(i) else { continue }
            let offset = used ? offsets[name + String(i)] ?? 0 : 0, least = min(8, sizes[i - 1] * 0.4, sizes[i] * 0.4)
            edges.append(Edge(id: name + String(i), vertical: e.vertical, full: e.full, pos: tracks[i].from - gap / 2, cross: e.cross, span: e.span,
                              offset: offset, lo: offset - tracks[i - 1].size + least, hi: offset + tracks[i].size - least))
        }
        return tracks
    }

    /// One sheet with items of these shapes.
    static func plan(_ s: Settings, _ l: SheetLayout, ratios: [Double], offsets: Offsets = [:]) -> Plan {
        guard !ratios.isEmpty else { return Plan() }
        if let a = l.arrangement { return places(s, a, count: ratios.count, offsets: offsets) }
        return l.mode == .lanes ? lanes(s, l, ratios: ratios) : strips(s, l, ratios: ratios, offsets: offsets)
    }

    private static func strips(_ s: Settings, _ l: SheetLayout, ratios: [Double], offsets: Offsets) -> Plan {
        let rows = l.mode != .masonry, size = s.pageSize, m = s.margin, n = ratios.count
        let W = (rows ? size.h : size.w) - 2 * m, H = (rows ? size.w : size.h) - 2 * m
        let a = l.mode == .grid ? [Double](repeating: 1, count: n) : ratios.map { rows ? $0 : 1 / $0 }
        let strips: [Strip]
        if l.mode == .grid {
            // Here H is the sheet's width.
            let columns = min(n, l.strips > 0 ? l.strips : max(1, half((Double(n) * H / W).squareRoot()))), k = (n + columns - 1) / columns
            var at = 0
            strips = (0..<k).map { j in
                let count = n / k + (j < n % k ? 1 : 0)
                defer { at += count }
                return Strip(sum: Double(count), list: Array(at..<(at + count)))
            }
        } else {
            strips = deal(a, min(n, l.strips > 0 ? l.strips : max(1, half((W / H * a.reduce(0, +)).squareRoot()))))
        }
        let k = Double(strips.count), most = Double(strips.map(\.list.count).max()!)
        var plan = Plan()
        plan.gap = min(s.gap, W / (2 * k), H * k / Double(2 * n), H / (2 * most))
        plan.strips = strips.map(\.list)
        let gap = plan.gap
        let bands = lay([Double](repeating: (W - (k - 1) * gap) / k, count: strips.count), gap: gap, from: m, offsets: offsets, name: "band", into: &plan.edges) { _ in (!rows, true, m, H) }
        plan.boxes = [Box](repeating: Box(x: 0, y: 0, w: 0, h: 0), count: n)
        for (j, strip) in strips.enumerated() {
            let room = H - gap * Double(strip.list.count - 1), band = bands[j]
            let cells = lay(strip.list.map { room * a[$0] / strip.sum }, gap: gap, from: m, offsets: offsets, name: "cell\(j)-", into: &plan.edges) { _ in (rows, false, band.from, band.size) }
            for (i, c) in zip(strip.list, cells) {
                plan.boxes[i] = rows ? Box(x: c.from, y: band.from, w: c.size, h: band.size) : Box(x: band.from, y: c.from, w: band.size, h: c.size)
            }
        }
        return plan
    }

    /// Columns of whole photos, as wide as they can be.
    private static func lanes(_ s: Settings, _ l: SheetLayout, ratios: [Double]) -> Plan {
        let size = s.pageSize, m = s.margin, W = size.w - 2 * m, H = size.h - 2 * m, a = ratios.map { 1 / $0 }
        var best: (wide: Double, gap: Double, lanes: [Strip])?
        for k in l.strips > 0 ? [min(l.strips, a.count)] : Array(1...min(10, a.count)) {
            let lanes = deal(a, k), gap = min(s.gap, W / Double(2 * k), H / Double(2 * lanes.map(\.list.count).max()!))
            let wide = lanes.filter { !$0.list.isEmpty }.map { (H - Double($0.list.count - 1) * gap) / $0.sum }.reduce((W - Double(k - 1) * gap) / Double(k), min)
            if best == nil || wide > best!.wide + 1e-6 { best = (wide, gap, lanes) }
        }
        let (wide, gap, lanes) = best!, k = Double(lanes.count)
        let tall = lanes.map { $0.sum * wide + Double($0.list.count - 1) * gap }.max()!
        var plan = Plan(boxes: [Box](repeating: Box(x: 0, y: 0, w: 0, h: 0), count: a.count), gap: gap, strips: lanes.map(\.list))
        for (j, lane) in lanes.enumerated() {
            var y = m + (H - tall) / 2
            for i in lane.list {
                plan.boxes[i] = Box(x: m + (W - k * wide - (k - 1) * gap) / 2 + Double(j) * (wide + gap), y: y, w: wide, h: a[i] * wide)
                y += a[i] * wide + gap
            }
        }
        return plan
    }

    private static func places(_ s: Settings, _ a: Arrangement, count: Int, offsets: Offsets) -> Plan {
        let size = s.pageSize, m = s.margin, W = size.w - 2 * m, H = size.h - 2 * m, C = Double(a.columns), R = Double(a.rows)
        let gap = min(s.gap, W / (2 * C), H / (2 * R)), cw = (W - (C - 1) * gap) / C, rh = (H - (R - 1) * gap) / R
        /// The longest run of tracks along which a place starts at line `i`.
        func run(_ i: Int, tracks: Int, size: Double, vertical: Bool) -> (Bool, Bool, Double, Double)? {
            var best = 0..<0, from: Int?
            for t in 0...tracks {
                let meets = t < tracks && a.cells.contains { vertical ? $0.columns.lowerBound == i && $0.rows.contains(t) : $0.rows.lowerBound == i && $0.columns.contains(t) }
                if meets, from == nil { from = t }
                if !meets, let f = from { if t - f > best.count { best = f..<t }; from = nil }
            }
            guard !best.isEmpty else { return nil }
            return (vertical, true, m + Double(best.lowerBound) * (size + gap), Double(best.count) * (size + gap) - gap)
        }
        var plan = Plan(gap: gap)
        let columns = lay([Double](repeating: cw, count: a.columns), gap: gap, from: m, offsets: offsets, name: "col", into: &plan.edges) { run($0, tracks: a.rows, size: rh, vertical: true) }
        let rows = lay([Double](repeating: rh, count: a.rows), gap: gap, from: m, offsets: offsets, name: "row", into: &plan.edges) { run($0, tracks: a.columns, size: cw, vertical: false) }
        plan.boxes = a.cells.prefix(count).map { c in
            let x = columns[c.columns.lowerBound].from, y = rows[c.rows.lowerBound].from
            return Box(x: x, y: y, w: columns[c.columns.upperBound - 1].to - x, h: rows[c.rows.upperBound - 1].to - y)
        }
        plan.columns = columns.map(\.size)
        plan.rows = rows.map(\.size)
        return plan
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
