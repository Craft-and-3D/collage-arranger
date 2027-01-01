// The fonts both apps carry (SPEC.md §5): their widths, and lines ready to draw.

import CoreText
import Foundation

enum Fonts {
    private struct Key: Hashable { var font: TextFont, bold: Bool }
    private final class Face: @unchecked Sendable {
        let data: Data, font: CTFont, em: Double
        private let lock = NSLock()
        private var known: [Unicode.Scalar: Double?] = [:]

        init(_ k: Key) {
            let url = Arrangement.folder.appendingPathComponent("fonts/\(Fonts.file(k.font, bold: k.bold)).ttf")
            guard let data = try? Data(contentsOf: url), let provider = CGDataProvider(data: data as CFData), let cg = CGFont(provider) else { fatalError("\(url.lastPathComponent) is missing from the app") }
            self.data = data
            em = Double(cg.unitsPerEm)
            font = CTFontCreateWithGraphicsFont(cg, em, nil, nil)
        }

        func advance(_ u: Unicode.Scalar) -> Double? {
            lock.lock()
            defer { lock.unlock() }
            if let w = known[u] { return w }
            let units = Array(String(u).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count), size = CGSize.zero
            let has = CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) && glyphs[0] != 0
            if has { CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &size, 1) }
            let w = has ? size.width / em : nil
            known[u] = .some(w)
            return w
        }
    }
    private static let faces: [Key: Face] = Dictionary(uniqueKeysWithValues: TextFont.allCases.flatMap { f in [false, true].map { Key(font: f, bold: $0) } }.map { ($0, Face($0)) })
    private static func face(_ font: TextFont, _ bold: Bool) -> Face { faces[Key(font: font, bold: bold)]! }

    static func file(_ font: TextFont, bold: Bool) -> String {
        let name = switch font { case .sans: "Heebo"; case .serif: "FrankRuhlLibre"; case .hand: "AmaticSC" }
        return name + (bold ? "-Bold" : "-Regular")
    }
    static func data(_ font: TextFont, bold: Bool) -> Data { face(font, bold).data }

    static let setter = TextSetter { face($0, $1).advance($2) }

    /// One line with no kerning and no ligatures, in points.
    static func line(_ text: String, _ font: TextFont, bold: Bool, size: Double, rtl: Bool, color: CGColor) -> CTLine {
        var direction: CTWritingDirection = rtl ? .rightToLeft : .leftToRight
        let style = withUnsafeBytes(of: &direction) { raw in
            CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: raw.baseAddress!)], 1)
        }
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: CTFontCreateCopyWithAttributes(face(font, bold).font, size, nil, nil),
            kCTForegroundColorAttributeName: color, kCTKernAttributeName: 0, kCTLigatureAttributeName: 0, kCTParagraphStyleAttributeName: style,
        ]
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)!)
    }
}
