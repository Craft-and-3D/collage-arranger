// ./Tests/run.sh: the shared fixtures, project files and exports.

import AppKit
import CoreGraphics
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
struct Fixtures: Decodable {
    struct Input: Decodable { var mode: LayoutMode, perPage, strips: Int, width, height: Double, landscape: Bool, gap, margin: Double, ratios: [Double], offsets: [String: Double]? }
    struct Case: Decodable { var name: String, page: Int, input: Input, key: String, boxes: [[Double]] }
    struct CropCase: Decodable { var input, frame: [Double] }
    var layout: [Case], crop: [CropCase]
}
let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: root.appendingPathComponent("fixtures/layout.json")))
for c in fixtures.layout {
    let i = c.input
    let s = Settings(mode: i.mode, perPage: i.perPage, strips: i.strips, width: i.width, height: i.height, landscape: i.landscape, gap: i.gap, margin: i.margin)
    check(LayoutEngine.key(s, ratios: i.ratios, page: c.page) == c.key, "key: \(c.name)")
    let boxes = LayoutEngine.page(s, ratios: i.ratios, page: c.page, offsets: i.offsets ?? [:]).boxes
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
    var c = Collage(photos: [photo])
    c.settings.margin = 0
    (c.settings.width, c.settings.height) = (Double(photo.width) / 2, Double(photo.height) / 2)
    let truth = PhotoReader.scaled(data, side: 400)!, pdf = try Renderer.pdf(c, title: "t"), fromPDF = raster(pdf), im = try Renderer.image(c, page: 0, dpi: 100)
    for (u, v) in [(0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9), (0.3, 0.5), (0.7, 0.5)] {
        check(like(color(truth, u, v), color(fromPDF, u, v)), "PDF, orientation \(o) at \(u),\(v): \(color(fromPDF, u, v)) for \(color(truth, u, v))")
        check(like(color(truth, u, v), color(im, u, v)), "image, orientation \(o) at \(u),\(v)")
    }
    check(data.range(of: Data(secret.utf8)) != nil, "the test photo has metadata")
    check(pdf.range(of: Data(secret.utf8)) == nil, "no metadata in the PDF")
}

let photos = try [picture(900, 600, jpeg), picture(500, 700, "public.png"), picture(640, 480, "public.heic"), picture(300, 300, "public.tiff")].enumerated().map { try PhotoReader.read($1, name: "p\($0) <&>") }
var c = Collage(photos: photos)
c.settings.perPage = 3
c.photos[1].crop = Crop(zoom: 2, x: 0.25, y: 0.75)
c.setOffset(6, edge: "band1", page: 0)
check(c.pageCount == 2 && c.dividers.count == 1, "pages and dividers")
let pdf = try Renderer.pdf(c, title: "Trip")
// JPEG bytes go in untouched (the scan data is there as it was).
let clean = JPEG.withoutMetadata(photos[0].data)!
check(pdf.range(of: clean.suffix(400)) != nil, "JPEG embedded as it is")
let doc = PDFDocument(data: pdf)!
check(doc.pageCount == 2 && near(doc.page(at: 0)!.bounds(for: .mediaBox).width / 72 * 25.4, 210) && near(doc.page(at: 0)!.bounds(for: .mediaBox).height / 72 * 25.4, 297), "PDF pages and size")
check(try Renderer.pdf(c, title: "Trip", dpi: 72).count > 0, "smaller PDF")
let im = try Renderer.image(c, page: 0, dpi: 150)
check(im.width == 1240 && im.height == 1754, "image size")
let html = String(decoding: try Renderer.html(c, title: "<script>", dpi: 72), as: UTF8.self)
check(!html.contains("<script>") && html.contains("size:210.0000mm 297.0000mm") && html.components(separatedBy: "<img").count == 5, "HTML")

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
for (from, to) in [("\"version\" : 1", "\"version\" : 2"), ("\"perPage\" : 3", "\"perPage\" : 0"), ("photos/0001.jpg", "../x"), ("\"zoom\" : 2", "\"zoom\" : 9"), ("#ffffff", "red"), ("band1", "bad"), ("\"width\" : 210", "\"width\" : 1e9")] {
    check(json.contains(from), "test data has \(from)")
    throwsError("\(to)") { _ = try ProjectFile.decode(Data(json.replacingOccurrences(of: from, with: to).utf8)) }
}
throwsError("text as a photo") { _ = try PhotoReader.read(Data("not a photo at all".utf8), name: "x") }
// A project saved by the web app, if one is given.
if CommandLine.arguments.count > 2 {
    let w = try Collage.open(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
    check(w.problems.isEmpty && !w.collage.photos.isEmpty, "opens the web app's project: \(w.problems)")
}

print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
