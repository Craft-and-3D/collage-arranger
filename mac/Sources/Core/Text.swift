// SPEC.md §5 and §3 Captions: breaking, fitting and placing text. Pure Swift; the widths come in.

import Foundation

/// Text in its place, ready to draw: each line's left end and baseline, on the sheet.
struct TextDraw: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        /// In reading order, every one with its own color.
        var runs: [TextRun]
        var x, y, w: Double
        var rtl: Bool
        var font: String
        var region: FontInfo.Region
        /// Points.
        var size: Double
        var part: Int
        var text: String { runs.map(\.text).joined() }
    }
    var box: Box
    var fill: String
    var border: Border?
    var kinds: [BlockKind]
    var lines: [Line]
    var scale: Double
    /// Some of it didn't fit.
    var cut: Bool
}

/// A character, where it comes from, and how it goes with the one before it.
struct Letter {
    var scalar: Unicode.Scalar, width: Double, style: TextStyle
    /// The font or the script's file that draws it. Nil when none has it.
    var source: String?
    var shaping: FontInfo.Shaping
    /// It belongs to the cluster of the character before it.
    var goesOn: Bool

    /// True when they are shaped together.
    func together(with next: Letter) -> Bool {
        shaping != .none && source == next.source && shaping == next.shaping && style.bold == next.style.bold && style.italic == next.style.italic && (shaping == .word || next.goesOn)
    }
    var isMark: Bool { Self.isMark(scalar) }
    static func isMark(_ u: Unicode.Scalar) -> Bool {
        if u == "\u{200C}" || u == "\u{200D}" { return true }
        switch u.properties.generalCategory { case .nonspacingMark, .spacingMark, .enclosingMark: return true; default: return false }
    }
    private static let joiners: Set<UInt32> = [0x94D, 0x9CD, 0xA4D, 0xACD, 0xB4D, 0xBCD, 0xC4D, 0xCCD, 0xD4D, 0xDCA, 0x1039, 0x17D2, 0xE40, 0xE41, 0xE42, 0xE43, 0xE44, 0xEC0, 0xEC1, 0xEC2, 0xEC3, 0xEC4]
    private static let noStart = Set("、。，．・：；？！）］｝〕〉》」』】〙〗〟ー々ゝゞヽヾぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ…‥,.:;!?)]}”’%ๆฯໆຯ၊။។៕".unicodeScalars), noEnd = Set("（［｛〔〈《「『【〘〖〝([{“‘".unicodeScalars)
    private var isWide: Bool {
        switch scalar.value { case 0x2E80...0x2FDF, 0x3000...0x30FF, 0x3105...0x312F, 0x31A0...0x9FFF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF: true; default: false }
    }
    /// True when a line can end between these two without a space.
    func parts(from next: Letter) -> Bool {
        if next.isMark || Self.noStart.contains(next.scalar) || Self.noEnd.contains(scalar) { return false }
        return isWide || next.isWide || shaping == .cluster && next.shaping == .cluster && !next.goesOn
    }

    /// The letters of a text, without its line ends' meaning.
    static func all(_ runs: [TextRun], look: TextLook, region: FontInfo.Region, _ m: Measure) -> [Letter] {
        var out: [Letter] = []
        for run in runs {
            let style = TextStyle(bold: run.style.bold, italic: run.style.italic, color: run.style.color.isEmpty ? look.color : run.style.color)
            for u in run.text.unicodeScalars {
                let seen: Unicode.Scalar = u == "\t" ? " " : u, last = out.last, end = u == "\n" || u == "\r"
                let from = end ? nil : m.source(look.font, style.bold, style.italic, seen, region)
                let source = (u == "\u{200C}" || u == "\u{200D}") && last.map { $0.shaping != .none } == true ? last?.source : from?.id
                let plain = source == nil || u.properties.generalCategory == .decimalNumber
                out.append(Letter(scalar: seen, width: end ? 0 : from?.width ?? 1, style: style, source: source, shaping: plain ? .none : FontInfo.script(source!)?.shaping ?? .none,
                                  goesOn: last.map { isMark(u) || u.value == 0xE33 || u.value == 0xEB3 || joiners.contains($0.scalar.value) } ?? false))
                if u.value == 0x103A, out.count > 2 { out[out.count - 2].goesOn = true }
            }
        }
        return out
    }
}

/// Widths, in ems.
struct Measure {
    /// Font, bold, italic, character, region: what draws it and its advance there. Nil when nothing has it.
    var source: (String, Bool, Bool, Unicode.Scalar, FontInfo.Region) -> (id: String, width: Double)?
    /// Letters that are shaped together, all from one file: the file's id, bold, text.
    var shaped: (String, Bool, String) -> Double

    func width(_ letters: ArraySlice<Letter>) -> Double {
        var out = 0.0, i = letters.startIndex
        while i < letters.endIndex {
            var j = i + 1
            if letters[i].shaping == .none { out += letters[i].width } else {
                while j < letters.endIndex, letters[j - 1].together(with: letters[j]) { j += 1 }
                var text = String.UnicodeScalarView()
                text.append(contentsOf: letters[i..<j].map(\.scalar))
                out += shaped(letters[i].source!, letters[i].style.bold, String(text))
            }
            i = j
        }
        return out
    }
}

struct TextSetter {
    var measure: Measure
    static let point = 25.4 / 72, leading = 1.3, slack = 0.001

    private struct Word { var space: Letter?, letters: [Letter], width: Double }
    private struct Paragraph { var words: [Word], rtl: Bool }
    private struct Row { var letters: [Letter], width: Double, rtl: Bool }

    /// The direction of the first letter.
    static func isRTL(_ text: some Sequence<Unicode.Scalar>) -> Bool {
        let first = text.first {
            switch $0.properties.generalCategory { case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true; default: false }
        }
        guard let u = first?.value else { return false }
        return (0x590...0x8FF).contains(u) || (0xFB1D...0xFDFF).contains(u) || (0xFE70...0xFEFF).contains(u)
    }

    /// Words with their widths in ems, measured once for all sizes.
    private func words(_ p: TextPart) -> [Paragraph] {
        var paragraphs: [[Letter]] = [[]], last: Unicode.Scalar?
        for l in Letter.all(p.runs, look: p.look, region: .init(p.words), measure) {
            defer { last = l.scalar }
            if l.scalar == "\n", last == "\r" { continue }
            if l.scalar == "\n" || l.scalar == "\r" { paragraphs.append([]) } else { paragraphs[paragraphs.count - 1].append(l) }
        }
        return paragraphs.map { letters in
            var words: [Word] = [], space: Letter?, inWord = false
            for l in letters {
                if l.scalar == " " { if space == nil { space = l }; inWord = false; continue }
                if !inWord || words.last!.letters.last!.parts(from: l) { words.append(Word(space: space, letters: [], width: 0)); space = nil; inWord = true }
                words[words.count - 1].letters.append(l)
            }
            for i in words.indices { words[i].width = measure.width(words[i].letters[...]) }
            return Paragraph(words: words, rtl: p.look.dir == .auto ? Self.isRTL(letters.map(\.scalar)) : p.look.dir == .rtl)
        }
    }

    /// How many letters go on the line, and their width: as many as fit, but at least one. Shaped letters only as whole clusters, measured again. Nil when it can't be broken.
    private func fitting(_ word: ArraySlice<Letter>, _ room: Double) -> (Int, Double)? {
        let shaped = word.contains { $0.shaping != .none }
        var best: (Int, Double)?, sum = 0.0
        for i in word.indices.dropFirst() {
            sum += word[i - 1].width
            if word[i].goesOn, word[i - 1].together(with: word[i]) { continue }
            let w = shaped ? measure.width(word[word.startIndex..<i]) : sum
            if best != nil, w > room { break }
            best = (i - word.startIndex, w)
        }
        return best
    }

    /// `em` in millimeters.
    private func rows(_ paragraphs: [Paragraph], em: Double, width: Double) -> [Row] {
        let room = (width + Self.slack) / em
        var out: [Row] = []
        for p in paragraphs {
            var line: [Letter] = [], used = 0.0
            func end() { out.append(Row(letters: line, width: used * em, rtl: p.rtl)) }
            for word in p.words {
                let gap = word.space?.width ?? 0
                if !line.isEmpty {
                    if used + gap + word.width <= room { if let space = word.space { line.append(space) }; line += word.letters; used += gap + word.width; continue }
                    end()
                }
                // A word wider than the line is broken; what is left goes on as a word.
                var rest = word.letters[...], left = word.width
                while left > room, let (n, w) = fitting(rest, room) {
                    (line, used) = (Array(rest.prefix(n)), w)
                    end()
                    rest = rest.dropFirst(n)
                    left = measure.width(rest)
                }
                (line, used) = (Array(rest), left)
            }
            end()
        }
        return out
    }

    private static func runs(_ letters: [Letter]) -> [TextRun] {
        letters.reduce(into: []) { out, l in
            if out.last?.style == l.style { out[out.count - 1].text.unicodeScalars.append(l.scalar) } else { out.append(TextRun(text: String(l.scalar), style: l.style)) }
        }
    }

    /// Sets the blocks in `inner`; the drawing covers `box`.
    func set(_ parts: [TextPart], _ fit: TextFit, box: Box, inner: Box, fill: String, top: Bool) -> TextDraw {
        struct Placed { var row: Row, part: Int, size, baseline, bottom: Double }
        let measured = parts.map(words), largest = parts.map(\.look.size).max()!
        func place(_ s: Double) -> [Placed] {
            var out: [Placed] = [], y = 0.0
            for (i, p) in parts.enumerated() {
                let size = p.look.size * s / largest, em = size * Self.point
                if i > 0 { y += 0.5 * em }
                for row in rows(measured[i], em: em, width: inner.w) {
                    out.append(Placed(row: row, part: i, size: size, baseline: y + (Self.leading / 2 + 0.35) * em, bottom: y + Self.leading * em))
                    y += Self.leading * em
                }
            }
            return out
        }
        var s = largest, all = place(s)
        if fit == .shrink { while all.last!.bottom > inner.h + Self.slack, s - 0.5 >= 4 { s -= 0.5; all = place(s) } }
        let over = all.indices.first { $0 > 0 && all[$0].bottom > inner.h + Self.slack }, shown = all[..<(over ?? all.count)]
        let start = top ? inner.y : inner.y + (inner.h - shown.last!.bottom) / 2
        return TextDraw(box: box, fill: fill, kinds: parts.map(\.kind), lines: shown.map { l in
            let look = parts[l.part].look, share = look.align == .left ? 0 : look.align == .center ? 0.5 : 1
            return TextDraw.Line(runs: Self.runs(l.row.letters), x: inner.x + (inner.w - l.row.width) * share, y: start + l.baseline, w: l.row.width, rtl: l.row.rtl, font: look.font, region: .init(parts[l.part].words), size: l.size, part: l.part)
        }, scale: s / largest, cut: over != nil)
    }

    func block(_ t: TextBlock, in b: Box) -> TextDraw {
        let pad = t.border.map { BorderShape($0, in: b).padding } ?? Border.plainPadding(b)
        var out = set(t.parts, t.fit, box: b, inner: Box(x: b.x + pad, y: b.y + pad, w: b.w - 2 * pad, h: b.h - 2 * pad), fill: t.fill, top: false)
        out.border = t.border
        return out
    }

    /// Gives the bottom of each captioned photo's box to its caption.
    func captions(_ boxes: [Box], captions: [Caption], ratios: [Double], look: TextLook, lanes: Bool) -> [(box: Box, caption: TextDraw?)] {
        let parts = captions.map { TextPart(look: $0.look ?? look, runs: $0.runs) }
        // A color behind a caption goes up to the photo, with the same space on the other sides of the text.
        let sides = zip(boxes, parts).map { b, p in p.look.fill.isEmpty ? 0 : min(1.5, b.w / 10) }
        let need = boxes.indices.map { i -> Double in
            let b = boxes[i], p = parts[i]
            guard !p.words.isEmpty else { return 0 }
            let em = p.look.size * Self.point
            return (p.look.fill.isEmpty ? 1.5 : 3) + Self.leading * em * Double(rows(words(p), em: em, width: b.w - 2 * sides[i]).count)
        }
        return boxes.indices.map { i in
            let b = boxes[i]
            guard need[i] > 0 else { return (b, nil) }
            let mates = boxes.indices.filter { need[$0] > 0 && abs(boxes[$0].y - b.y) <= 0.01 && abs(boxes[$0].h - b.h) <= 0.01 }
            let c = min(mates.map { need[$0] }.max()!, 0.4 * b.h), h = b.h - c, w = lanes ? h * ratios[i] : b.w
            let fill = parts[i].look.fill, under = Box(x: b.x + sides[i], y: b.y + h + 1.5, w: b.w - 2 * sides[i], h: max(0, c - (fill.isEmpty ? 1.5 : 3)))
            let whole = fill.isEmpty ? under : Box(x: b.x, y: b.y + h, w: b.w, h: c)
            return (Box(x: b.x + (b.w - w) / 2, y: b.y, w: w, h: h), set([parts[i]], .shrink, box: whole, inner: under, fill: fill, top: true))
        }
    }
}
