// ./Tests/run.sh: the shared fixtures, project files and exports.

import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("✗ line \(line): \(what)") }
}
func throwsError(_ what: String, _ body: () throws -> Void) {
    do { try body(); check(false, "\(what) should be refused") } catch { check(true, what) }
}
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.01 }
func near(_ b: Box, _ v: [Double]) -> Bool { near(b.x, v[0]) && near(b.y, v[1]) && near(b.w, v[2]) && near(b.h, v[3]) }

let root = URL(fileURLWithPath: CommandLine.arguments[1])
Arrangement.folder = root
struct Fixtures: Decodable {
    struct Input: Decodable { var mode: LayoutMode, perPage, strips: Int, width, height: Double, landscape: Bool, gap, margin: Double, ratios: [Double], offsets: [String: Double]? }
    struct Case: Decodable { var name: String, page: Int, input: Input, key: String, boxes: [[Double]] }
    struct CropCase: Decodable { var input, frame: [Double] }
    var layout: [Case], crop: [CropCase]
}
let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: root.appendingPathComponent("fixtures/layout.json")))
for c in fixtures.layout {
    let i = c.input
    let s = Settings(base: SheetLayout(mode: i.mode, perPage: i.perPage, strips: i.strips), width: i.width, height: i.height, landscape: i.landscape, gap: i.gap, margin: i.margin)
    let on = Array(i.ratios[s.sheets(i.ratios.count)[c.page]])
    check(LayoutEngine.key(s, ratios: on, page: c.page) == c.key, "key: \(c.name)")
    let boxes = LayoutEngine.plan(s, s.layout(c.page), ratios: on, offsets: i.offsets ?? [:]).boxes
    check(boxes.count == c.boxes.count && zip(boxes, c.boxes).allSatisfy { near($0, $1) }, "layout: \(c.name)")
}
for c in fixtures.crop {
    let v = c.input
    check(near(LayoutEngine.frame(ratio: v[2], Crop(zoom: v[3], x: v[4], y: v[5]), w: v[0], h: v[1]), c.frame), "crop \(v)")
}
do {
    let a = Crop(zoom: 1.5, x: 0.4, y: 0.6), b = a.zoomed(to: 2.5, ratio: 1.5, w: 60, h: 60, u: 0.3, v: 0.7)
    let p = LayoutEngine.frame(ratio: 1.5, a, w: 60, h: 60), q = LayoutEngine.frame(ratio: 1.5, b, w: 60, h: 60)
    check(near((18 - p.x) / p.w, (18 - q.x) / q.w) && near((42 - p.y) / p.h, (42 - q.y) / q.h), "zoom keeps its point")
    check(a.moved(9999, -9999, ratio: 1.5, w: 60, h: 60) == Crop(zoom: 1.5, x: 0, y: 1), "pan stays inside")
}

// The fixtures for layouts, text, captions and borders.
struct StoredLayout: Decodable {
    var mode: LayoutMode, perPage, strips: Int?, places: String?
    var layout: SheetLayout { SheetLayout(mode: mode, perPage: perPage ?? 9, strips: strips ?? 0, places: places ?? "") }
}
typealias TestCaption = Caption
struct SheetFixtures: Decodable {
    struct Alternate: Decodable { var every: Int, layout: StoredLayout }
    struct Flow: Decodable { var layout: StoredLayout, alternating: [Alternate], layouts: [StoredLayout], sheets: [String: StoredLayout], items: Int, ranges: [[Int]] }
    struct Case: Decodable { var name: String, layout: StoredLayout, page: Int, width, height, gap, margin: Double, ratios: [Double], offsets: [String: Double], key: String, boxes: [[Double]] }
    struct Run: Decodable { var text: String, bold, italic: Bool?, color: String? }
    struct Look: Decodable {
        var kind: BlockKind?, font: String?, size: Double?, align: TextAlign?, dir: TextFlow?, fill: String?, runs: [Run]?
        func look(_ d: TextLook) -> TextLook { TextLook(font: font ?? d.font, size: size ?? d.size, align: align ?? d.align, dir: dir ?? d.dir, color: "#000000", fill: fill ?? "") }
        var part: TextPart { TextPart(kind: kind ?? .p, look: look(TextLook(size: 12, align: .left)), runs: SheetFixtures.runs(runs ?? [])) }
    }
    static func runs(_ r: [Run]) -> [TextRun] { r.map { TextRun(text: $0.text, style: TextStyle(bold: $0.bold ?? false, italic: $0.italic ?? false, color: $0.color ?? "")) } }
    struct Line: Decodable { var block: Int, text: String, rtl: Bool, x, y, w: Double }
    struct Set: Decodable { var scale: Double, cut: Bool, lines: [Line] }
    struct Text: Decodable { var name: String, blocks: [Look], fit: TextFit, width, height, scale: Double, cut: Bool, lines: [Line] }
    struct Caption: Decodable {
        struct Words: Decodable {
            var caption: TestCaption
            init(from d: Decoder) throws {
                if let s = try? d.singleValueContainer().decode(String.self) { caption = TestCaption(s); return }
                struct Rich: Decodable { var runs: [Run], style: Look? }
                let r = try Rich(from: d)
                caption = TestCaption(runs: SheetFixtures.runs(r.runs), look: r.style?.look(.caption))
            }
        }
        struct Item: Decodable { var box: [Double], caption, inner: [Double]?, text: Set? }
        var name: String, layout: StoredLayout, width, height, gap, margin: Double, ratios: [Double], captions: [Words], style: Look, items: [Item]
    }
    struct Edge: Decodable { var width, height: Double, border: Border, line, radius: Double, inner: [Double], areas: [[Double]], steps: [Double] }
    var flow: [Flow], layout: [Case], text: [Text], captions: [Caption], borders: [Edge]
}
let more = try JSONDecoder().decode(SheetFixtures.self, from: Data(contentsOf: root.appendingPathComponent("fixtures/sheets.json")))
for (i, c) in more.flow.enumerated() {
    let s = Settings(base: c.layout.layout, alternating: c.alternating.map { Alternating(every: $0.every, layout: $0.layout.layout) }, own: Dictionary(uniqueKeysWithValues: c.sheets.map { (Int($0.key)!, $0.value.layout) }))
    check(s.sheets(c.items).map { [$0.lowerBound, $0.upperBound] } == c.ranges, "flow \(i): \(s.sheets(c.items))")
    check(c.ranges.indices.map(s.layout) == c.layouts.map(\.layout), "flow \(i): which layout each sheet uses")
}
for c in more.layout {
    var s = Settings(width: c.width, height: c.height, gap: c.gap, margin: c.margin)
    s.own[c.page] = c.layout.layout
    let key = LayoutEngine.key(s, ratios: c.ratios, page: c.page), plan = LayoutEngine.plan(s, c.layout.layout, ratios: c.ratios, offsets: c.offsets)
    check(key == c.key, "key: \(c.name): \(key)")
    check(plan.boxes.count == c.boxes.count && zip(plan.boxes, c.boxes).allSatisfy { near($0, $1) }, "layout: \(c.name): \(plan.boxes)")
    check(plan.edges.allSatisfy { $0.lo <= $0.offset + 1e-6 && $0.offset <= $0.hi + 1e-6 && $0.span > 0 }, "borders: \(c.name)")
}
func same(_ t: TextDraw, _ want: SheetFixtures.Set, x: Double, y: Double) -> Bool {
    near(t.scale, want.scale) && t.cut == want.cut && t.lines.count == want.lines.count && zip(t.lines, want.lines).allSatisfy { a, b in
        a.part == b.block && a.text == b.text && a.rtl == b.rtl && near(a.x - x, b.x) && near(a.y - y, b.y) && near(a.w, b.w)
    }
}
func drawnWidth(_ l: TextDraw.Line) -> Double { CTLineGetTypographicBounds(Fonts.line(l), nil, nil, nil) * TextSetter.point }
for c in more.text {
    // This one is for apps without the Mac's own fonts.
    if c.blocks.contains(where: { FontInfo.named($0.font ?? "")?.like != nil }) { continue }
    let box = Box(x: 0, y: 0, w: c.width, h: c.height), t = Fonts.setter.set(c.blocks.map(\.part), c.fit, box: box, inner: box, fill: "", top: false)
    check(same(t, .init(scale: c.scale, cut: c.cut, lines: c.lines), x: 0, y: 0), "text, \(c.name): \(t.scale) \(t.cut) \(t.lines.map { ($0.part, $0.text, $0.x, $0.y, $0.w) })")
    // What gets drawn must be as wide as what was measured.
    for l in t.lines where !l.text.isEmpty && !l.text.contains("😀") {
        check(abs(drawnWidth(l) - l.w) < 0.05, "drawn width of “\(l.text)”: \(drawnWidth(l)) for \(l.w)")
    }
}
for c in more.captions {
    let s = Settings(base: c.layout.layout, width: c.width, height: c.height, gap: c.gap, margin: c.margin), plan = LayoutEngine.plan(s, s.base, ratios: c.ratios)
    let out = Fonts.setter.captions(plan.boxes, captions: c.captions.map(\.caption), ratios: c.ratios, look: c.style.look(.caption), lanes: c.layout.mode == .lanes)
    for (a, b) in zip(out, c.items) {
        check(near(a.box, b.box) && (a.caption == nil) == (b.caption == nil), "captions: \(c.name): \(a.box)")
        if let t = a.caption, let box = b.caption, let inner = b.inner, let want = b.text { check(near(t.box, box) && same(t, want, x: inner[0], y: inner[1]), "caption text: \(c.name): \(t)") }
    }
}
for c in more.borders {
    let box = Box(x: 5, y: 7, w: c.width, h: c.height), b = BorderShape(c.border, in: box), p = b.padding, name = "border \(c.border) in \(c.width) × \(c.height)"
    check(near(b.line, c.line) && near(b.radius, c.radius) && near(Box(x: p, y: p, w: box.w - 2 * p, h: box.h - 2 * p), c.inner), "\(name): \(b.line) \(b.radius) \(p)")
    for a in c.areas {
        let all = BorderShape.points(b.outline(a[0])), area = abs(zip(all, all.dropFirst() + all.prefix(1)).reduce(0.0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
        check(abs(area - a[1]) <= 0.02 + 0.001 * b.radius * b.radius, "\(name), \(a[0]) inside: \(area) for \(a[1])")
    }
    let strokes = b.strokes
    check(b.rings.count == (c.line == 0 ? 0 : c.border.style == .solid ? 1 : c.border.style == .double ? 2 : 0) && strokes.count == c.steps.count * (b.radius > 0 ? 1 : 2), "\(name): what is drawn")
    for (i, s) in strokes.enumerated() { check(near(s.on + s.off, c.steps[i % c.steps.count]), "\(name): steps of \(s.on + s.off)") }
}
for f in FontInfo.all where f.like != nil {
    // Apple's fonts aren't in the fixtures: only that they are found and drawn as measured.
    let part = TextPart(look: TextLook(font: f.id, size: 20), runs: [TextRun(text: "Summer "), TextRun(text: "bold ", style: TextStyle(bold: true)), TextRun(text: "slanted שלום", style: TextStyle(italic: true))])
    let box = Box(x: 0, y: 0, w: 200, h: 50), t = Fonts.setter.set([part], .shrink, box: box, inner: box, fill: "", top: true)
    print("· \(f.name): \(Fonts.has(f) ? "here" : "missing, shown in \(f.like!)")")
    check(t.lines.count == 1 && abs(drawnWidth(t.lines[0]) - t.lines[0].w) < 0.1, "\(f.name): \(drawnWidth(t.lines[0])) for \(t.lines[0].w)")
}

// The editor: what its keys and controls do to the blocks.
MainActor.assumeIsolated {
    let t = RichText(split: true, most: 60)
    var last: [TextPart] = []
    t.changed = { parts, _ in last = parts }
    @MainActor func type(_ s: String) { t.view.insertText(s, replacementRange: t.view.selectedRange()) }
    func see() -> [String] { last.map { p in "\(p.kind.rawValue)\(Int(p.look.size)) " + p.runs.map { $0.text + ($0.style.bold ? "*" : "") + ($0.style.italic ? "/" : "") + $0.style.color }.joined(separator: "|") } }
    t.load([TextPart()], selectAll: true)
    t.setKind(.h1)
    type("Summer")
    type("\n")
    type("one ")
    t.toggleBold(); type("two"); t.toggleBold(); type(" three")
    check(see() == ["h136 Summer*", "p12 one |two*| three"], "typing: \(see())")
    type("\n"); type("x")
    t.view.setSelectedRange(NSRange(location: 21, length: 0)); t.view.deleteBackward(nil)
    check(see() == ["h136 Summer*", "p12 one |two*| threex"], "joining: \(see())")
    t.view.setSelectedRange(NSRange(location: 7, length: 3)); t.toggleItalic(); t.setColor("#ff0000")
    check(see()[1] == "p12 one/#ff0000| |two*| threex", "styles: \(see())")
    t.edit { $0.font = "rubik" }
    check(last.map(\.look.font) == ["noto-sans", "rubik"], "one block's font")
    t.view.setSelectedRange(NSRange(location: 0, length: 0)); type("\n")
    check(see().count == 3 && see()[1] == "h136 Summer*", "Return before a heading: \(see())")
    t.view.setSelectedRange(NSRange(location: 3, length: 9)); type("Z")
    check(see().count == 2 && see()[1].hasPrefix("h136 SuZ"), "typing over two blocks: \(see())")
    t.view.setSelectedRange(NSRange(location: t.view.string.utf16.count, length: 0)); type(String(repeating: "y", count: 100))
    check(last.map(\.words.count).reduce(0, +) < 60, "no longer than it may be")
    let was = last
    t.load([TextPart(runs: [TextRun(text: "a\nb")]), TextPart(kind: .h2, runs: [TextRun(text: "c", style: TextStyle(italic: true))])], selectAll: false)
    check(t.parts.map(\.words) == ["a\nb", "c"] && t.parts[1].runs[0].style.italic && was != t.parts, "loading: \(t.parts)")
    let caption = RichText(split: false, most: 100)
    caption.changed = { parts, _ in last = parts }
    caption.load([TextPart(look: .caption)], selectAll: true)
    caption.view.insertText("a\nb", replacementRange: caption.view.selectedRange())
    check(last.count == 1 && last[0].words == "a\nb", "a caption is one block: \(last)")
}

// Pictures: left half red, right half blue, top strip white, so turns show.
func picture(_ w: Int, _ h: Int, _ type: String, orientation: Int = 1, comment: String? = nil) -> Data {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: h - h / 5, width: w, height: h / 5))
    let out = NSMutableData(), d = CGImageDestinationCreateWithData(out, type as CFString, 1, nil)!
    var p: [CFString: Any] = [kCGImagePropertyOrientation: orientation]
    if let comment { p[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifUserComment: comment] }
    CGImageDestinationAddImage(d, ctx.makeImage()!, p as CFDictionary)
    precondition(CGImageDestinationFinalize(d))
    return out as Data
}
/// The color at (u, v) from the top left, 0 to 1.
func color(_ im: CGImage, _ u: Double, _ v: Double) -> [Int] {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.interpolationQuality = .none
    ctx.draw(im, in: CGRect(x: -u * Double(im.width), y: -(1 - v) * Double(im.height), width: Double(im.width), height: Double(im.height)))
    return px.prefix(3).map(Int.init)
}
func like(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 60 } }
func raster(_ pdf: Data, page: Int = 0) -> CGImage {
    let p = CGPDFDocument(CGDataProvider(data: pdf as CFData)!)!.page(at: page + 1)!, r = p.getBoxRect(.mediaBox)
    let ctx = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(r); ctx.drawPDFPage(p)
    return ctx.makeImage()!
}

let jpeg = "public.jpeg", secret = "SECRETPLACE"
for o in 1...8 {
    // One photo filling the page: PDF, image and ImageIO's own upright copy must agree.
    let data = picture(400, 300, jpeg, orientation: o, comment: secret), photo = try PhotoReader.read(data, name: "o\(o)")
    check((photo.width, photo.height) == (o >= 5 ? (300, 400) : (400, 300)), "size, orientation \(o)")
    var c = Collage(items: [.photo(photo)])
    c.settings.margin = 0
    (c.settings.width, c.settings.height) = (Double(photo.width) / 2, Double(photo.height) / 2)
    let truth = PhotoReader.scaled(data, side: 400)!, pdf = try Renderer.pdf(c, title: "t"), fromPDF = raster(pdf), im = try Renderer.image(c, page: 0, dpi: 100)
    for (u, v) in [(0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9), (0.3, 0.4), (0.7, 0.6)] {
        check(like(color(truth, u, v), color(fromPDF, u, v)), "PDF, orientation \(o) at \(u),\(v): \(color(fromPDF, u, v)) for \(color(truth, u, v))")
        check(like(color(truth, u, v), color(im, u, v)), "image, orientation \(o) at \(u),\(v)")
    }
    check(data.range(of: Data(secret.utf8)) != nil, "the test photo has metadata")
    check(pdf.range(of: Data(secret.utf8)) == nil, "no metadata in the PDF")
}

let photos = try [picture(900, 600, jpeg), picture(500, 700, "public.png"), picture(640, 480, "public.heic"), picture(300, 300, "public.tiff")].enumerated().map { try PhotoReader.read($1, name: "p\($0) <&>") }
var c = Collage(items: photos.map(Item.photo))
c.settings.base.perPage = 3
c.update(photos[1].id) { $0.crop = Crop(zoom: 2, x: 0.25, y: 0.75) }
c.setOffset(6, edge: "band1", page: 0)
check(c.pageCount == 2 && c.dividers.count == 1, "pages and dividers")
do {
    var d = c
    check(d.hasCrops(0) && d.hasMovedBorders(0) && !d.hasCrops(1) && !d.hasMovedBorders(1), "the page that was changed by hand")
    d.resetCrops(1); d.resetBorders(1)
    check(d == c, "resetting another page changes nothing")
    d.resetCrops(0); d.resetBorders(0)
    check(!d.hasCrops(0) && !d.hasMovedBorders(0) && d.dividers.isEmpty, "a page goes back")
}
let pdf = try Renderer.pdf(c, title: "Trip")
// JPEG bytes go in untouched (the scan data is there as it was).
let clean = JPEG.withoutMetadata(photos[0].data)!
check(pdf.range(of: clean.suffix(400)) != nil, "JPEG embedded as it is")
let doc = PDFDocument(data: pdf)!
check(doc.pageCount == 2 && near(doc.page(at: 0)!.bounds(for: .mediaBox).width / 72 * 25.4, 210) && near(doc.page(at: 0)!.bounds(for: .mediaBox).height / 72 * 25.4, 297), "PDF pages and size")
check(try Renderer.pdf(c, title: "Trip", dpi: 72).count > 0, "smaller PDF")
let im = try Renderer.image(c, page: 0, dpi: 150)
check(im.width == 1240 && im.height == 1754, "image size")
let html = String(decoding: try WebPage.make(c, title: "<script>", dpi: 72), as: UTF8.self)
check(!html.contains("<script>") && html.contains("size:210mm 297mm") && html.components(separatedBy: "<img").count == 5, "HTML")

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let images = try Renderer.write(c, .png, dpi: 72, title: "Trip", to: dir.appendingPathComponent("Trip.png"))
check(images.map(\.lastPathComponent) == ["Trip 1.png", "Trip 2.png"] && images.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "numbered images")
try FileManager.default.removeItem(at: dir)

// Projects
let file = try c.projectData(), back = try Collage.open(file)
check(back.problems.isEmpty && back.collage.settings == c.settings && back.collage.dividers == c.dividers && back.collage.photos.map(\.crop) == c.photos.map(\.crop)
    && back.collage.photos.map(\.data) == c.photos.map(\.data) && back.collage.photos.map(\.name) == c.photos.map(\.name), "project round trip")
throwsError("a cut-off project") { _ = try Collage.open(file.prefix(file.count / 2)) }
throwsError("not a project") { _ = try Collage.open(Data("hello".utf8)) }
throwsError("too many bytes") { _ = try Zip.read(file, maxTotal: 1000) }
var hurt = file
hurt[file.count / 3] ^= 0xFF
throwsError("a damaged photo") { _ = try Collage.open(hurt) }
let json = String(decoding: try Zip.read(file)["project.json"]!, as: UTF8.self)
for (from, to) in [("\"version\" : 1", "\"version\" : 3"), ("\"perPage\" : 3", "\"perPage\" : 0"), ("photos/0001.jpg", "../x"), ("\"zoom\" : 2", "\"zoom\" : 9"), ("#ffffff", "red"), ("band1", "bad"), ("\"width\" : 210", "\"width\" : 1e9")] {
    check(json.contains(from), "test data has \(from)")
    throwsError("\(to)") { _ = try ProjectFile.decode(Data(json.replacingOccurrences(of: from, with: to).utf8)) }
}
let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("fixtures/projects.json"))) as! [[String: Any]]
for c in cases {
    let name = c["name"] as! String, data = try JSONSerialization.data(withJSONObject: c["project"]!)
    guard c["ok"] as! Bool else { throwsError(name) { _ = try ProjectFile.decode(data) }; continue }
    do {
        let p = try ProjectFile.decode(data)
        // As the app would write it back, with stand-ins for the photos.
        let items = p.entries.map { e -> Item in
            if p.version == 2, let t = e.block { return .text(t) }
            return .photo(Photo(id: UUID(), name: e.name ?? "", data: Data(), width: 3, height: 2, ratio: 1.5, frames: 1, crop: Crop(zoom: e.zoom!, x: e.x!, y: e.y!), caption: e.words, frame: e.frame ?? 0))
        }
        let back = Collage(settings: p.settings, items: items, dividers: p.dividers ?? [:])
        let written = ProjectFile(back, files: p.entries.compactMap(\.file))
        if let reads = c["reads"] as? [String: Any], let old = p.layouts {
            check(old.count == 1 || p.settings.alternating.map(\.every) == [old.count], "\(name): alternating")
            let want = try JSONDecoder().decode(ProjectFile.self, from: JSONSerialization.data(withJSONObject: (c["project"] as! [String: Any]).filter { $0.key != "layouts" }.merging(reads) { $1 })).settings
            check(p.settings == want, "\(name): \(p.settings.base) \(p.settings.alternating) \(p.settings.own)")
        }
        if let want = (c["reads"] as? [String: Any])?["items"] {
            let stored = try JSONSerialization.jsonObject(with: JSONEncoder().encode(written)) as! [String: Any]
            check((stored["items"] as! NSArray).isEqual(to: want as! [Any]) && (stored["captions"] as! NSDictionary).isEqual(to: (c["reads"] as! [String: Any])["captions"] as! [String: Any]), "\(name): \(stored["items"]!)")
        }
        check(written.version == c["writes"] as! Int, "\(name): written as version \(written.version)")
        let again = try ProjectFile.decode(JSONEncoder().encode(written))
        check(again.settings == p.settings && again.entries.count == p.entries.count && again.entries.compactMap(\.block).map { [$0.fill, "\($0.border as Any)", "\($0.parts)"] } == p.entries.compactMap(\.block).map { [$0.fill, "\($0.border as Any)", "\($0.parts)"] } && again.entries.map(\.words) == p.entries.map(\.words), "\(name): reads back")
    } catch { check(false, "\(name): \(error.localizedDescription)") }
}

// Text, captions, SVG and animation, all the way out.
let svg = Data("""
<?xml version="1.0"?><!-- a drawing -->
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 200 100" onload="alert(1)">
<style>@import url(http://example.com/a.css); .a{fill:url(http://example.com/b)}</style><script>alert(2)</script><image xlink:href="http://example.com/c.png" width="9" height="9"/>
<rect width="100" height="100" fill="#ff0000"/><rect x="100" width="100" height="100" fill="#0000ff"/></svg>
""".utf8)
func animation(_ type: String, _ colors: [[Double]]) -> Data {
    let out = NSMutableData(), d = CGImageDestinationCreateWithData(out, type as CFString, colors.count, nil)!
    for c in colors {
        let ctx = CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        CGImageDestinationAddImage(d, ctx.makeImage()!, nil)
    }
    precondition(CGImageDestinationFinalize(d))
    return out as Data
}
do {
    var drawing = try PhotoReader.read(svg, name: "drawing.svg")
    check(drawing.ratio == 2 && drawing.width == 200 && PhotoReader.kind(of: svg)?.ext == "svg", "SVG size")
    let cleaned = String(decoding: try SVG.prepare(svg).data, as: UTF8.self)
    check(!cleaned.contains("alert") && !cleaned.contains("example.com"), "SVG has nothing to run or load: \(cleaned)")
    drawing.caption = Caption(runs: [TextRun(text: "A drawing, with "), TextRun(text: "its caption", style: TextStyle(bold: true, color: "#aa0000"))])
    let frames = [[1.0, 0, 0], [0, 1.0, 0], [0, 0, 1.0]]
    var gif = try PhotoReader.read(animation("com.compuserve.gif", frames), name: "a.gif")
    let png = try PhotoReader.read(animation("public.png", frames), name: "a.png")
    check(gif.frames == 3 && png.frames == 3, "frames: \(gif.frames), \(png.frames)")
    gif.frame = 1
    let title = TextBlock(fill: "#ffee00", parts: [TextPart(kind: .h1, look: TextLook(font: "amatic-sc", size: 40, color: "#102030"), runs: [TextRun(text: "Summer שלום", style: TextStyle(bold: true))]), TextPart(look: TextLook(font: "mac-helvetica-neue", size: 20), runs: [TextRun(text: "a <b>", style: TextStyle(italic: true))])])
    var c = Collage(items: [.photo(drawing), .photo(gif), .text(title), .photo(png)])
    (c.settings.base, c.settings.alternating) = (SheetLayout(mode: .places, places: "two-rows"), [Alternating(every: 2, layout: SheetLayout(mode: .grid, perPage: 2, strips: 1))])
    (c.settings.margin, c.settings.gap) = (0, 0)
    check(c.pageCount == 2 && c.range(1) == 2..<4, "two layouts alternate")

    let pdf = try Renderer.pdf(c, title: "t"), doc = PDFDocument(data: pdf)!
    check(doc.page(at: 0)!.string?.contains("A drawing, with its caption") == true && doc.page(at: 1)!.string?.contains("Summer") == true, "text in the PDF: \(doc.page(at: 1)!.string ?? "")")
    let first = [raster(pdf), try Renderer.image(c, page: 0, dpi: 72)], second = [raster(pdf, page: 1), try Renderer.image(c, page: 1, dpi: 72)]
    for im in first {
        check(like(color(im, 0.2, 0.2), [255, 0, 0]) && like(color(im, 0.8, 0.2), [0, 0, 255]), "SVG drawn: \(color(im, 0.2, 0.2)) \(color(im, 0.8, 0.2))")
        check(like(color(im, 0.5, 0.8), [0, 255, 0]), "the chosen still: \(color(im, 0.5, 0.8))")
    }
    for im in second { check(like(color(im, 0.02, 0.02), [255, 238, 0]) && like(color(im, 0.5, 0.8), [255, 0, 0]), "text background, first still") }
    // A border: its line, its cut corner, the color inside it, and nothing where there is no color.
    var framed = Collage(items: [.text(TextBlock(fill: "#ffee00", border: Border(width: 4, color: "#0000ff", corner: .notch, radius: 20), parts: [TextPart()]))])
    (framed.settings.base, framed.settings.margin) = (SheetLayout(mode: .places, places: "one"), 0)
    for im in [raster(try Renderer.pdf(framed, title: "t")), try Renderer.image(framed, page: 0, dpi: 72)] {
        check(like(color(im, 0.02, 0.02), [255, 255, 255]) && like(color(im, 0.008, 0.5), [0, 0, 255]) && like(color(im, 0.5, 0.5), [255, 238, 0]), "a border: \(color(im, 0.02, 0.02)) \(color(im, 0.008, 0.5))")
    }
    let edge = String(decoding: try WebPage.make(framed, title: "t", dpi: 72), as: UTF8.self)
    check(edge.contains("--border:calc(32*var(--mm)) solid #0000ff;--radius:calc(160*var(--mm));--corner:notch") && edge.contains("corner-shape:var(--corner)"), "HTML has the border")
    check(try Collage.open(framed.projectData()).collage.items[0].text?.border == framed.items[0].text?.border, "a border is kept")
    var alone = Collage(items: [.photo(drawing)])
    alone.settings.base = SheetLayout(mode: .places, places: "one")
    check(try Renderer.pdf(alone, title: "t").range(of: Data("/Subtype /Image".utf8)) == nil, "the SVG stays vectors")

    let web = String(decoding: try WebPage.make(c, title: "t", dpi: 72), as: UTF8.self)
    for part in ["data:image/svg+xml", "data:image/gif", "prefers-reduced-motion", "font-face", "<h1><svg", "Helvetica Neue", "#60;b"] { check(web.contains(part), "HTML has \(part)") }
    check(web.contains("grid-template:'a'") && !web.contains("alert("), "HTML lays out with areas")

    let back = try Collage.open(c.projectData())
    check(back.problems.isEmpty && back.collage.settings == c.settings && back.collage.items.map(\.name) == c.items.map(\.name)
        && back.collage.photos.map(\.frame) == [0, 1, 0] && back.collage.photos[0].caption == drawing.caption && back.collage.photos.map(\.data) == c.photos.map(\.data), "version 2 round trip: \(back.problems)")

    c.insertText(TextBlock(parts: [TextPart(runs: [TextRun(text: "new")])]), page: 0, after: drawing.id)
    check(c.items[1].text?.words == "new" && c.items[2].id == gif.id, "a text goes after the chosen photo")
    c.shufflePhotos()
    check(c.items[1].text?.words == "new" && c.items[3].id == title.id && Set(c.photos.map(\.id)).count == 3, "shuffle leaves the texts")
}
do {
    let im = PhotoReader.scaled(Data("<svg xmlns='http://www.w3.org/2000/svg' width='50mm' height='100mm'><rect width='100%' height='100%' fill='#00ff00'/><rect x='50%' width='50%' height='50%' fill='#0000ff'/></svg>".utf8), side: 200)!
    check((im.width, im.height) == (100, 200) && like(color(im, 0.9, 0.9), [0, 255, 0]) && like(color(im, 0.75, 0.25), [0, 0, 255]) && like(color(im, 0.25, 0.25), [0, 255, 0]), "SVG percentages: \(color(im, 0.9, 0.9))")
}
for side in ["1e30", "1e-30"] {
    let p = try PhotoReader.read(Data("<svg xmlns='http://www.w3.org/2000/svg' width='\(side)' height='\(side)'><rect width='100%' height='100%' fill='#00ff00'/></svg>".utf8), name: "x")
    check(p.ratio == 1 && (100...10_000).contains(p.width), "SVG of size \(side): \(p.width)")
}
for (what, bad) in [
    ("entities", "<!DOCTYPE svg [<!ENTITY a 'b'>]><svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 1 1'/>"), ("no size", "<svg xmlns='http://www.w3.org/2000/svg'/>"), ("cut short", "<svg viewBox='0 0 1 1'><g>"),
    ("a loop", "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 1 1'><g id='a'><use href='#a'/></g></svg>"),
    ("a bomb", "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 1 1'><g id='a0'/>" + (1...9).map { "<g id='a\($0)'>" + String(repeating: "<use href='#a\($0 - 1)'/>", count: 10) + "</g>" }.joined() + "</svg>"),
    ("deep nesting", "<svg viewBox='0 0 1 1'>" + String(repeating: "<g>", count: 100_000) + String(repeating: "</g>", count: 100_000) + "</svg>"),
] { throwsError("SVG with \(what)") { _ = try PhotoReader.read(Data(bad.utf8), name: "x") } }

throwsError("text as a photo") { _ = try PhotoReader.read(Data("not a photo at all".utf8), name: "x") }
// Turning a paragraph around takes its alignment along, and center stays.
let hebrew = TextPart(look: TextLook(align: .right), runs: [TextRun(text: "2026 קיץ")])
check(hebrew.reads == .rtl && TextPart(runs: [TextRun(text: "a קיץ")]).reads == .ltr && TextPart().reads == .ltr, "which way it reads")
check(hebrew.turned(to: .ltr) == TextLook(align: .left, dir: .ltr) && hebrew.turned(to: .rtl) == TextLook(align: .right, dir: .rtl), "turned around")
check(TextPart(runs: hebrew.runs).turned(to: .ltr) == TextLook(dir: .ltr), "center stays")
// The order of a line's characters, in one style and with a style of its own for every other character.
struct Order: Decodable { struct Line: Decodable { var text: String, rtl: Bool, drawn: String }; var lines: [Line] }
for c in try JSONDecoder().decode(Order.self, from: Data(contentsOf: root.appendingPathComponent("fixtures/text-order.json"))).lines {
    let styled = c.text.unicodeScalars.enumerated().map { TextRun(text: String($1), style: TextStyle(bold: $0 % 2 == 1)) }
    for runs in [[TextRun(text: c.text)], styled] {
        let line = Fonts.line(TextDraw.Line(runs: runs, x: 0, y: 0, w: 0, rtl: c.rtl, font: "noto-sans", region: .init(c.text), size: 12, part: 0))
        var places: [(x: Double, at: Int)] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var at = [CFIndex](repeating: 0, count: n), points = [CGPoint](repeating: .zero, count: n)
            CTRunGetStringIndices(run, CFRange(), &at)
            CTRunGetPositions(run, CFRange(), &points)
            places += zip(points, at).map { (Double($0.x), $1) }
        }
        // An Arabic letter can have its dots as glyphs of their own.
        var seen = Set<Int>()
        let drawn = places.sorted { $0.x < $1.x }.filter { seen.insert($0.at).inserted }.map { (c.text as NSString).substring(with: NSRange(location: $0.at, length: 1)) }.joined()
        check(drawn == c.drawn, "order of \(c.text) \(c.rtl): \(drawn)")
    }
}
// A project saved by the web app, if one is given.
if CommandLine.arguments.count > 2 {
    let w = try Collage.open(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
    check(w.problems.isEmpty && !w.collage.photos.isEmpty, "opens the web app's project: \(w.problems)")
    let album = try Collage.open(Data(contentsOf: root.appendingPathComponent("fixtures/web-album.collage")))
    check(album.problems.isEmpty && album.collage.items.contains { $0.text != nil } && album.collage.photos.contains { $0.frames > 1 }, "opens the web app's album: \(album.problems)")
    let rich = try Collage.open(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))), again = try Collage.open(rich.collage.projectData())
    check(rich.problems.isEmpty && rich.collage.items[0].text?.parts.count == 6 && again.collage.items.map { $0.text?.parts } == rich.collage.items.map { $0.text?.parts } && again.collage.photos.map(\.caption) == rich.collage.photos.map(\.caption), "rich text round trip")
    let albumPDF = try Renderer.pdf(album.collage, title: "Album")
    check(PDFDocument(data: albumPDF)?.pageCount == album.collage.pageCount, "the album's PDF")
    // COLLAGE_OUT=folder keeps the album's exports, to look at.
    if let out = ProcessInfo.processInfo.environment["COLLAGE_OUT"].map({ URL(fileURLWithPath: $0) }) {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try Renderer.pdf(rich.collage, title: "Album").write(to: out.appendingPathComponent("album.pdf"))
        _ = try Renderer.write(rich.collage, .html, dpi: 100, title: "Album", to: out.appendingPathComponent("album.html"))
        _ = try Renderer.write(rich.collage, .png, dpi: 72, title: "Album", to: out.appendingPathComponent("album.png"))
        for (path, name) in zip(CommandLine.arguments.dropFirst(4), ["languages", "directions", "borders"]) {
            let words = try Collage.open(Data(contentsOf: URL(fileURLWithPath: path))).collage
            try Renderer.pdf(words, title: name).write(to: out.appendingPathComponent(name + ".pdf"))
            _ = try Renderer.write(words, .html, dpi: 100, title: name, to: out.appendingPathComponent(name + ".html"))
        }
    }
}

print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
