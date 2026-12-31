// Turns the collage into files (SPEC.md §6) with Core Graphics.

import CoreGraphics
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
        case .jpeg: "One image per sheet, numbered when there is more than one."
        case .png: "One image per sheet, with no compression loss, numbered when there is more than one."
        case .html: "One web page with everything inside."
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
    private static let cannot = CollageError("A photo could not be prepared.")

    static func color(_ hex: String) -> CGColor {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        return CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1)
    }

    /// Draws one page with the origin at its bottom left; one unit is a millimeter.
    private static func draw(_ c: Collage, page: Int, in ctx: CGContext, image: (Photo, Box) throws -> (CGImage, Int)) throws {
        let size = c.settings.pageSize, boxes = c.layout(page).boxes
        ctx.setFillColor(color(c.settings.color))
        ctx.fill(CGRect(x: 0, y: 0, width: size.w, height: size.h))
        for (photo, b) in zip(c.photos(on: page), boxes) {
            try autoreleasepool {
                let f = LayoutEngine.frame(ratio: photo.ratio, photo.crop, w: b.w, h: b.h)
                let (im, orientation) = try image(photo, f)
                ctx.saveGState()
                ctx.clip(to: CGRect(x: b.x, y: size.h - b.y - b.h, width: b.w, height: b.h))
                ctx.translateBy(x: b.x + f.x, y: size.h - b.y - f.y - f.h)
                ctx.scaleBy(x: f.w, y: f.h)
                ctx.concatenate(upright[orientation])
                ctx.draw(im, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                ctx.restoreGState()
            }
        }
    }

    /// The pixels a photo needs on its long side to be `dpi` where it is drawn.
    private static func side(_ f: Box, _ dpi: Int) -> Int { Int((max(f.w, f.h) / 25.4 * Double(dpi)).rounded(.up)) }

    private static func jpegData(_ im: CGImage, quality: Double, dpi: Int? = nil) throws -> Data {
        try encoded(im, .jpeg, quality: quality, dpi: dpi)
    }
    private static func encoded(_ im: CGImage, _ type: UTType, quality: Double = 1, dpi: Int? = nil) throws -> Data {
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
    private static func pdfImage(_ photo: Photo, _ f: Box, dpi: Int) throws -> (CGImage, Int) {
        let kind = PhotoReader.kind(of: photo.data)
        func jpeg(_ data: Data) -> CGImage? {
            CGDataProvider(data: data as CFData).flatMap { CGImage(jpegDataProviderSource: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
        }
        let smaller = dpi > 0 && Double(max(photo.width, photo.height)) > Double(side(f, dpi)) * 1.05
        if !smaller {
            if kind == .jpeg, let clean = JPEG.withoutMetadata(photo.data), let im = jpeg(clean) { return (im, PhotoReader.orientation(photo.data)) }
            if kind == .png, PhotoReader.orientation(photo.data) == 1,
               let im = CGDataProvider(data: photo.data as CFData).flatMap({ CGImage(pngDataProviderSource: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }) { return (im, 1) }
        }
        guard let im = PhotoReader.scaled(photo.data, side: smaller ? side(f, dpi) : max(photo.width, photo.height)) else { throw cannot }
        if kind?.isLossless == true { return (im, 1) }
        guard let small = jpeg(try jpegData(im, quality: 0.95)) else { throw cannot }
        return (small, 1)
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
            try draw(c, page: page, in: ctx) { try pdfImage($0, $1, dpi: dpi) }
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
            guard let im = PhotoReader.scaled(photo.data, side: min(max(photo.width, photo.height), side(f, dpi) * 2)) else { throw cannot }
            return (im, 1)
        }
        guard let im = ctx.makeImage() else { throw CollageError("The page is too large. Try a lower quality.") }
        return im
    }

    static func imageData(_ c: Collage, page: Int, dpi: Int, type: UTType) throws -> Data {
        try encoded(image(c, page: page, dpi: dpi), type, quality: 0.95, dpi: dpi)
    }

    static func escape(_ s: String) -> String {
        s.reduce(into: "") { out, ch in
            if let v = ch.unicodeScalars.first?.value, "&<>\"'".contains(ch) { out += "&#\(v);" } else { out.append(ch) }
        }
    }

    static func html(_ c: Collage, title: String, dpi: Int, step: Step = { _ in }) throws -> Data {
        let size = c.settings.pageSize
        func n(_ v: Double) -> String { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v) }
        func at(_ b: Box, _ w: Double, _ h: Double) -> String { "left:\(n(100 * b.x / w))%;top:\(n(100 * b.y / h))%;width:\(n(100 * b.w / w))%;height:\(n(100 * b.h / h))%" }
        let css = "body{margin:0;padding:4vmin;background:#e9e9e9;display:grid;gap:4vmin;justify-items:center}"
            + "section{position:relative;overflow:hidden;width:min(100%,calc(92vh*\(n(size.w / size.h))));aspect-ratio:\(n(size.w))/\(n(size.h));box-shadow:0 2px 14px #0003;print-color-adjust:exact;-webkit-print-color-adjust:exact}"
            + "div{position:absolute;overflow:hidden}img{position:absolute;display:block;max-width:none}"
            + "@page{size:\(n(size.w))mm \(n(size.h))mm;margin:0}@media print{body{display:block;padding:0;background:none}section{width:\(n(size.w))mm;height:\(n(size.h))mm;box-shadow:none;break-after:page;break-inside:avoid}section:last-child{break-after:auto}}"
        var out = Data("""
        <!doctype html>
        <html lang="en">
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <title>\(escape(title))</title>
        <style>\(css)</style>

        """.utf8)
        var count = 0
        for page in 0..<c.pageCount {
            try step(page)
            out.append(contentsOf: "<section style=\"background:\(c.settings.color)\">\n".utf8)
            for (photo, b) in zip(c.photos(on: page), c.layout(page).boxes) {
                try autoreleasepool {
                    let f = LayoutEngine.frame(ratio: photo.ratio, photo.crop, w: b.w, h: b.h)
                    guard let im = PhotoReader.scaled(photo.data, side: min(max(photo.width, photo.height), side(f, dpi))) else { throw cannot }
                    let png = PhotoReader.kind(of: photo.data)?.isLossless == true
                    let data = png ? try encoded(im, .png) : try jpegData(im, quality: 0.9)
                    count += 1
                    out.append(contentsOf: "<div style=\"\(at(b, size.w, size.h))\"><img alt=\"Photo \(count)\" style=\"\(at(f, b.w, b.h))\" src=\"data:image/\(png ? "png" : "jpeg");base64,".utf8)
                    out.append(data.base64EncodedData())
                    out.append(contentsOf: "\"></div>\n".utf8)
                }
            }
            out.append(contentsOf: "</section>\n".utf8)
        }
        out.append(contentsOf: "</html>\n".utf8)
        return out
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
        case .html: try html(c, title: title, dpi: at, step: step).write(to: url, options: .atomic)
        case .jpeg, .png:
            for (page, file) in files.enumerated() {
                try step(page)
                try autoreleasepool { try imageData(c, page: page, dpi: at, type: format.type).write(to: file, options: .atomic) }
            }
        }
        return files
    }
}
