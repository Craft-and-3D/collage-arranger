// SPEC.md §5 and §3 Captions: breaking, fitting and placing text. Pure Swift; the widths come in.

import Foundation

enum TextAlign: String, Codable, Sendable, CaseIterable { case left, center, right }

struct TextBlock: Identifiable, Equatable, Sendable {
    var id = UUID()
    var text = ""
    var font = TextFont.sans
    var bold = false
    var size = 18.0
    var align = TextAlign.center
    var color = "#333333"
    /// "#rrggbb", or empty for none.
    var fill = ""
    /// Its shape for the layout.
    static let ratio = 1.5
    static let sizes = 6.0...200.0, captionSizes = 5.0...36.0
}

/// Text in its place, ready to draw: each line's left end and baseline, on the sheet.
struct TextDraw: Equatable, Sendable {
    struct Line: Equatable, Sendable { var text: String, x, y, w: Double, rtl: Bool }
    var box: Box
    var fill, color: String
    var font: TextFont
    var bold: Bool
    var size: Double
    var lines: [Line]
}

/// A character's advance in ems in one font; nil when the font doesn't have it.
typealias Advance = (TextFont, Bool, Unicode.Scalar) -> Double?

struct TextSetter {
    var advance: Advance
    static let point = 25.4 / 72, leading = 1.3, slack = 0.001

    struct Line: Equatable { var text: String, w: Double }
    private struct Word { var scalars: [Unicode.Scalar], widths: [Double] }

    private func words(_ text: String, _ font: TextFont, _ bold: Bool) -> [[Word]] {
        // By scalars: as characters, "\r\n" would be one.
        var paragraphs: [[Word]] = [[]], word: [Unicode.Scalar] = [], last: Unicode.Scalar?
        func end() {
            if !word.isEmpty { paragraphs[paragraphs.count - 1].append(Word(scalars: word, widths: word.map { advance(font, bold, $0) ?? 1 })) }
            word = []
        }
        for u in text.unicodeScalars {
            switch u {
            case "\n" where last == "\r": break
            case "\n", "\r": end(); paragraphs.append([])
            case " ", "\t": end()
            default: word.append(u)
            }
            last = u
        }
        end()
        return paragraphs
    }

    private func lines(_ paragraphs: [[Word]], space: Double, scale: Double, width: Double) -> [Line] {
        func string(_ s: ArraySlice<Unicode.Scalar>) -> String { var out = String.UnicodeScalarView(); out.append(contentsOf: s); return String(out) }
        let room = (width + Self.slack) / scale
        var out: [Line] = []
        for words in paragraphs {
            var line = "", used = 0.0
            for word in words {
                var left = word.widths.reduce(0, +), from = 0
                if !line.isEmpty, used + space + left <= room { line += " " + string(word.scalars[...]); used += space + left; continue }
                if !line.isEmpty { out.append(Line(text: line, w: used * scale)) }
                while left > room, from < word.scalars.count - 1 {
                    var to = from + 1, w = word.widths[from]
                    while to < word.scalars.count, w + word.widths[to] <= room { w += word.widths[to]; to += 1 }
                    if to == word.scalars.count { break }
                    out.append(Line(text: string(word.scalars[from..<to]), w: w * scale))
                    from = to
                    left = word.widths[from...].reduce(0, +)
                }
                line = string(word.scalars[from...])
                used = left
            }
            out.append(Line(text: line, w: used * scale))
        }
        return out
    }

    func fit(_ text: String, font: TextFont, bold: Bool, size: Double, w: Double, h: Double) -> (size: Double, lines: [Line]) {
        let words = words(text, font, bold), space = advance(font, bold, " ") ?? 1
        var s = size
        while s >= 4 {
            let lines = lines(words, space: space, scale: s * Self.point, width: w)
            if Double(lines.count) * Self.leading * s * Self.point <= h + Self.slack { return (s, lines) }
            s -= 0.5
        }
        let most = max(1, Int((h + Self.slack) / (Self.leading * 4 * Self.point)))
        return (4, Array(lines(words, space: space, scale: 4 * Self.point, width: w).prefix(most)))
    }

    /// The direction of its first strong character.
    static func isRTL(_ text: String) -> Bool {
        guard let u = text.unicodeScalars.first(where: { $0.properties.isAlphabetic && $0.properties.generalCategory != .nonspacingMark })?.value else { return false }
        return (0x590...0x8FF).contains(u) || (0xFB1D...0xFDFF).contains(u) || (0xFE70...0xFEFF).contains(u)
    }

    private func place(_ fitted: (size: Double, lines: [Line]), _ t: TextBlock, box: Box, inner: Box, top: Bool) -> TextDraw {
        let step = Self.leading * fitted.size * Self.point, start = top ? inner.y : inner.y + (inner.h - step * Double(fitted.lines.count)) / 2
        let share = t.align == .left ? 0 : t.align == .center ? 0.5 : 1
        return TextDraw(box: box, fill: t.fill, color: t.color, font: t.font, bold: t.bold, size: fitted.size, lines: fitted.lines.enumerated().map { i, l in
            TextDraw.Line(text: l.text, x: inner.x + (inner.w - l.w) * share, y: start + step * (Double(i) + 0.5) + 0.35 * fitted.size * Self.point, w: l.w, rtl: Self.isRTL(l.text))
        })
    }

    func block(_ t: TextBlock, in b: Box) -> TextDraw {
        let pad = min(3, b.w / 10, b.h / 10), inner = Box(x: b.x + pad, y: b.y + pad, w: b.w - 2 * pad, h: b.h - 2 * pad)
        return place(fit(t.text, font: t.font, bold: t.bold, size: t.size, w: inner.w, h: inner.h), t, box: b, inner: inner, top: false)
    }

    /// Gives the bottom of each captioned photo's box to its caption.
    func captions(_ boxes: [Box], captions: [String], ratios: [Double], style: CaptionStyle, lanes: Bool) -> [(box: Box, caption: TextDraw?)] {
        let need = zip(boxes, captions).map { b, text -> Double in
            guard !text.isEmpty else { return 0 }
            let count = lines(words(text, style.font, false), space: advance(style.font, false, " ") ?? 1, scale: style.size * Self.point, width: b.w).count
            return 1.5 + Self.leading * style.size * Self.point * Double(count)
        }
        return boxes.indices.map { i in
            let b = boxes[i]
            guard need[i] > 0 else { return (b, nil) }
            let mates = boxes.indices.filter { need[$0] > 0 && abs(boxes[$0].y - b.y) <= 0.01 && abs(boxes[$0].h - b.h) <= 0.01 }
            let c = min(mates.map { need[$0] }.max()!, 0.4 * b.h), h = b.h - c, w = lanes ? h * ratios[i] : b.w
            let under = Box(x: b.x, y: b.y + h + 1.5, w: b.w, h: max(0, c - 1.5))
            let look = TextBlock(font: style.font, size: style.size, color: style.color)
            return (Box(x: b.x + (b.w - w) / 2, y: b.y, w: w, h: h),
                    place(fit(captions[i], font: style.font, bold: false, size: style.size, w: under.w, h: under.h), look, box: under, inner: under, top: true))
        }
    }
}
