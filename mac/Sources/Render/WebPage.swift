// The HTML export (SPEC.md §8): one file, sheets laid out with CSS grid, text as text, animations that play.

import Foundation
import UniformTypeIdentifiers

enum WebPage {
    private static func n(_ v: Double) -> String {
        let s = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v)
        return s.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }
    /// A share of the whole.
    private static func share(_ v: Double, _ whole: Double) -> String { n(100 * v / whole) + "%" }
    /// Millimeters on the sheet, whatever its size on screen.
    private static func mm(_ v: Double) -> String { "calc(\(n(v))*var(--mm))" }
    private static func tracks(_ sizes: [Double]) -> String { sizes.map { "minmax(0,\(n($0))fr)" }.joined(separator: " ") }

    static func escape(_ s: String) -> String {
        s.unicodeScalars.reduce(into: "") { out, u in if "&<>\"'".unicodeScalars.contains(u) { out += "&#\(u.value);" } else { out.unicodeScalars.append(u) } }
    }

    private static func dataURL(_ type: String, _ data: Data) -> String { "data:\(type);base64,\(data.base64EncodedString())" }

    /// A file's family in CSS. Its weight and slant are apart.
    private static func family(_ file: String) -> String { file.split(separator: "-")[0] + "-c" }
    /// The font, what stands in for a Mac font, and where missing characters come from.
    private static func families(_ l: TextDraw.Line) -> String {
        let f = FontInfo.named(l.font)!
        var out = (f.like == nil ? [] : ["'\(f.name)'"])
        for file in [f.file, FontInfo.named(f.fallback)!.file] + l.text.unicodeScalars.flatMap({ FontInfo.scripts(for: $0, l.region) }).map(\.info.file) where !out.contains(family(file + "-")) { out.append(family(file + "-")) }
        return (out + ["sans-serif"]).joined(separator: ",")
    }
    private static func look(_ s: TextStyle) -> String { (s.bold ? "font-weight:700;" : "") + (s.italic ? "font-style:italic;" : "") + "fill:\(s.color)" }
    /// The lines of one block, as text in an SVG the size of the whole box.
    private static func drawing(_ t: TextDraw, _ lines: [TextDraw.Line]) -> String {
        let all = lines.filter { !$0.runs.isEmpty }.map { l in
            // With a right-to-left direction, x is the line's right end.
            let only = l.runs.count == 1 ? l.runs[0] : nil
            return "<text x=\"\(n((l.rtl ? l.x + l.w : l.x) - t.box.x))\" y=\"\(n(l.y - t.box.y))\"\(l.rtl ? " direction=\"rtl\"" : "") style=\"font-size:\(n(l.size * TextSetter.point))px;font-family:\(families(l))\(only.map { ";" + look($0.style) } ?? "")\">"
                + (only.map { escape($0.text) } ?? l.runs.map { "<tspan style=\"\(look($0.style))\">\(escape($0.text))</tspan>" }.joined()) + "</text>"
        }
        return "<svg viewBox=\"0 0 \(n(t.box.w)) \(n(t.box.h))\">\(all.joined(separator: "\n"))</svg>"
    }
    /// Every block in the element that says what it is.
    private static func text(_ t: TextDraw) -> String {
        t.kinds.enumerated().map { i, kind in
            let lines = t.lines.filter { $0.part == i && !$0.runs.isEmpty }
            return lines.isEmpty ? "" : "<\(kind.rawValue)>\(drawing(t, lines))</\(kind.rawValue)>"
        }.joined()
    }

    private static func picture(_ photo: Photo, _ f: Box, dpi: Int) throws -> (src: String, still: String?) {
        let kind = PhotoReader.kind(of: photo.data)
        if kind == .svg { return (dataURL("image/svg+xml", try SVG.prepare(photo.data).data), nil) }
        guard let im = PhotoReader.scaled(photo.data, side: min(max(photo.width, photo.height), Renderer.side(f, dpi)), frame: photo.frame) else { throw Renderer.cannot }
        let still = kind?.isLossless == true ? dataURL("image/png", try Renderer.encoded(im, .png)) : dataURL("image/jpeg", try Renderer.jpegData(im, quality: 0.9))
        guard photo.frames > 1, let kind else { return (still, nil) }
        return (dataURL("image/\(kind.ext)", photo.data), still)
    }

    /// Browsers round a border down to whole pixels, also in print, where that can halve a thin one.
    /// So borders are this many times as large, and scaled down.
    private static let fine = 8.0

    /// One item as a grid cell. `shared`: a caption that lines up with its row's through subgrid.
    private static func cell(_ p: Placed, number: Int, dpi: Int, style: String, shared: Bool = false) throws -> String {
        guard let photo = p.item.photo else {
            guard let t = p.text else { return "<div class=\"text\" style=\"\(style)\"></div>" }
            var own = t.fill.isEmpty ? "" : "background:\(t.fill);"
            if let border = t.border {
                let shape = BorderShape(border, in: t.box), line = shape.line > 0 ? "\(mm(shape.line * fine)) \(border.style.rawValue) \(border.color)" : "0"
                own = "--fill:\(t.fill.isEmpty ? "none" : t.fill);--border:\(line);--radius:\(mm(shape.radius * fine));--corner:\(border.corner.rawValue);"
            }
            return "<div class=\"text\(t.border == nil ? "" : " framed")\" style=\"\(own)\(style)\">\(text(t))</div>"
        }
        let f = p.frame, b = p.box, (src, still) = try picture(photo, f, dpi: dpi)
        let alt = photo.caption.isEmpty ? "Photo \(number)" : photo.caption.words
        var img = "<img alt=\"\(escape(alt))\" style=\"left:\(share(f.x, b.w));top:\(share(f.y, b.h));width:\(share(f.w, b.w));height:\(share(f.h, b.h))\" src=\"\(src)\">"
        if let still { img = "<picture><source media=\"(prefers-reduced-motion:reduce)\" srcset=\"\(still)\">\(img)</picture>" }
        guard let caption = p.text else { return "<div style=\"\(style)\">\(img)</div>" }
        let inner = b.w < p.cell.w - 0.001 ? " style=\"width:\(share(b.w, p.cell.w));justify-self:center\"" : ""
        let rows = shared ? "grid-row:1/3;grid-template-rows:subgrid" : "grid-template-rows:\(tracks([b.h, p.cell.h - b.h]))"
        return "<figure style=\"\(rows);\(style)\"><div\(inner)>\(img)</div><figcaption\(caption.fill.isEmpty ? "" : " style=\"background:\(caption.fill)\"")>\(drawing(caption, caption.lines))</figcaption></figure>"
    }

    private static func sheet(_ c: Collage, page: Int, count: inout Int, dpi: Int, plan: Plan, placed: [Placed]) throws -> String {
        let layout = c.settings.layout(page), gap = mm(plan.gap)
        var numbers: [Int] = []
        for p in placed { if p.item.photo != nil { count += 1 }; numbers.append(count) }
        func make(_ i: Int, _ style: String = "", shared: Bool = false) throws -> String { try autoreleasepool { try cell(placed[i], number: numbers[i], dpi: dpi, style: style, shared: shared) } }
        func wrap(_ style: String, _ body: [String], lanes: Bool = false) -> String {
            "<section style=\"background:\(c.settings.color)\"><div class=\"sheet\(lanes ? " lanes" : "")\" style=\"padding:\(mm(c.settings.margin));\(style)\">\n\(body.joined(separator: "\n"))\n</div></section>\n"
        }
        guard !placed.isEmpty else { return wrap("", []) }

        if let a = layout.arrangement {
            let rows = zip(a.areas, plan.rows).map { "'\($0)' minmax(0,\(n($1))fr)" }.joined(separator: " ")
            return try wrap("gap:\(gap);grid-template:\(rows)/\(tracks(plan.columns))", placed.indices.map { try make($0, "grid-area:\(UnicodeScalar(UInt8(97 + $0)))") })
        }
        if layout.mode == .lanes {
            let left = placed.map(\.cell.x).min()!, top = placed.map(\.cell.y).min()!
            return try wrap("gap:\(gap);padding:\(mm(top)) \(mm(left));--lanes:repeat(\(plan.strips.count),\(mm(placed[0].cell.w)))", placed.indices.map { i in
                let b = placed[i].cell, lane = plan.strips.firstIndex { $0.contains(i) }! + 1
                return try make(i, "--lane:\(lane);--x:\(mm(b.x));--y:\(mm(b.y));--w:\(mm(b.w));height:\(mm(b.h))")
            }, lanes: true)
        }
        let down = layout.mode == .masonry
        let strips = try plan.strips.map { strip in
            let along = tracks(strip.map { down ? placed[$0].cell.h : placed[$0].cell.w })
            if !down, let first = strip.first(where: { placed[$0].item.photo != nil && placed[$0].text != nil }) {
                // The row has two rows of its own, for photos and captions, and every cell spans both.
                let b = placed[first], rows = tracks([b.box.h, b.cell.h - b.box.h])
                return try "<div class=\"strip\" style=\"column-gap:\(gap);grid-template:\(rows)/\(along)\">\n" + strip.map { try make($0, "grid-row:1/3", shared: true) }.joined(separator: "\n") + "\n</div>"
            }
            return try "<div class=\"strip\" style=\"gap:\(gap);grid-template-\(down ? "rows" : "columns"):\(along)\">\n" + strip.map { try make($0) }.joined(separator: "\n") + "\n</div>"
        }
        let bands = tracks(plan.strips.map { down ? placed[$0[0]].cell.w : placed[$0[0]].cell.h })
        return wrap("gap:\(gap);grid-template-\(down ? "columns" : "rows"):\(bands)", strips)
    }

    static func make(_ c: Collage, title: String, dpi: Int, step: Renderer.Step = { _ in }) throws -> Data {
        let size = c.settings.pageSize, w = n(size.w), h = n(size.h)
        var body = Data(), count = 0, files: [String: Set<Unicode.Scalar>] = [:]
        for page in 0..<c.pageCount {
            try step(page)
            let plan = c.plan(page), placed = c.placed(page, plan: plan, setter: Fonts.setter)
            for l in placed.compactMap(\.text).flatMap(\.lines) { files.merge(Fonts.files(l)) { $0.union($1) } }
            body.append(contentsOf: try sheet(c, page: page, count: &count, dpi: dpi, plan: plan, placed: placed).utf8)
        }
        let faces = files.sorted { $0.key < $1.key }.map { f, used in
            "@font-face{font-family:\(family(f));font-weight:\(f.contains("-Bold") ? 700 : 400);font-style:\(f.hasSuffix("Italic") ? "italic" : "normal");src:url(\(dataURL("font/ttf", Fonts.data(f, for: used))))}"
        }
        let css = faces.joined() + """
        body{margin:0;padding:4vmin;background:#e9e9e9;display:grid;gap:4vmin;justify-items:center}
        section{container-type:size;overflow:hidden;width:min(100%,calc(92vh*\(n(size.w / size.h))));aspect-ratio:\(w)/\(h);box-shadow:0 2px 14px #0003;print-color-adjust:exact;-webkit-print-color-adjust:exact}
        .sheet{--mm:calc(100cqw/\(w));box-sizing:border-box;width:100%;height:100%;position:relative;display:grid}
        .strip,figure{display:grid}.sheet *{min-width:0;min-height:0}.sheet div,figure,figcaption{position:relative;overflow:hidden;margin:0}
        img{position:absolute;display:block;max-width:none}
        svg{position:absolute;left:0;bottom:0;display:block;width:100%;font-kerning:none;font-variant-ligatures:no-common-ligatures;white-space:pre}
        .text>*{position:absolute;inset:0;margin:0;font-weight:400;pointer-events:none}.text svg{height:100%}.text text{pointer-events:auto}
        .framed::before{content:"";position:absolute;left:0;top:0;box-sizing:border-box;width:800%;height:800%;transform:scale(.125);transform-origin:0 0;background:var(--fill);border:var(--border);border-radius:var(--radius);corner-shape:var(--corner)}
        .lanes>*{position:absolute!important;left:var(--x);top:var(--y);width:var(--w)}
        @supports (display:grid-lanes){.lanes{display:grid-lanes;grid-template-columns:var(--lanes);align-content:start}.lanes>*{position:relative!important;left:auto;top:auto;width:auto;grid-column:var(--lane)}}
        @page{size:\(w)mm \(h)mm;margin:0}
        @media print{body{display:block;padding:0;background:none}section{width:\(w)mm;height:\(h)mm;box-shadow:none;break-after:page;break-inside:avoid}section:last-child{break-after:auto}}
        """
        var out = Data("""
        <!doctype html>
        <html lang="en">
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'">
        <title>\(escape(title))</title>
        <style>\(css)</style>

        """.utf8)
        out.append(body)
        out.append(contentsOf: "</html>\n".utf8)
        return out
    }
}
