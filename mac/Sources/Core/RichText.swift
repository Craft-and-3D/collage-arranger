// SPEC.md §5: blocks of text with styles, and the list of fonts.

import Foundation

enum BlockKind: String, Codable, Sendable, CaseIterable {
    case h1, h2, h3, p
    /// The size a block starts with when it becomes one of these.
    var size: Double { switch self { case .h1: 36; case .h2: 24; case .h3: 18; case .p: 12 } }
}
enum TextAlign: String, Codable, Sendable, CaseIterable { case left, center, right }
enum TextFlow: String, Codable, Sendable, CaseIterable { case auto, ltr, rtl }
enum TextFit: String, Codable, Sendable, CaseIterable { case shrink, cut }

struct TextStyle: Hashable, Sendable {
    var bold = false, italic = false
    /// Empty for the block's own.
    var color = ""
}
struct TextRun: Equatable, Sendable {
    var text: String
    var style = TextStyle()
}
/// One of each for a whole block or caption.
struct TextLook: Equatable, Sendable {
    var font = "noto-sans"
    var size = 18.0
    var align = TextAlign.center
    var dir = TextFlow.auto
    var color = "#333333"
    /// Captions only: the color behind them, or empty for none.
    var fill = ""
    static let caption = TextLook(size: 9)
}
extension TextLook: Codable {
    private enum Key: CodingKey { case font, size, align, dir, color, fill }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        self.init(font: try c.decode(String.self, forKey: .font), size: try c.decode(Double.self, forKey: .size), align: try c.decode(TextAlign.self, forKey: .align),
                  dir: try c.decode(TextFlow.self, forKey: .dir), color: try c.decode(String.self, forKey: .color), fill: try c.decodeIfPresent(String.self, forKey: .fill) ?? "")
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(font, forKey: .font)
        try c.encode(size, forKey: .size)
        try c.encode(align, forKey: .align)
        try c.encode(dir, forKey: .dir)
        try c.encode(color, forKey: .color)
        if !fill.isEmpty { try c.encode(fill, forKey: .fill) }
    }
}
struct TextPart: Equatable, Sendable {
    var kind = BlockKind.p
    var look = TextLook()
    var runs: [TextRun] = []
    var words: String { runs.map(\.text).joined() }
    /// Left to right or right to left: as chosen, or by the first letter.
    var reads: TextFlow { look.dir != .auto ? look.dir : TextSetter.isRTL(words.unicodeScalars) ? .rtl : .ltr }
    /// The look when it reads the other way: left and right change sides.
    func turned(to dir: TextFlow) -> TextLook {
        var l = look
        if reads != dir { l.align = l.align == .left ? .right : l.align == .right ? .left : .center }
        l.dir = dir
        return l
    }
}
struct Caption: Equatable, Sendable {
    var runs: [TextRun] = []
    /// Nil looks as all captions do.
    var look: TextLook?
    var words: String { runs.map(\.text).joined() }
    var isEmpty: Bool { runs.isEmpty }
    init(_ text: String = "", look: TextLook? = nil) { (runs, self.look) = (text.isEmpty ? [] : [TextRun(text: text)], look) }
    init(runs: [TextRun], look: TextLook? = nil) { (self.runs, self.look) = (runs.tidy, look) }
}

/// A text in a place of its own.
struct TextBlock: Identifiable, Equatable, Sendable {
    var id = UUID()
    var fit = TextFit.shrink
    /// "#rrggbb", or empty for none.
    var fill = ""
    var border: Border?
    var parts = [TextPart()]
    var words: String { parts.map(\.words).joined(separator: "\n") }
    /// Its shape for the layout.
    static let ratio = 1.5
    static let sizes = 6.0...200.0, captionSizes = 5.0...36.0
}

extension [TextRun] {
    /// Neighbors that look the same are one, and none is empty.
    var tidy: [TextRun] {
        reduce(into: []) { out, r in
            if r.text.isEmpty { return }
            if let last = out.last, last.style == r.style { out[out.count - 1].text += r.text } else { out.append(r) }
        }
    }
}

enum FontGroup: String, Codable, Sendable, CaseIterable {
    case sans, serif, mono, hand
    var title: String { switch self { case .sans: "Sans Serif"; case .serif: "Serif"; case .mono: "Typewriter"; case .hand: "Handwritten" } }
}
struct FontInfo: Identifiable, Sendable {
    let id, name: String
    let group: FontGroup
    let file: String
    let italics: Bool
    /// For a font that comes with macOS: the one that takes its place elsewhere.
    let like: String?

    /// More files of Noto Sans, each for one script. They aren't fonts to choose.
    struct Script: Sendable {
        let info: FontInfo, covers: [ClosedRange<UInt32>], shaping: Shaping, region: Region?
    }
    /// How a script's letters are shaped: not at all, all that stand together, or each with its marks.
    enum Shaping: String, Decodable, Sendable { case none = "", word, cluster }
    /// Whose Chinese characters a text uses.
    enum Region: String, Sendable, CaseIterable {
        case simplified = "SC", traditional = "TC", japanese = "JP", korean = "KR"
        init(_ text: String) {
            let all = text.unicodeScalars
            self = all.contains { (0x3040...0x30FF).contains($0.value) } ? .japanese : all.contains { (0xAC00...0xD7A3).contains($0.value) } ? .korean
                : all.contains(where: FontInfo.traditional.contains) ? .traditional : .simplified
        }
    }

    static let (all, fallbacks, scripts, traditional): ([FontInfo], [String: String], [Script], Set<Unicode.Scalar>) = {
        struct List: Decodable {
            struct Own: Decodable { var id, name: String, group: FontGroup, file: String, italics: Bool }
            struct Mac: Decodable { var id, name, like: String }
            struct More: Decodable { var id, name, file, region: String, covers: [[UInt32]], shaping: Shaping }
            var fallback: [String: String], fonts: [Own], mac: [Mac], scripts: [More], traditional: String
        }
        guard let data = try? Data(contentsOf: Arrangement.folder.appendingPathComponent("fonts.json")), let list = try? JSONDecoder().decode(List.self, from: data)
        else { fatalError("fonts.json is missing from the app") }
        let own = list.fonts.map { FontInfo(id: $0.id, name: $0.name, group: $0.group, file: $0.file, italics: $0.italics, like: nil) }
        return (own + list.mac.map { m in
            let like = own.first { $0.id == m.like }!
            return FontInfo(id: m.id, name: m.name, group: like.group, file: like.file, italics: like.italics, like: m.like)
        }, list.fallback, list.scripts.map { s in
            Script(info: FontInfo(id: s.id, name: s.name, group: .sans, file: s.file, italics: false, like: nil), covers: s.covers.map { $0[0]...$0[1] }, shaping: s.shaping, region: Region(rawValue: s.region))
        }, Set(list.traditional.unicodeScalars))
    }()
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static func named(_ id: String) -> FontInfo? { byID[id] }
    private static let scriptsByID = Dictionary(uniqueKeysWithValues: scripts.map { ($0.info.id, $0) })
    static func script(_ id: String) -> Script? { scriptsByID[id] }
    /// For each region: the files of every script, its own Chinese characters before the others'.
    private static let ordered: [Region: [Script]] = Dictionary(uniqueKeysWithValues: Region.allCases.map { first in
        (first, scripts.filter { $0.region == nil } + scripts.filter { $0.region == first } + Region.allCases.filter { $0 != first }.flatMap { r in scripts.filter { $0.region == r } })
    })
    /// The scripts' files that are for a character.
    static func scripts(for u: Unicode.Scalar, _ region: Region) -> [Script] {
        u.value < 0x530 ? [] : ordered[region]!.filter { $0.covers.contains { $0.contains(u.value) } }
    }
    /// Where a character comes from when this font doesn't have it.
    var fallback: String { Self.fallbacks[group.rawValue]! }
}
