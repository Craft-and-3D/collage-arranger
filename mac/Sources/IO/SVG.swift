// SVG photos (SPEC.md §6): their size, a copy with nothing to run or load, and drawing with AppKit.

import AppKit

enum SVG {
    private static let units: [String: Double] = ["": 1, "px": 1, "pt": 96 / 72, "pc": 16, "in": 96, "cm": 96 / 2.54, "mm": 96 / 25.4]
    /// More than this, drawn, could hang the app.
    private static let mostShapes = 100_000, deepest = 200
    private static let damaged = CollageError("can’t be opened")

    /// Whether its root element, past comments and the like, is an `svg`.
    static func isSVG(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(1 << 16), as: UTF8.self)
        guard head.first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }) == "<" else { return false }
        return head.range(of: #"^\x{FEFF}?(\s+|<\?[\s\S]*?\?>|<!--[\s\S]*?-->|<!DOCTYPE[^>\[]*(\[[^\]]*\]\s*)?>)*<([\w.-]+:)?svg[\s/>]"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func length(_ raw: String?) -> Double? {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let unit = units.keys.filter { !$0.isEmpty && s.hasSuffix($0) }.first ?? ""
        guard let v = Double(s.dropLast(unit.count).trimmingCharacters(in: .whitespaces)), v.isFinite, v > 0 else { return nil }
        return v * units[unit]!
    }

    /// Its size in CSS pixels, and the copy that gets drawn and exported.
    static func prepare(_ data: Data) throws -> (width: Double, height: Double, data: Data) {
        guard data.count <= Limits.svgBytes else { throw CollageError("is over 20 MB") }
        guard let text = String(data: data, encoding: .utf8) else { throw CollageError("is an SVG that isn’t UTF-8. Export it again") }
        guard text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { throw CollageError("is an SVG that declares entities, which isn’t supported. Export it again as a plain SVG") }
        // A first pass without a tree: a file nested too deep would overflow the stack.
        let depth = Depth(), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = depth
        guard parser.parse(), !depth.tooDeep, let doc = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]), let root = doc.rootElement() else { throw damaged }
        let box = (root.attribute(forName: "viewBox")?.stringValue ?? "").split { $0.isWhitespace || $0 == "," }.compactMap { Double($0) }
        var size = (length(root.attribute(forName: "width")?.stringValue) ?? 0, length(root.attribute(forName: "height")?.stringValue) ?? 0)
        if size.0 <= 0 || size.1 <= 0 { size = box.count == 4 ? (box[2], box[3]) : (0, 0) }
        guard size.0.isFinite, size.1.isFinite, size.0 > 0, size.1 > 0, (0.001...1000).contains(size.0 / size.1)
        else { throw CollageError("is an SVG without a size. Give it a width and height, or a viewBox") }
        guard shapes(root) <= mostShapes else { throw CollageError("is too complex to draw") }
        clean(root)
        func set(_ name: String, _ value: String) {
            root.removeAttribute(forName: name)
            root.addAttribute(XMLNode.attribute(withName: name, stringValue: value) as! XMLNode)
        }
        sizePercents(root, box.count == 4 ? (box[2], box[3]) : size)
        if box.count != 4 { set("viewBox", "0 0 \(size.0) \(size.1)") }
        // An absurd size says nothing about a drawing, only its shape does: keep to what fits in an Int and a picture.
        let long = max(size.0, size.1), k = min(max(long, 100), 10_000) / long
        size = (size.0 * k, size.1 * k)
        set("width", String(size.0))
        set("height", String(size.1))
        return (size.0, size.1, doc.xmlData)
    }

    private final class Depth: NSObject, XMLParserDelegate {
        var at = 0, tooDeep = false
        func parser(_ parser: XMLParser, didStartElement: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            at += 1
            if at > SVG.deepest { tooDeep = true; parser.abortParsing() }
        }
        func parser(_ parser: XMLParser, didEndElement: String, namespaceURI: String?, qualifiedName: String?) { at -= 1 }
    }

    private static func target(_ e: XMLElement) -> String? {
        let links = (e.attributes ?? []).filter { $0.localName == "href" || $0.name == "href" }.compactMap(\.stringValue)
        return links.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { $0.hasPrefix("#") }.map { String($0.dropFirst()) }
    }

    /// How many elements get drawn once every `use` and `url(#…)` is followed. Loops count as too many.
    private static func shapes(_ root: XMLElement) -> Int {
        var named: [String: XMLElement] = [:]
        func name(_ e: XMLElement) {
            if let id = e.attribute(forName: "id")?.stringValue, named[id] == nil { named[id] = e }
            for case let c as XMLElement in e.children ?? [] { name(c) }
        }
        name(root)
        var known: [ObjectIdentifier: Int] = [:], open: Set<ObjectIdentifier> = []
        func count(_ e: XMLElement) -> Int {
            let id = ObjectIdentifier(e)
            if let n = known[id] { return n }
            // A chain of references can be as deep as the file is long.
            guard open.count < 1000, open.insert(id).inserted else { return mostShapes + 1 }
            defer { open.remove(id) }
            var next = (e.children ?? []).compactMap { $0 as? XMLElement }
            if e.localName == "use", let t = target(e).flatMap({ named[$0] }) { next.append(t) }
            for a in e.attributes ?? [] {
                guard let parts = a.stringValue?.components(separatedBy: "url("), parts.count > 1 else { continue }
                next += parts.dropFirst().compactMap { named[$0.prefix { $0 != ")" }.trimmingCharacters(in: CharacterSet(charactersIn: " #'\""))] }
            }
            var n = 1
            for c in next { n = min(mostShapes + 1, n + count(c)) }
            known[id] = n
            return n
        }
        return count(root)
    }

    /// Takes out scripts, event handlers, web content and links to anything outside the file.
    private static func clean(_ e: XMLElement) {
        func css(_ s: String) -> String {
            s.replacingOccurrences(of: #"@import[^;]*;?"#, with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"url\(\s*['"]?\s*(?!#|data:|['"\s])[^)]*\)?"#, with: "none", options: [.regularExpression, .caseInsensitive])
        }
        for a in e.attributes ?? [] {
            let name = (a.localName ?? a.name ?? "").lowercased(), value = (a.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if name.hasPrefix("on") || (name == "href" || name == "src") && !value.hasPrefix("#") && !value.hasPrefix("data:image/") { e.removeAttribute(forName: a.name ?? "") }
            else if value.contains("url(") { a.stringValue = css(a.stringValue ?? "") }
        }
        for child in e.children ?? [] {
            if let c = child as? XMLElement {
                if ["script", "foreignobject", "iframe"].contains((c.localName ?? "").lowercased()) { c.detach() } else { clean(c) }
            } else if e.localName == "style", let text = child.stringValue { child.stringValue = css(text) }
        }
    }

    /// Turns percentages of the drawing into lengths, since AppKit reads "100%" as 100.
    private static func sizePercents(_ e: XMLElement, _ view: (Double, Double)) {
        for case let c as XMLElement in e.children ?? [] {
            let kind = c.localName ?? ""
            // These have percentages of something else inside.
            if ["svg", "symbol", "linearGradient", "radialGradient", "pattern", "mask", "filter", "marker"].contains(kind) { continue }
            for a in c.attributes ?? [] {
                guard let name = a.name, let raw = a.stringValue?.trimmingCharacters(in: .whitespaces), raw.hasSuffix("%"), let v = Double(raw.dropLast()) else { continue }
                let whole: Double? = switch name {
                case "x", "width", "cx", "rx", "x1", "x2": view.0
                case "y", "height", "cy", "ry", "y1", "y2": view.1
                case "r", "stroke-width": ((view.0 * view.0 + view.1 * view.1) / 2).squareRoot()
                default: nil
                }
                if let whole { a.stringValue = String(v / 100 * whole) }
            }
            sizePercents(c, view)
        }
    }

    /// Draws it, as vectors where the context keeps them, into `rect` (y up).
    static func draw(_ data: Data, in rect: CGRect, _ ctx: CGContext) throws {
        guard let image = NSImage(data: try prepare(data).data), image.size.width > 0 else { throw damaged }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: rect)
    }

    static func picture(_ data: Data, side: Int) -> CGImage? {
        guard let (w, h, _) = try? prepare(data) else { return nil }
        let k = Double(side) / max(w, h), size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), (try? draw(data, in: CGRect(origin: .zero, size: size), ctx)) != nil else { return nil }
        return ctx.makeImage()
    }
}
