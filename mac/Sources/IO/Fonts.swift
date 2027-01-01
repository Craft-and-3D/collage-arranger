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
        private var widths: [String: Double] = [:]
        /// Letters shaped together, in ems.
        func width(_ text: String) -> Double {
            lock.lock()
            defer { lock.unlock() }
            if let w = widths[text] { return w }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: Fonts.plain.merging([kCTFontAttributeName as NSAttributedString.Key: font]) { $1 }))
            let w = CTLineGetTypographicBounds(line, nil, nil, nil) / em
            if widths.count > 20_000 { widths = [:] }
            widths[text] = w
            return w
        }
        func at(_ size: Double) -> CTFont {
            var slant = CGAffineTransform(a: 1, b: 0, c: 0.25, d: 1, tx: 0, ty: 0)
            return slanted ? CTFontCreateCopyWithAttributes(font, size, &slant, nil) : CTFontCreateCopyWithAttributes(font, size, nil, nil)
        }
    }
    /// No kerning, and only the ligatures a script can't do without.
    private nonisolated(unsafe) static let plain: [NSAttributedString.Key: Any] = [kCTKernAttributeName as NSAttributedString.Key: 0, kCTLigatureAttributeName as NSAttributedString.Key: 0]
    private static let lock = NSLock()
    private nonisolated(unsafe) static var faces: [Key: Face] = [:]
    private static func face(_ id: String, _ bold: Bool, _ italic: Bool) -> Face {
        let k = Key(font: id, bold: bold, italic: italic)
        lock.lock()
        defer { lock.unlock() }
        if let f = faces[k] { return f }
        let info = FontInfo.named(id) ?? FontInfo.script(id)?.info ?? FontInfo.named("noto-sans")!
        let made = (info.like == nil ? nil : Face(mac: k, info)) ?? Face(file: k, info)
        faces[k] = made
        return made
    }
    /// Where a character comes from: the font, its fallback or a script's file. Nil when none has it.
    private static func source(_ id: String, _ bold: Bool, _ italic: Bool, _ u: Unicode.Scalar, _ region: FontInfo.Region) -> (id: String, width: Double)? {
        if let w = face(id, bold, italic).advance(u) { return (id, w) }
        for other in [FontInfo.named(id)?.fallback ?? "noto-sans"] + FontInfo.scripts(for: u, region).map(\.info.id) {
            if let w = face(other, bold, italic).advance(u) { return (other, w) }
        }
        return nil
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

    private static let measure = Measure(source: source, shaped: { id, bold, text in face(id, bold, false).width(text) })
    static let setter = TextSetter(measure: measure)

    /// For the editor.
    static func font(_ id: String, _ style: TextStyle, size: Double) -> CTFont { face(id, style.bold, style.italic).at(size) }

    /// One line with no kerning and no ligatures, in points.
    static func line(_ l: TextDraw.Line) -> CTLine {
        var direction: CTWritingDirection = l.rtl ? .rightToLeft : .leftToRight
        let paragraph = withUnsafeBytes(of: &direction) { raw in
            CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: raw.baseAddress!)], 1)
        }
        let out = NSMutableAttributedString()
        var fonts: [ObjectIdentifier: CTFont] = [:], stretch = String.UnicodeScalarView(), drawing: Face?, color = ""
        // Stretches that one face draws in one color.
        func end() {
            guard !stretch.isEmpty, let f = drawing else { return }
            let font = fonts[ObjectIdentifier(f)] ?? f.at(l.size)
            fonts[ObjectIdentifier(f)] = font
            out.append(NSAttributedString(string: String(stretch), attributes: plain.merging([
                kCTFontAttributeName as NSAttributedString.Key: font, kCTForegroundColorAttributeName as NSAttributedString.Key: Renderer.color(color), kCTParagraphStyleAttributeName as NSAttributedString.Key: paragraph,
            ]) { $1 }))
            stretch = .init()
        }
        for letter in Letter.all(l.runs, look: TextLook(font: l.font), region: l.region, measure) {
            // Without any, Core Text finds a system font.
            let f = face(letter.source ?? l.font, letter.style.bold, letter.style.italic)
            if f !== drawing || letter.style.color != color { end(); drawing = f; color = letter.style.color }
            stretch.append(letter.scalar)
        }
        end()
        return CTLineCreateWithAttributedString(out as CFAttributedString)
    }

    /// The bundled files that draw a line where the font may be missing, each with the characters it draws.
    static func files(_ l: TextDraw.Line) -> [String: Set<Unicode.Scalar>] {
        let f = FontInfo.named(l.font)!
        var out: [String: Set<Unicode.Scalar>] = [:]
        for run in l.runs {
            let (bold, italic) = (run.style.bold, run.style.italic)
            out[file(f, bold: bold, italic: italic), default: []].formUnion([])
            for u in run.text.unicodeScalars {
                guard let id = source(f.like ?? f.id, bold, italic, u, l.region)?.id, let from = FontInfo.named(id) ?? FontInfo.script(id)?.info else { continue }
                out[file(from, bold: bold, italic: italic), default: []].insert(u)
            }
        }
        return out
    }
    /// A file for the HTML export: whole, or only what the text uses of the large Chinese, Japanese and Korean ones.
    static func data(_ file: String, for used: Set<Unicode.Scalar>) -> Data {
        let whole = data(file)
        guard whole.count > 1_000_000, let provider = CGDataProvider(data: whole as CFData), let cg = CGFont(provider) else { return whole }
        let font = CTFontCreateWithGraphicsFont(cg, 12, nil, nil)
        return CutFont.make(whole, keeping: used.compactMap { u in
            let units = Array(String(u).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) ? Int(glyphs[0]) : nil
        })
    }
}
