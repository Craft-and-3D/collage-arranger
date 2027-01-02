// Turns the collage into files (SPEC.md §6) with Core Graphics.

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum OutputFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf, illustrator, affinity, jpeg, png, html
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pdf: "PDF"
        case .illustrator: "For Illustrator"
        case .affinity: "For Affinity"
        case .jpeg: "JPEG image"
        case .png: "PNG image"
        case .html: "HTML"
        }
    }
    var note: String {
        switch self {
        case .pdf: "For printing, at the exact paper size."
        case .illustrator: "A PDF whose photos and crops stay editable, opened in Illustrator. Only Illustrator can write .ai files: save it as .ai there."
        case .affinity: "A PDF whose photos and crops stay editable, opened in Affinity. Only Affinity can write .af files: save it as .af there."
        case .jpeg: "One image per page, numbered when there is more than one."
        case .png: "One image per page, with no compression loss, numbered when there is more than one."
        case .html: "One web page with everything inside. Animated pictures keep moving."
        }
    }
    var type: UTType {
        switch self {
        case .pdf, .illustrator, .affinity: .pdf
        case .jpeg: .jpeg
        case .png: .png
        case .html: .html
        }
    }
    var isPDF: Bool { type == .pdf }
    var isImage: Bool { self == .jpeg || self == .png }
    /// The app the file is made for.
    var appName: String? { self == .illustrator ? "Illustrator" : self == .affinity ? "Affinity" : nil }
}

enum Renderer {
    /// Draws the stored image upright in the unit square, for each EXIF orientation.
    static let upright: [CGAffineTransform] = [
        .identity, .identity,
        CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1, ty: 0), CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1, ty: 1),
        CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 1), CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: 1, ty: 1),
        CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1), CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0),
        CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0),
    ]
    static let cannot = CollageError("A photo could not be prepared.")

    static func color(_ hex: String) -> CGColor {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        return CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1)
    }

    /// What draws a photo into the unit square, y up.
    private typealias Ink = (CGContext) throws -> Void
    private static func ink(_ im: CGImage, _ orientation: Int = 1) -> Ink {
        { ctx in
            ctx.concatenate(upright[orientation])
            ctx.draw(im, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    /// Draws one page with the origin at its bottom left; one unit is a millimeter.
    private static func draw(_ c: Collage, page: Int, in ctx: CGContext, photo: (Photo, Box) throws -> Ink) throws {
        let size = c.settings.pageSize
        ctx.setFillColor(color(c.settings.color))
        ctx.fill(CGRect(x: 0, y: 0, width: size.w, height: size.h))
        for p in c.placed(page, plan: c.plan(page), setter: Fonts.setter) {
            try autoreleasepool {
                if let item = p.item.photo {
                    let f = p.frame, b = p.box
                    ctx.saveGState()
                    defer { ctx.restoreGState() }
                    ctx.clip(to: CGRect(x: b.x, y: size.h - b.y - b.h, width: b.w, height: b.h))
                    ctx.translateBy(x: b.x + f.x, y: size.h - b.y - f.y - f.h)
                    ctx.scaleBy(x: f.w, y: f.h)
                    try photo(item, f)(ctx)
                }
                if let t = p.text { draw(t, height: size.h, in: ctx) }
            }
        }
    }

    /// Draws the color behind a text and its border, as shapes.
    private static func draw(_ shape: BorderShape, fill: String, height: Double, in ctx: CGContext) {
        func add(_ steps: [BorderShape.Step], closed: Bool = true) {
            func up(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: height - p.y) }
            for (i, s) in steps.enumerated() {
                switch s {
                case .line(let p): if i == 0 { ctx.move(to: up(p)) } else { ctx.addLine(to: up(p)) }
                case .curve(let a, let b, let p): ctx.addCurve(to: up(p), control1: up(a), control2: up(b))
                }
            }
            if closed { ctx.closePath() }
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if !fill.isEmpty {
            ctx.setFillColor(color(fill))
            add(shape.outline())
            ctx.fillPath()
        }
        ctx.setFillColor(color(shape.border.color))
        for ring in shape.rings {
            add(shape.outline(ring.lowerBound))
            add(shape.outline(ring.upperBound))
            ctx.fillPath(using: .evenOdd)
        }
        ctx.setStrokeColor(color(shape.border.color))
        ctx.setLineWidth(shape.line)
        ctx.setLineCap(shape.border.style == .dotted ? .round : .butt)
        for s in shape.strokes {
            ctx.setLineDash(phase: 0, lengths: [s.on, s.off])
            add(s.steps, closed: s.closed)
            ctx.strokePath()
        }
    }

    /// Draws text as text. One unit is a millimeter, y up, on a sheet `height` high.
    static func draw(_ t: TextDraw, height: Double, in ctx: CGContext) {
        let b = CGRect(x: t.box.x, y: height - t.box.y - t.box.h, width: t.box.w, height: t.box.h), k = TextSetter.point
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: b)
        if let border = t.border { draw(BorderShape(border, in: t.box), fill: t.fill, height: height, in: ctx) } else if !t.fill.isEmpty { ctx.setFillColor(color(t.fill)); ctx.fill(b) }
        ctx.textMatrix = .identity
        for l in t.lines where !l.runs.isEmpty {
            ctx.saveGState()
            ctx.translateBy(x: l.x, y: height - l.y)
            ctx.scaleBy(x: k, y: k)
            ctx.textPosition = .zero
            CTLineDraw(Fonts.line(l), ctx)
            ctx.restoreGState()
        }
    }

    /// The pixels a photo needs on its long side to be `dpi` where it is drawn.
    static func side(_ f: Box, _ dpi: Int) -> Int { Int((max(f.w, f.h) / 25.4 * Double(dpi)).rounded(.up)) }

    static func jpegData(_ im: CGImage, quality: Double, dpi: Int? = nil) throws -> Data {
        try encoded(im, .jpeg, quality: quality, dpi: dpi)
    }
    static func encoded(_ im: CGImage, _ type: UTType, quality: Double = 1, dpi: Int? = nil) throws -> Data {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { throw cannot }
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if let dpi { options[kCGImagePropertyDPIWidth] = dpi; options[kCGImagePropertyDPIHeight] = dpi }
        CGImageDestinationAddImage(d, im, options as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw cannot }
        return out as Data
    }

    /// The photo for the PDF: its own JPEG or PNG data where possible (Core Graphics stores
    /// a JPEG's bytes as they are), else decoded. `dpi` 0 = never scaled.
    private static func pdfInk(_ photo: Photo, _ f: Box, dpi: Int) throws -> Ink {
        let kind = PhotoReader.kind(of: photo.data)
        if kind == .svg {
            // At its own size, scaled by the context: AppKit draws a 1 × 1 image as a picture.
            return { ctx in
                let w = Double(photo.ratio) * 1000
                ctx.scaleBy(x: 1 / w, y: 1 / 1000)
                try SVG.draw(photo.data, in: CGRect(x: 0, y: 0, width: w, height: 1000), ctx)
            }
        }
        func jpeg(_ data: Data) -> CGImage? {
            CGDataProvider(data: data as CFData).flatMap { CGImage(jpegDataProviderSource: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
        }
        let smaller = dpi > 0 && Double(max(photo.width, photo.height)) > Double(side(f, dpi)) * 1.05
        if !smaller {
            if kind == .jpeg, let clean = JPEG.withoutMetadata(photo.data), let im = jpeg(clean) { return ink(im, PhotoReader.orientation(photo.data)) }
            if kind == .png, photo.frames == 1, PhotoReader.orientation(photo.data) == 1,
               let im = CGDataProvider(data: photo.data as CFData).flatMap({ CGImage(pngDataProviderSource: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }) { return ink(im) }
        }
        guard let im = PhotoReader.scaled(photo.data, side: smaller ? side(f, dpi) : max(photo.width, photo.height), frame: photo.frame) else { throw cannot }
        if kind?.isLossless == true { return ink(im) }
        guard let small = jpeg(try jpegData(im, quality: 0.95)) else { throw cannot }
        return ink(small)
    }

    typealias Step = (Int) throws -> Void

    static func pdf(_ c: Collage, title: String, dpi: Int = 0, step: Step = { _ in }) throws -> Data {
        let out = NSMutableData(), k = 72 / 25.4, size = c.settings.pageSize
        var media = CGRect(x: 0, y: 0, width: size.w * k, height: size.h * k)
        let info = [kCGPDFContextTitle: title, kCGPDFContextCreator: "Collage Arranger"] as CFDictionary
        guard let consumer = CGDataConsumer(data: out), let ctx = CGContext(consumer: consumer, mediaBox: &media, info) else { throw CollageError("The PDF could not be made.") }
        for page in 0..<c.pageCount {
            try step(page)
            ctx.beginPDFPage(nil)
            ctx.scaleBy(x: k, y: k)
            try draw(c, page: page, in: ctx) { try pdfInk($0, $1, dpi: dpi) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return out as Data
    }

    static func image(_ c: Collage, page: Int, dpi: Int) throws -> CGImage {
        let size = c.settings.pageSize, k = Double(dpi) / 25.4
        let w = Int((size.w * k).rounded()), h = Int((size.h * k).rounded())
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CollageError("The page is too large. Try a lower quality.") }
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: Double(w) / size.w, y: Double(h) / size.h)
        try draw(c, page: page, in: ctx) { photo, f in
            let want = side(f, dpi), svg = PhotoReader.kind(of: photo.data) == .svg
            guard let im = PhotoReader.scaled(photo.data, side: svg ? min(want, 10_000) : min(max(photo.width, photo.height), want * 2), frame: photo.frame) else { throw cannot }
            return ink(im)
        }
        guard let im = ctx.makeImage() else { throw CollageError("The page is too large. Try a lower quality.") }
        return im
    }

    static func imageData(_ c: Collage, page: Int, dpi: Int, type: UTType) throws -> Data {
        try encoded(image(c, page: page, dpi: dpi), type, quality: 0.95, dpi: dpi)
    }

    /// "Trip.jpg" becomes "Trip 1.jpg", "Trip 2.jpg" when there are several pages.
    static func numbered(_ url: URL, _ n: Int) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("\(url.deletingPathExtension().lastPathComponent) \(n)").appendingPathExtension(url.pathExtension)
    }

    static func files(_ format: OutputFormat, pages: Int, to url: URL) -> [URL] {
        format.isImage && pages > 1 ? (1...pages).map { numbered(url, $0) } : [url]
    }

    /// Writes the files and returns them.
    static func write(_ c: Collage, _ format: OutputFormat, dpi: Int, title: String, to url: URL, step: Step = { _ in }) throws -> [URL] {
        let files = files(format, pages: c.pageCount, to: url), at = dpi == 0 ? 300 : dpi
        switch format {
        case .pdf, .illustrator, .affinity: try pdf(c, title: title, dpi: dpi, step: step).write(to: url, options: .atomic)
        case .html: try WebPage.make(c, title: title, dpi: at, step: step).write(to: url, options: .atomic)
        case .jpeg, .png:
            for (page, file) in files.enumerated() {
                try step(page)
                try autoreleasepool { try imageData(c, page: page, dpi: at, type: format.type).write(to: file, options: .atomic) }
            }
        }
        return files
    }
}
