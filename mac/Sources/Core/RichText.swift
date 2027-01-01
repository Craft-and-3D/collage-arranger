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
struct TextLook: Equatable, Codable, Sendable {
    var font = "open-sans"
    var size = 18.0
    var align = TextAlign.center
    var dir = TextFlow.auto
    var color = "#333333"
    static let caption = TextLook(size: 9)
}
struct TextPart: Equatable, Sendable {
    var kind = BlockKind.p
    var look = TextLook()
    var runs: [TextRun] = []
    var words: String { runs.map(\.text).joined() }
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

    static let (all, fallbacks): ([FontInfo], [String: String]) = {
        struct List: Decodable {
            struct Own: Decodable { var id, name: String, group: FontGroup, file: String, italics: Bool }
            struct Mac: Decodable { var id, name, like: String }
            var fallback: [String: String], fonts: [Own], mac: [Mac]
        }
        guard let data = try? Data(contentsOf: Arrangement.folder.appendingPathComponent("fonts.json")), let list = try? JSONDecoder().decode(List.self, from: data)
        else { fatalError("fonts.json is missing from the app") }
        let own = list.fonts.map { FontInfo(id: $0.id, name: $0.name, group: $0.group, file: $0.file, italics: $0.italics, like: nil) }
        return (own + list.mac.map { m in
            let like = own.first { $0.id == m.like }!
            return FontInfo(id: m.id, name: m.name, group: like.group, file: like.file, italics: like.italics, like: m.like)
        }, list.fallback)
    }()
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static func named(_ id: String) -> FontInfo? { byID[id] }
    /// Where a character comes from when this font doesn't have it.
    var fallback: String { Self.fallbacks[group.rawValue]! }
}
