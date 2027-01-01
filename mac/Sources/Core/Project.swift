// The collage, and the .collage project's project.json (SPEC.md §7): checked when read.

import Foundation

struct CollageError: LocalizedError, Equatable {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Photo: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    /// The original file.
    let data: Data
    /// Size as shown, after the EXIF orientation. An SVG's own units.
    let width, height: Int
    /// Width ÷ height as shown.
    let ratio: Double
    /// Pictures in the animation; 1 when it doesn't move.
    var frames = 1
    var crop = Crop()
    var caption = ""
    /// The still to print, from 0.
    var frame = 0

    static func == (a: Photo, b: Photo) -> Bool { a.id == b.id && a.crop == b.crop && a.name == b.name && a.caption == b.caption && a.frame == b.frame }
}

/// What fills a place: a photo or a text block.
enum Item: Identifiable, Equatable, Sendable {
    case photo(Photo), text(TextBlock)

    var id: UUID { switch self { case .photo(let p): p.id; case .text(let t): t.id } }
    var ratio: Double { switch self { case .photo(let p): p.ratio; case .text: TextBlock.ratio } }
    var photo: Photo? { if case .photo(let p) = self { p } else { nil } }
    var text: TextBlock? { if case .text(let t) = self { t } else { nil } }
    /// For lists and VoiceOver.
    var name: String {
        switch self {
        case .photo(let p): p.name
        case .text(let t):
            { $0.isEmpty ? "Empty text" : String($0.prefix(40)) }(t.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// An item in its place. `cell` is all of it; a photo's `box` is less than that when it has a caption.
struct Placed: Identifiable {
    var item: Item
    var cell, box: Box
    /// Where the whole photo is drawn, relative to `box`.
    var frame: Box
    /// The text, or the photo's caption.
    var text: TextDraw?
    var id: UUID { item.id }
}

struct Collage: Equatable, Sendable {
    var settings = Settings()
    var items: [Item] = []
    var dividers: [String: Offsets] = [:]

    init(settings: Settings = Settings(), items: [Item] = [], dividers: [String: Offsets] = [:]) {
        (self.settings, self.items, self.dividers) = (settings, items, dividers)
    }

    var photos: [Photo] { items.compactMap(\.photo) }
    subscript(id: UUID) -> Item? { items.first { $0.id == id } }
    var sheets: [Range<Int>] { settings.sheets(items.count) }
    var pageCount: Int { sheets.count }
    func page(of index: Int) -> Int { sheets.firstIndex { index < $0.upperBound } ?? 0 }
    func range(_ page: Int) -> Range<Int> { let all = sheets; return all.indices.contains(page) ? all[page] : items.count..<items.count }
    private func ratios(_ page: Int) -> [Double] { items[range(page)].map(\.ratio) }
    func key(_ page: Int) -> String { LayoutEngine.key(settings, ratios: ratios(page), page: page) }

    func plan(_ page: Int) -> Plan {
        let shapes = ratios(page)
        return LayoutEngine.plan(settings, settings.layout(page), ratios: shapes, offsets: dividers[LayoutEngine.key(settings, ratios: shapes, page: page)] ?? [:])
    }
    /// The sheet's items in their places, with their text set.
    func placed(_ page: Int, plan: Plan, setter: TextSetter) -> [Placed] {
        let on = Array(items[range(page)])
        let boxes = setter.captions(plan.boxes, captions: on.map { $0.photo?.caption ?? "" }, ratios: on.map(\.ratio), style: settings.captions, lanes: settings.layout(page).mode == .lanes)
        return on.indices.map { i in
            let cell = plan.boxes[i], b = boxes[i].box
            switch on[i] {
            case .text(let t): return Placed(item: on[i], cell: cell, box: cell, frame: Box(x: 0, y: 0, w: cell.w, h: cell.h), text: setter.block(t, in: cell))
            case .photo(let p): return Placed(item: on[i], cell: cell, box: b, frame: LayoutEngine.frame(ratio: p.ratio, p.crop, w: b.w, h: b.h), text: boxes[i].caption)
            }
        }
    }

    mutating func setOffset(_ value: Double, edge: String, page: Int) {
        let k = key(page)
        var map = dividers[k] ?? [:]
        map[edge] = value == 0 ? nil : (value * 1000).rounded() / 1000
        dividers[k] = map.isEmpty ? nil : map
    }
    mutating func update(_ id: UUID, photo change: (inout Photo) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }), var p = items[i].photo else { return }
        change(&p)
        items[i] = .photo(p)
    }
    mutating func update(_ id: UUID, text change: (inout TextBlock) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }), var t = items[i].text else { return }
        change(&t)
        items[i] = .text(t)
    }
    /// A text's words, or a photo's caption (always one paragraph).
    mutating func setWords(_ words: String, of id: UUID) {
        func cut(_ s: String, _ most: Int) -> String { s.unicodeScalars.count <= most ? s : String(String.UnicodeScalarView(s.unicodeScalars.prefix(most))) }
        update(id, text: { $0.text = cut(words, Limits.text) })
        update(id, photo: { $0.caption = cut(words.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression), Limits.caption) })
    }
    /// Only the photos change places; texts stay where they are.
    mutating func shufflePhotos() {
        var mixed = photos.shuffled()
        items = items.map { $0.photo == nil ? $0 : .photo(mixed.removeLast()) }
    }
    /// Whether a photo on the sheet was zoomed or moved in its place.
    func hasCrops(_ page: Int) -> Bool { items[range(page)].contains { $0.photo.map { $0.crop != Crop() } ?? false } }
    mutating func resetCrops(_ page: Int) { for item in items[range(page)] { update(item.id, photo: { $0.crop = Crop() }) } }
    func hasMovedBorders(_ page: Int) -> Bool { dividers[key(page)] != nil }
    mutating func resetBorders(_ page: Int) { dividers[key(page)] = nil }
    /// Puts a text on the sheet: after `chosen`, or in the free place. On a full sheet the last item moves on.
    mutating func insertText(_ t: TextBlock, page: Int, after chosen: UUID?) {
        let r = range(page), full = r.count >= settings.layout(page).capacity
        let at: Int
        if let i = items.firstIndex(where: { $0.id == chosen }), r.contains(i) { at = min(i + 1, full ? r.upperBound - 1 : r.upperBound) } else { at = full ? r.lowerBound : r.upperBound }
        items.insert(.text(t), at: at)
    }
}

enum Limits {
    static let photos = 500, photoBytes = 100 << 20, totalBytes = 1 << 30, pixels = 100_000_000, jsonBytes = 5 << 20, svgBytes = 20 << 20
    static let text = 5000, caption = 300, alternating = 8
}

/// project.json, either version.
struct ProjectFile: Codable {
    struct Layout: Codable { var mode: LayoutMode; var perPage, strips: Int?; var places: String? }
    struct Alternate: Codable { var every: Int; var layout: Layout }
    struct Paper: Codable { var width, height: Double; var landscape: Bool; var gap, margin: Double; var color: String }
    struct Entry: Codable {
        enum Kind: String, Codable { case photo, text }
        var type: Kind?
        // A photo
        var file, name: String?, zoom, x, y: Double?, caption: String?, frame: Int?
        // A text
        var text: String?, font: TextFont?, bold: Bool?, size: Double?, align: TextAlign?, color, fill: String?
    }
    var format: String
    var version: Int
    var paper: Paper
    var dividers: [String: Offsets]?
    var layout: Layout?
    // Version 1
    var photos: [Entry]?
    // Version 2
    var alternating: [Alternate]?
    /// In place of `layout` in files from before 1.1 was finished: layouts that took turns.
    var layouts: [Layout]?
    var sheets: [String: Layout]?
    var captions: CaptionStyle?
    var items: [Entry]?

    private struct Head: Decodable { var format: String?; var version: Int? }

    static func decode(_ data: Data) throws -> ProjectFile {
        guard data.count <= Limits.jsonBytes else { throw CollageError("Its settings are too large.") }
        let head = try? JSONDecoder().decode(Head.self, from: data)
        guard head?.format == "collage" else { throw CollageError("It isn’t a collage project.") }
        guard head?.version == 1 || head?.version == 2 else { throw CollageError("It was made with a newer version of Collage Arranger.") }
        guard var p = try? JSONDecoder().decode(ProjectFile.self, from: data), p.isValid else { throw CollageError("Its settings are damaged.") }
        // One version's keys mean nothing in the other.
        if p.version == 1 { (p.alternating, p.layouts, p.sheets, p.captions, p.items) = (nil, nil, nil, nil, nil) } else { p.photos = nil }
        return p
    }

    var entries: [Entry] { (version == 1 ? photos : items) ?? [] }

    private static func all(_ s: String, _ pattern: String) -> Bool { s.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil && !s.contains("\n") }
    private static func isColor(_ s: String) -> Bool { all(s, "#[0-9a-fA-F]{6}") }

    private var isValid: Bool {
        func layoutOK(_ l: Layout) -> Bool {
            if l.mode == .places { return version == 2 && l.places.map { Arrangement.named($0) != nil } == true }
            return (version == 2 || l.mode == .masonry || l.mode == .justified) && (1...100).contains(l.perPage ?? 0) && (0...10).contains(l.strips ?? -1)
        }
        func entryOK(_ e: Entry) -> Bool {
            if version == 2 {
                guard let type = e.type else { return false }
                if type == .text {
                    return e.text.map { $0.unicodeScalars.count <= Limits.text } == true && e.font != nil && e.bold != nil && e.align != nil
                        && TextBlock.sizes.contains(e.size ?? 0) && Self.isColor(e.color ?? "") && e.fill.map { $0.isEmpty || Self.isColor($0) } == true
                }
            }
            let unit = 0.0...1.0
            return Self.all(e.file ?? "", "photos/[A-Za-z0-9_-][A-Za-z0-9._-]{0,99}") && (1.0...4.0).contains(e.zoom ?? 0) && unit.contains(e.x ?? -1) && unit.contains(e.y ?? -1)
                && (version == 1 || (e.caption ?? "").unicodeScalars.count <= Limits.caption && (0...1_000_000).contains(e.frame ?? 0))
        }
        if version == 1 {
            guard let layout, layoutOK(layout), photos != nil else { return false }
        } else {
            if let layout {
                let lines = alternating ?? []
                guard layoutOK(layout), lines.count <= Limits.alternating, lines.allSatisfy({ Settings.every.contains($0.every) && layoutOK($0.layout) }) else { return false }
            } else {
                guard let layouts, (1...12).contains(layouts.count), layouts.allSatisfy(layoutOK) else { return false }
            }
            guard items != nil,
                  let captions, TextBlock.captionSizes.contains(captions.size), Self.isColor(captions.color),
                  (sheets ?? [:]).allSatisfy({ Self.all($0.key, "0|[1-9][0-9]{0,2}") && Int($0.key)! < 500 && layoutOK($0.value) }) else { return false }
        }
        return Settings.sides.contains(paper.width) && Settings.sides.contains(paper.height)
            && Settings.gaps.contains(paper.gap) && Settings.margins.contains(paper.margin) && Self.isColor(paper.color)
            && entries.count <= Limits.photos && entries.allSatisfy(entryOK)
            && (dividers ?? [:]).count <= 5000
            && (dividers ?? [:]).values.allSatisfy { $0.count <= 200 && $0.allSatisfy { Self.all($0.key, "(band|col|row|cell[0-9]+-)[0-9]+") && abs($0.value) <= 1000 } }
    }

    private static func sheet(_ l: Layout) -> SheetLayout {
        l.mode == .places ? SheetLayout(mode: .places, places: l.places ?? "") : SheetLayout(mode: l.mode, perPage: l.perPage ?? 9, strips: l.strips ?? 0)
    }
    private static func stored(_ l: SheetLayout) -> Layout {
        l.mode == .places ? Layout(mode: .places, places: l.places) : Layout(mode: l.mode, perPage: l.perPage, strips: l.strips)
    }

    var settings: Settings {
        var captions = captions ?? CaptionStyle()
        captions.color = captions.color.lowercased()
        var own = Dictionary(uniqueKeysWithValues: (sheets ?? [:]).map { (Int($0.key)!, Self.sheet($0.value)) })
        var base = layout.map(Self.sheet) ?? SheetLayout(), lines = (alternating ?? []).map { Alternating(every: $0.every, layout: Self.sheet($0.layout)) }
        if layout == nil, let turns = layouts?.map(Self.sheet), let first = turns.first {
            // Every sheet keeps the layout it had.
            let k = turns.count, had = own
            (base, lines) = (first, k > 1 ? [Alternating(every: k, layout: turns[k - 1])] : [])
            for n in Settings.sheets(entries.count, layout: { had[$0] ?? turns[$0 % k] }).indices where n < 500 && n % k >= 1 && n % k <= k - 2 && had[n] == nil { own[n] = turns[n % k] }
        }
        return Settings(base: base, alternating: lines, own: own,
                        width: paper.width, height: paper.height, landscape: paper.landscape, gap: paper.gap, margin: paper.margin, color: paper.color.lowercased(), captions: captions)
    }

    /// Version 1 when nothing needs version 2, so older copies of the app open it.
    /// `files` are the photos' names in the package, in order.
    init(_ c: Collage, files: [String]) {
        let s = c.settings
        let old = (s.base.mode == .masonry || s.base.mode == .justified) && s.alternating.isEmpty && s.own.isEmpty && s.captions == CaptionStyle()
            && c.items.allSatisfy { i in i.photo.map { $0.caption.isEmpty && $0.frame == 0 } ?? false } && !files.contains { $0.lowercased().hasSuffix(".svg") }
        format = "collage"
        version = old ? 1 : 2
        paper = Paper(width: s.width, height: s.height, landscape: s.landscape, gap: s.gap, margin: s.margin, color: s.color)
        dividers = c.dividers
        var names = files[...]
        let list = c.items.map { item -> Entry in
            switch item {
            case .photo(let p):
                return Entry(type: old ? nil : .photo, file: names.removeFirst(), name: p.name, zoom: p.crop.zoom, x: p.crop.x, y: p.crop.y,
                             caption: p.caption.isEmpty ? nil : p.caption, frame: p.frame == 0 ? nil : p.frame)
            case .text(let t):
                return Entry(type: .text, text: t.text, font: t.font, bold: t.bold, size: t.size, align: t.align, color: t.color, fill: t.fill)
            }
        }
        layout = Self.stored(s.base)
        if old {
            photos = list
        } else {
            alternating = s.alternating.isEmpty ? nil : s.alternating.map { Alternate(every: $0.every, layout: Self.stored($0.layout)) }
            sheets = Dictionary(uniqueKeysWithValues: s.own.map { (String($0.key), Self.stored($0.value)) })
            captions = s.captions
            items = list
        }
    }
}

extension ProjectFile.Entry {
    /// The text block it holds, if it is one.
    var block: TextBlock? {
        guard type == .text, let text, let font, let bold, let size, let align, let color, let fill else { return nil }
        return TextBlock(text: text, font: font, bold: bold, size: size, align: align, color: color.lowercased(), fill: fill.lowercased())
    }
}

extension Collage {
    /// Reads a .collage file. Photos that are missing or can't be opened are named in `problems`.
    static func open(_ data: Data) throws -> (collage: Collage, problems: [String]) {
        guard data.count <= Limits.totalBytes + (64 << 20) else { throw CollageError("It is larger than 1 GB.") }
        let files = try Zip.read(data)
        guard let json = files["project.json"] else { throw CollageError("It isn’t a collage project.") }
        let p = try ProjectFile.decode(json)
        var c = Collage(settings: p.settings, dividers: p.dividers ?? [:]), problems: [String] = []
        for e in p.entries {
            if p.version == 2, let t = e.block { c.items.append(.text(t)); continue }
            let name = String((e.name ?? "Photo").prefix(200))
            guard let file = e.file, let bytes = files[file] else { problems.append("“\(name)” is missing from the project."); continue }
            do {
                var photo = try PhotoReader.read(bytes, name: name)
                photo.crop = Crop(zoom: e.zoom ?? 1, x: e.x ?? 0.5, y: e.y ?? 0.5)
                if p.version == 2 {
                    photo.caption = e.caption ?? ""
                    photo.frame = min(e.frame ?? 0, photo.frames - 1)
                }
                c.items.append(.photo(photo))
            } catch { problems.append("“\(name)” \(error.localizedDescription).") }
        }
        return (c, problems)
    }

    func projectData() throws -> Data {
        let photos = photos
        let files = photos.enumerated().map { String(format: "photos/%04d.", $0 + 1) + (PhotoReader.kind(of: $1.data)?.ext ?? "img") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let json = try encoder.encode(ProjectFile(self, files: files))
        return try Zip.write([("project.json", json)] + zip(files, photos.map(\.data)).map { ($0, $1) })
    }
}
