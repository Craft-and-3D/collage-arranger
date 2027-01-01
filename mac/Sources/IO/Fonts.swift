// The fonts (SPEC.md §5): their widths, and lines ready to draw.

import CoreText
import Foundation

enum Fonts {
    private struct Key: Hashable { var font: String, bold, italic: Bool }
    /// One file of a font, or one style of a font that comes with macOS.
    private final class Face: @unchecked Sendable {
        let font: CTFont, em: Double
        /// Italic that the font doesn't have: drawn slanted.
        let slanted: Bool
        private let lock = NSLock()
        private var known: [Unicode.Scalar: Double?] = [:]

        init(file k: Key, _ f: FontInfo) {
            let name = Fonts.file(f, bold: k.bold, italic: k.italic)
            guard let provider = CGDataProvider(data: Fonts.data(name) as CFData), let cg = CGFont(provider) else { fatalError("\(name) is damaged") }
            em = Double(cg.unitsPerEm)
            font = CTFontCreateWithGraphicsFont(cg, em, nil, nil)
            slanted = k.italic && !f.italics
        }
        /// Nil when this Mac doesn't have it.
        init?(mac k: Key, _ f: FontInfo) {
            let plain = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: f.name] as CFDictionary), 1000, nil)
            guard CTFontCopyFamilyName(plain) as String == f.name else { return nil }
            func with(_ traits: CTFontSymbolicTraits) -> CTFont? {
                guard let made = CTFontCreateCopyWithSymbolicTraits(plain, 1000, nil, traits, [.traitBold, .traitItalic]), CTFontCopyFamilyName(made) as String == f.name,
                      CTFontGetSymbolicTraits(made).intersection([.traitBold, .traitItalic]) == traits else { return nil }
                return made
            }
            let bold: CTFontSymbolicTraits = k.bold ? .traitBold : []
            let exact = with(k.italic ? bold.union(.traitItalic) : bold)
            em = 1000
            font = exact ?? with(bold) ?? plain
            slanted = k.italic && exact == nil
        }

        func advance(_ u: Unicode.Scalar) -> Double? {
            // Scripts whose letters join are left to the system.
            if (0x600...0x8FF).contains(u.value) || (0x900...0xDFF).contains(u.value) || (0xFB50...0xFDFF).contains(u.value) || (0xFE70...0xFEFE).contains(u.value) { return nil }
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
        func at(_ size: Double) -> CTFont {
            var slant = CGAffineTransform(a: 1, b: 0, c: 0.25, d: 1, tx: 0, ty: 0)
            return slanted ? CTFontCreateCopyWithAttributes(font, size, &slant, nil) : CTFontCreateCopyWithAttributes(font, size, nil, nil)
        }
    }
    private static let lock = NSLock()
    private nonisolated(unsafe) static var faces: [Key: Face] = [:]
    private static func face(_ id: String, _ bold: Bool, _ italic: Bool) -> Face {
        let k = Key(font: id, bold: bold, italic: italic)
        lock.lock()
        defer { lock.unlock() }
        if let f = faces[k] { return f }
        let info = FontInfo.named(id) ?? FontInfo.named("open-sans")!
        let made = (info.like == nil ? nil : Face(mac: k, info)) ?? Face(file: k, info)
        faces[k] = made
        return made
    }
    /// The font's own face, or its fallback's. Nil when neither has the character.
    private static func face(_ id: String, _ style: TextStyle, for u: Unicode.Scalar) -> Face? {
        let own = face(id, style.bold, style.italic)
        if own.advance(u) != nil { return own }
        let other = face(FontInfo.named(id)?.fallback ?? "open-sans", style.bold, style.italic)
        return other.advance(u) != nil ? other : nil
    }

    /// A bundled file's name, without .ttf.
    static func file(_ f: FontInfo, bold: Bool, italic: Bool) -> String {
        let slant = italic && f.italics
        return "\(f.file)-" + (bold ? (slant ? "BoldItalic" : "Bold") : slant ? "Italic" : "Regular")
    }
    static func data(_ file: String) -> Data {
        guard let data = try? Data(contentsOf: Arrangement.folder.appendingPathComponent("fonts/\(file).ttf")) else { fatalError("\(file).ttf is missing from the app") }
        return data
    }
    /// True when this Mac has it.
    static func has(_ f: FontInfo) -> Bool { f.like == nil || Face(mac: Key(font: f.id, bold: false, italic: false), f) != nil }

    static let setter = TextSetter { id, bold, italic, u in face(id, TextStyle(bold: bold, italic: italic), for: u)?.advance(u) }

    /// For the editor.
    static func font(_ id: String, _ style: TextStyle, size: Double) -> CTFont { face(id, style.bold, style.italic).at(size) }

    /// One line with no kerning and no ligatures, in points.
    static func line(_ l: TextDraw.Line) -> CTLine {
        var direction: CTWritingDirection = l.rtl ? .rightToLeft : .leftToRight
        let paragraph = withUnsafeBytes(of: &direction) { raw in
            CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: raw.baseAddress!)], 1)
        }
        let out = NSMutableAttributedString()
        for run in l.runs {
            var fonts: [ObjectIdentifier: CTFont] = [:]
            // Stretches that one face draws.
            var stretch = "", drawing: Face?
            func end() {
                guard !stretch.isEmpty, let f = drawing else { return }
                let font = fonts[ObjectIdentifier(f)] ?? f.at(l.size)
                fonts[ObjectIdentifier(f)] = font
                out.append(NSAttributedString(string: stretch, attributes: [
                    kCTFontAttributeName as NSAttributedString.Key: font, kCTForegroundColorAttributeName as NSAttributedString.Key: Renderer.color(run.style.color),
                    kCTKernAttributeName as NSAttributedString.Key: 0, kCTLigatureAttributeName as NSAttributedString.Key: 0, kCTParagraphStyleAttributeName as NSAttributedString.Key: paragraph,
                ]))
                stretch = ""
            }
            for u in run.text.unicodeScalars {
                // Without any, Core Text finds a system font.
                let f = face(l.font, run.style, for: u) ?? face(l.font, run.style.bold, run.style.italic)
                if f !== drawing { end(); drawing = f }
                stretch.unicodeScalars.append(u)
            }
            end()
        }
        return CTLineCreateWithAttributedString(out as CFAttributedString)
    }

    /// The bundled files that draw a run where the font may be missing, and the names CSS knows them by.
    static func files(_ id: String, _ run: TextRun) -> [String] {
        let f = FontInfo.named(id)!, own = f.like ?? f.id, missing = run.text.unicodeScalars.contains { $0 != " " && face(own, run.style.bold, run.style.italic).advance($0) == nil }
        return [file(f, bold: run.style.bold, italic: run.style.italic)] + (missing ? [file(FontInfo.named(f.fallback)!, bold: run.style.bold, italic: run.style.italic)] : [])
    }
}
