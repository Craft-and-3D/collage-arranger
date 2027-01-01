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
        /// Points.
        var size: Double
        var part: Int
        var text: String { runs.map(\.text).joined() }
    }
    var box: Box
    var fill: String
    var kinds: [BlockKind]
    var lines: [Line]
    var scale: Double
    /// Some of it didn't fit.
    var cut: Bool
}

/// A character's advance in ems: font, bold, italic, character. Nil when neither the font nor its fallback has it.
typealias Advance = (String, Bool, Bool, Unicode.Scalar) -> Double?

struct TextSetter {
    var advance: Advance
    static let point = 25.4 / 72, leading = 1.3, slack = 0.001

    private struct Letter { var scalar: Unicode.Scalar, width: Double, style: TextStyle }
    private struct Word { var space: Letter?, letters: [Letter], width: Double }
    private struct Paragraph { var words: [Word], rtl: Bool }
    private struct Row { var letters: [Letter], width: Double, rtl: Bool }

    /// The direction of the first letter.
    private static func isRTL(_ letters: [Letter]) -> Bool {
        let first = letters.first {
            switch $0.scalar.properties.generalCategory { case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true; default: false }
        }
        guard let u = first?.scalar.value else { return false }
        return (0x590...0x8FF).contains(u) || (0xFB1D...0xFDFF).contains(u) || (0xFE70...0xFEFF).contains(u)
    }

    /// Words with their widths in ems, measured once for all sizes.
    private func measure(_ p: TextPart) -> [Paragraph] {
        var paragraphs: [[Letter]] = [[]], last: Unicode.Scalar?
        for run in p.runs {
            let style = TextStyle(bold: run.style.bold, italic: run.style.italic, color: run.style.color.isEmpty ? p.look.color : run.style.color)
            for u in run.text.unicodeScalars {
                defer { last = u }
                if u == "\n", last == "\r" { continue }
                if u == "\n" || u == "\r" { paragraphs.append([]); continue }
                let seen: Unicode.Scalar = u == "\t" ? " " : u
                paragraphs[paragraphs.count - 1].append(Letter(scalar: seen, width: advance(p.look.font, style.bold, style.italic, seen) ?? 1, style: style))
            }
        }
        return paragraphs.map { letters in
            var words: [Word] = [], space: Letter?, inWord = false
            for l in letters {
                if l.scalar == " " { if space == nil { space = l }; inWord = false; continue }
                if !inWord { words.append(Word(space: space, letters: [], width: 0)); space = nil; inWord = true }
                words[words.count - 1].letters.append(l)
                words[words.count - 1].width += l.width
            }
            return Paragraph(words: words, rtl: p.look.dir == .auto ? Self.isRTL(letters) : p.look.dir == .rtl)
        }
    }

    /// `em` in millimeters.
    private func rows(_ paragraphs: [Paragraph], em: Double, width: Double) -> [Row] {
        let room = (width + Self.slack) / em
        var out: [Row] = []
        for p in paragraphs {
            var line: [Letter] = [], used = 0.0
            func end() { out.append(Row(letters: line, width: used * em, rtl: p.rtl)) }
            for word in p.words {
                if !line.isEmpty, let space = word.space {
                    if used + space.width + word.width <= room { line.append(space); line += word.letters; used += space.width + word.width; continue }
                    end()
                }
                (line, used) = ([], 0)
                // A word wider than the line is broken; what is left goes on as a word.
                var left = word.width
                for (i, l) in word.letters.enumerated() {
                    if left > room, !line.isEmpty, used + l.width > room {
                        end()
                        (line, used) = ([], 0)
                        left = word.letters[i...].reduce(0) { $0 + $1.width }
                    }
                    line.append(l)
                    used += l.width
                }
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
        let measured = parts.map(measure), largest = parts.map(\.look.size).max()!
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
            return TextDraw.Line(runs: Self.runs(l.row.letters), x: inner.x + (inner.w - l.row.width) * share, y: start + l.baseline, w: l.row.width, rtl: l.row.rtl, font: look.font, size: l.size, part: l.part)
        }, scale: s / largest, cut: over != nil)
    }

    func block(_ t: TextBlock, in b: Box) -> TextDraw {
        let pad = min(3, b.w / 10, b.h / 10)
        return set(t.parts, t.fit, box: b, inner: Box(x: b.x + pad, y: b.y + pad, w: b.w - 2 * pad, h: b.h - 2 * pad), fill: t.fill, top: false)
    }

    /// Gives the bottom of each captioned photo's box to its caption.
    func captions(_ boxes: [Box], captions: [Caption], ratios: [Double], look: TextLook, lanes: Bool) -> [(box: Box, caption: TextDraw?)] {
        let parts = captions.map { TextPart(look: $0.look ?? look, runs: $0.runs) }
        let need = zip(boxes, parts).map { b, p -> Double in
            guard !p.words.isEmpty else { return 0 }
            let em = p.look.size * Self.point
            return 1.5 + Self.leading * em * Double(rows(measure(p), em: em, width: b.w).count)
        }
        return boxes.indices.map { i in
            let b = boxes[i]
            guard need[i] > 0 else { return (b, nil) }
            let mates = boxes.indices.filter { need[$0] > 0 && abs(boxes[$0].y - b.y) <= 0.01 && abs(boxes[$0].h - b.h) <= 0.01 }
            let c = min(mates.map { need[$0] }.max()!, 0.4 * b.h), h = b.h - c, w = lanes ? h * ratios[i] : b.w
            let under = Box(x: b.x, y: b.y + h + 1.5, w: b.w, h: max(0, c - 1.5))
            return (Box(x: b.x + (b.w - w) / 2, y: b.y, w: w, h: h), set([parts[i]], .shrink, box: under, inner: under, fill: "", top: true))
        }
    }
}
