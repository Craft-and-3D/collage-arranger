// Reading photos with ImageIO, and JPEG bytes without metadata for the PDF (SPEC.md §6).

import CoreGraphics
import Foundation
import ImageIO

enum PhotoReader {
    enum Kind { case jpeg, png, heic, webp, gif, tiff, avif, svg
        var ext: String {
            switch self {
            case .jpeg: "jpg"
            case .png: "png"
            case .heic: "heic"
            case .webp: "webp"
            case .gif: "gif"
            case .tiff: "tif"
            case .avif: "avif"
            case .svg: "svg"
            }
        }
        /// Kinds that can have see-through parts, or that shouldn't lose quality.
        var isLossless: Bool { [.png, .gif, .tiff, .webp, .avif].contains(self) }
    }

    /// By its first bytes, never by its name.
    static func kind(of data: Data) -> Kind? {
        let b = [UInt8](data.prefix(12))
        guard b.count == 12 else { return nil }
        if b[0] == 0xFF, b[1] == 0xD8 { return .jpeg }
        if b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E { return .png }
        if b.starts(with: Array("GIF".utf8)) { return .gif }
        if b.starts(with: [0x49, 0x49, 0x2A, 0]) || b.starts(with: [0x4D, 0x4D, 0, 0x2A]) { return .tiff }
        if b[8...].elementsEqual("WEBP".utf8) { return .webp }
        if b[4..<8].elementsEqual("ftyp".utf8) {
            let brand = String(decoding: b[8...], as: UTF8.self)
            if ["avif", "avis"].contains(brand) { return .avif }
            if ["heic", "heix", "hevc", "hevx", "mif1", "msf1"].contains(brand) { return .heic }
        }
        return b.contains(0x3C) && SVG.isSVG(data) ? .svg : nil
    }

    static func source(_ data: Data) -> (CGImageSource, Int)? {
        guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0 else { return nil }
        return (s, CGImageSourceGetPrimaryImageIndex(s))
    }

    static func orientation(_ data: Data) -> Int {
        guard let (s, i) = source(data), let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any],
              let o = p[kCGImagePropertyOrientation] as? Int, (1...8).contains(o) else { return 1 }
        return o
    }

    static func read(_ data: Data, name: String) throws -> Photo {
        guard data.count <= Limits.photoBytes else { throw CollageError("is over 100 MB") }
        guard let kind = kind(of: data) else { throw CollageError("isn’t a picture Collage Arranger can read. Use JPEG, PNG, HEIC, WebP, GIF, TIFF or SVG") }
        if kind == .svg {
            let size = try SVG.prepare(data)
            return Photo(id: UUID(), name: name, data: data, width: Int(size.width.rounded()), height: Int(size.height.rounded()), ratio: size.width / size.height)
        }
        guard let (s, i) = source(data), let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
        else { throw CollageError("can’t be opened") }
        guard w <= 100_000, h <= 100_000, w * h <= Limits.pixels else { throw CollageError("is over 100 megapixels") }
        let sideways = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let (width, height) = sideways ? (h, w) : (w, h)
        let frames = [.gif, .png, .webp].contains(kind) ? CGImageSourceGetCount(s) : 1
        return Photo(id: UUID(), name: name, data: data, width: width, height: height, ratio: Double(width) / Double(height), frames: frames)
    }

    /// The photo upright, at most `side` pixels on its long side. `frame` picks an animation's still.
    static func scaled(_ data: Data, side: Int, frame: Int = 0) -> CGImage? {
        if kind(of: data) == .svg { return SVG.picture(data, side: max(1, side)) }
        guard let (s, first) = source(data) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, frame > 0 ? min(frame, CGImageSourceGetCount(s) - 1) : first, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, side),
        ] as CFDictionary)
    }
}

enum JPEG {
    /// The same image data without EXIF (camera, place), XMP, comments and anything after its
    /// end. Keeps the color profile and what decoding needs. Nil when it isn't a plain JPEG.
    static func withoutMetadata(_ input: Data) -> Data? {
        let d = [UInt8](input)
        guard d.count > 4, d[0] == 0xFF, d[1] == 0xD8 else { return nil }
        var out = Data(d[0..<2]), at = 2
        while at + 4 <= d.count {
            guard d[at] == 0xFF else { return nil }
            let marker = d[at + 1]
            if marker == 0xFF { at += 1; continue }
            let next = at + 2 + (Int(d[at + 2]) << 8 | Int(d[at + 3]))
            guard next > at + 3, next <= d.count else { return nil }
            if marker == 0xDA {
                var end = next
                while end + 1 < d.count, !(d[end] == 0xFF && d[end + 1] == 0xD9) { end += 1 }
                out.append(contentsOf: d[at..<min(d.count, end + 2)])
                return out
            }
            let isProfile = marker == 0xE2 && d[(at + 4)..<next].starts(with: "ICC_PROFILE".utf8)
            let metadata = (0xE1...0xEF).contains(marker) && marker != 0xEE && !isProfile || marker == 0xFE
            if !metadata { out.append(contentsOf: d[at..<next]) }
            at = next
        }
        return nil
    }
}
