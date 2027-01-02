// The editor for a text's blocks and for captions. The text view holds the words and each one's style;
// what a whole block has (font, size, alignment, direction) is kept beside it, one for every paragraph.

import AppKit
import SwiftUI

extension NSAttributedString.Key {
    /// A `TextStyle` as a string: "b", "i" and the color.
    static let textStyle = NSAttributedString.Key("CollageTextStyle")
}
private extension TextStyle {
    var key: String { (bold ? "b" : "") + (italic ? "i" : "") + color }
    init(key: String) {
        let flags = key.prefix { $0 != "#" }
        self.init(bold: flags.contains("b"), italic: flags.contains("i"), color: String(key.dropFirst(flags.count)))
    }
}

@MainActor
@Observable
final class RichText: NSObject, NSTextViewDelegate {
    /// What the controls show: the blocks the selection touches, and the style of what is selected or typed next.
    private(set) var touched: [TextPart] = []
    private(set) var style = TextStyle()
    /// Goes up with every change, for saving after a pause.
    private(set) var edits = 0

    /// Return starts a new block; otherwise it is a line in the one block.
    let split: Bool
    let most: Int
    /// `now`: a change of its own, not typing.
    @ObservationIgnored var changed: (_ parts: [TextPart], _ now: Bool) -> Void = { _, _ in }
    @ObservationIgnored private(set) lazy var view = makeView()
    /// Every paragraph without its words.
    @ObservationIgnored private var blocks: [TextPart] = [TextPart()]
    /// The style chosen for what is typed next at a place.
    @ObservationIgnored private var next: (at: Int, style: TextStyle)?
    @ObservationIgnored private var typed: (range: NSRange, style: TextStyle)?

    init(split: Bool, most: Int) {
        (self.split, self.most) = (split, most)
        super.init()
    }
    /// Made when it is first shown: SwiftUI makes more of these than it keeps.
    private func makeView() -> RichTextView {
        let view = RichTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
        view.owner = self
        view.delegate = self
        view.isRichText = true
        view.importsGraphics = false
        view.usesFontPanel = false
        view.usesRuler = false
        // The document has the undo.
        view.allowsUndo = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        // A light mark, so that the color of the words shows while it is chosen.
        view.selectedTextAttributes = [.backgroundColor: NSColor(srgbRed: 42 / 255, green: 127 / 255, blue: 85 / 255, alpha: 0.24)]
        view.textContainerInset = NSSize(width: 3, height: 5)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: 10_000, height: 100_000)
        view.textContainer?.widthTracksTextView = true
        return view
    }

    private var storage: NSTextStorage { view.textStorage! }
    private var string: NSString { storage.string as NSString }
    /// Each paragraph without its end.
    private var paragraphs: [NSRange] {
        guard split else { return [NSRange(location: 0, length: storage.length)] }
        var out: [NSRange] = [], from = 0
        for part in storage.string.components(separatedBy: "\n") {
            let n = (part as NSString).length
            out.append(NSRange(location: from, length: n))
            from += n + 1
        }
        return out
    }
    private func paragraph(at place: Int) -> Int { paragraphs.lastIndex { $0.location <= place } ?? 0 }
    private var chosen: ClosedRange<Int> {
        let r = view.selectedRange()
        return paragraph(at: r.location)...paragraph(at: NSMaxRange(r))
    }

    /// The blocks as they are now. A line end inside a block is a line separator in the view.
    var parts: [TextPart] {
        zip(blocks, paragraphs).map { block, range in
            var p = block
            p.runs = []
            storage.enumerateAttribute(.textStyle, in: range) { value, r, _ in
                p.runs.append(TextRun(text: string.substring(with: r).replacingOccurrences(of: "\u{2028}", with: "\n"), style: TextStyle(key: value as? String ?? "")))
            }
            p.runs = p.runs.tidy
            return p
        }
    }

    /// Shows these blocks. All is selected until someone clicks in the text.
    func load(_ parts: [TextPart], selectAll: Bool) {
        let now = self.parts
        if now != parts {
            let old = view.selectedRange(), all = NSMutableAttributedString()
            for (i, p) in parts.enumerated() {
                if i > 0 { all.append(NSAttributedString(string: "\n")) }
                for r in p.runs {
                    all.append(NSAttributedString(string: split ? r.text.replacingOccurrences(of: "\n", with: "\u{2028}") : r.text, attributes: [.textStyle: r.style.key]))
                }
            }
            blocks = parts.map { var p = $0; p.runs = []; return p }
            next = nil
            storage.setAttributedString(all)
            let at = min(old.location, storage.length)
            view.setSelectedRange(NSRange(location: at, length: min(old.length, storage.length - at)))
            dress()
        }
        if selectAll { view.setSelectedRange(NSRange(location: 0, length: storage.length)) }
        refresh()
    }

    /// Gives every paragraph its look on the screen. The sizes are closer together than in print.
    private func dress() {
        guard !view.hasMarkedText() else { return }
        storage.beginEditing()
        for (p, range) in zip(blocks, paragraphs) {
            let style = lines(p.look)
            let whole = NSRange(location: range.location, length: min(range.length + 1, storage.length - range.location))
            storage.addAttribute(.paragraphStyle, value: style, range: whole)
            storage.enumerateAttribute(.textStyle, in: whole) { value, r, _ in
                storage.addAttributes(Self.shown(TextStyle(key: value as? String ?? ""), p.look), range: r)
            }
        }
        storage.endEditing()
    }
    private func lines(_ look: TextLook) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = look.align == .left ? .left : look.align == .center ? .center : .right
        style.baseWritingDirection = look.dir == .auto ? .natural : look.dir == .ltr ? .leftToRight : .rightToLeft
        style.paragraphSpacing = split ? 4 : 0
        return style
    }
    private static func shown(_ s: TextStyle, _ look: TextLook) -> [NSAttributedString.Key: Any] {
        [.font: Fonts.font(look.font, s, size: max(12, min(26, 8 + look.size / 2))) as NSFont, .foregroundColor: color(s.color.isEmpty ? look.color : s.color), .ligature: 0]
    }

    static func color(_ hex: String) -> NSColor { NSColor(cgColor: Renderer.color(hex)) ?? .black }

    private func style(at place: Int) -> TextStyle { TextStyle(key: storage.attribute(.textStyle, at: place, effectiveRange: nil) as? String ?? "") }
    /// The style of the selection: bold or italic when all of it is.
    private func current() -> TextStyle {
        let r = view.selectedRange()
        if r.length == 0 {
            if let next, next.at == r.location { return next.style }
            let i = paragraph(at: r.location), p = paragraphs[i]
            // A heading is bold from its first letter.
            guard p.length > 0 else { return TextStyle(bold: blocks[i].kind != .p) }
            return style(at: max(p.location, min(r.location, NSMaxRange(p)) - 1))
        }
        var all: [TextStyle] = []
        storage.enumerateAttribute(.textStyle, in: r) { value, part, _ in
            if string.substring(with: part) != "\n" { all.append(TextStyle(key: value as? String ?? "")) }
        }
        guard let first = all.first else { return TextStyle() }
        return TextStyle(bold: all.allSatisfy(\.bold), italic: all.allSatisfy(\.italic), color: all.allSatisfy { $0.color == first.color } ? first.color : "")
    }
    private func refresh() {
        let all = parts, c = chosen
        touched = Array(all[c.clamped(to: 0...(all.count - 1))])
        style = current()
        var attributes = Self.shown(style, touched[0].look)
        attributes[.textStyle] = style.key
        attributes[.paragraphStyle] = lines(touched[0].look)
        view.typingAttributes = attributes
    }
    private func finish(now: Bool) {
        dress()
        refresh()
        edits += 1
        changed(parts, now)
    }

    // MARK: The controls

    private func restyle(_ range: NSRange, _ change: (inout TextStyle) -> Void) {
        var found: [(NSRange, TextStyle)] = []
        storage.enumerateAttribute(.textStyle, in: range) { value, r, _ in found.append((r, TextStyle(key: value as? String ?? ""))) }
        for (r, old) in found {
            var s = old
            change(&s)
            storage.addAttribute(.textStyle, value: s.key, range: r)
        }
    }
    /// Gives the selected characters, or the next ones typed, a style.
    private func apply(now: Bool = true, _ change: (inout TextStyle) -> Void) {
        let r = view.selectedRange()
        if r.length == 0 {
            var s = current()
            change(&s)
            next = (r.location, s)
            refresh()
        } else {
            restyle(r, change)
            finish(now: now)
        }
    }
    func toggleBold() { let on = !style.bold; apply { $0.bold = on } }
    func toggleItalic() { let on = !style.italic; apply { $0.italic = on } }
    /// Colors the selected characters, or the whole of a block that is all selected or has only the cursor.
    /// A caption's own color is among its look, so there it is always the characters.
    func setColor(_ color: String) {
        let r = view.selectedRange()
        guard split else { return apply(now: false) { $0.color = color == blocks[0].look.color ? "" : color } }
        for (i, p) in paragraphs.enumerated() where chosen.contains(i) {
            let part = NSIntersectionRange(p, r)
            if r.length == 0 || part.length == p.length {
                blocks[i].look.color = color
                restyle(p) { $0.color = "" }
            } else {
                let own = blocks[i].look.color
                restyle(part) { $0.color = color == own ? "" : color }
            }
        }
        finish(now: false)
    }
    /// Changes the whole of every block the selection touches.
    func edit(_ change: (inout TextLook) -> Void) {
        for i in chosen where blocks.indices.contains(i) { change(&blocks[i].look) }
        finish(now: true)
    }
    /// Every block the selection touches reads this way.
    func turn(to dir: TextFlow) {
        let all = parts
        for i in chosen where all.indices.contains(i) { blocks[i].look = all[i].turned(to: dir) }
        finish(now: true)
    }
    func setKind(_ kind: BlockKind) {
        let all = paragraphs, c = chosen
        for i in c where blocks[i].kind != kind {
            (blocks[i].kind, blocks[i].look.size) = (kind, kind.size)
            restyle(all[i]) { $0.bold = kind != .p }
        }
        let r = view.selectedRange()
        if r.length == 0 { var s = current(); s.bold = kind != .p; next = (r.location, s) }
        finish(now: true)
    }

    // MARK: Typing

    func textView(_ v: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard let text = replacementString else { return true }
        let new = text as NSString, had = string.substring(with: range)
        guard storage.string.unicodeScalars.count - had.unicodeScalars.count + text.unicodeScalars.count <= most else { NSSound.beep(); return false }
        // Text that is replaced gives its style.
        let style = range.length > 0 ? style(at: range.location) : current(), insert = (range: NSRange(location: range.location, length: new.length), style: style)
        guard split else { (typed, next) = (insert, nil); return true }
        let all = paragraphs, first = paragraph(at: range.location), last = paragraph(at: NSMaxRange(range)), added = text.unicodeScalars.filter { $0 == "\n" }.count
        guard blocks.count - (last - first) + added <= Limits.parts else { NSSound.beep(); return false }
        (typed, next) = (insert, nil)
        var made = Array(repeating: blocks[first], count: added + 1)
        // An emptied first block takes the look of the one that joins it.
        if new.length == 0, first != last, range.location == all[first].location, NSMaxRange(range) < NSMaxRange(all[last]) { made = [blocks[last]] }
        if text == "\n" {
            let atEnd = NSMaxRange(range) == NSMaxRange(all[last])
            if blocks[first].kind != .p, atEnd {
                // After a heading comes a paragraph.
                made[1].kind = .p
                made[1].look.size = blocks.first { $0.kind == .p }?.look.size ?? BlockKind.p.size
            }
            if atEnd { next = (range.location + 1, blocks[first].kind == .p ? style : TextStyle()) }
        }
        blocks.replaceSubrange(first...last, with: made)
        return true
    }
    func textDidChange(_ n: Notification) {
        if let t = typed, t.range.length > 0, NSMaxRange(t.range) <= storage.length, !view.hasMarkedText() { storage.addAttribute(.textStyle, value: t.style.key, range: t.range) }
        typed = nil
        // The two go together whatever the system has done to the text.
        let count = paragraphs.count
        while blocks.count < count { blocks.append(blocks.last!) }
        if blocks.count > count { blocks.removeLast(blocks.count - count) }
        finish(now: false)
    }
    func textViewDidChangeSelection(_ n: Notification) {
        // While the text is changing, the blocks don't match it yet.
        guard typed == nil else { return }
        if let at = next?.at, at != view.selectedRange().location { next = nil }
        refresh()
    }
    func textDidEndEditing(_ n: Notification) { changed(parts, true) }
    func textView(_ v: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertTab(_:)): v.window?.selectNextKeyView(nil); return true
        case #selector(NSResponder.insertBacktab(_:)): v.window?.selectPreviousKeyView(nil); return true
        default: return false
        }
    }

    /// Plain text only; empty lines don't make empty blocks.
    fileprivate func paste(_ text: String) {
        var clean = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        clean.unicodeScalars.removeAll { $0.value < 32 && $0 != "\n" && $0 != "\t" }
        if split { clean = clean.replacingOccurrences(of: "\n+", with: "\n", options: .regularExpression) }
        let range = view.selectedRange(), room = most - storage.string.unicodeScalars.count + string.substring(with: range).unicodeScalars.count
        view.insertText(String(String.UnicodeScalarView(clean.unicodeScalars.prefix(max(0, room)))), replacementRange: range)
    }
}

final class RichTextView: NSTextView {
    weak var owner: RichText?

    override func paste(_ sender: Any?) { if let s = NSPasteboard.general.string(forType: .string) { owner?.paste(s) } }
    override func pasteAsRichText(_ sender: Any?) { paste(sender) }
    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    // The system's color and font panels have their own ideas about the selection.
    override func changeColor(_ sender: Any?) {}
    override func changeFont(_ sender: Any?) {}
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command {
            switch event.charactersIgnoringModifiers {
            case "b": owner?.toggleBold(); return true
            case "i": owner?.toggleItalic(); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

struct RichTextField: NSViewRepresentable {
    let text: RichText
    let title: String
    /// What is behind the text on the page.
    let background: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = text.view
        text.view.setAccessibilityLabel(title)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let color = RichText.color(background)
        text.view.backgroundColor = color
        scroll.backgroundColor = color
        let c = color.usingColorSpace(.sRGB) ?? .white
        text.view.insertionPointColor = 0.3 * c.redComponent + 0.59 * c.greenComponent + 0.11 * c.blueComponent > 0.5 ? .black : .white
    }
}
