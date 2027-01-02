// SPEC.md §5: the border of a text block, as outlines to fill and lines to draw. Pure Swift.

import Foundation

struct Border: Equatable, Codable, Sendable {
    enum Style: String, Codable, Sendable, CaseIterable { case solid, dashed, dotted, double }
    /// The keywords of CSS corner-shape.
    enum Corner: String, Codable, Sendable, CaseIterable {
        case square, round, squircle, bevel, scoop, notch
        /// The most of a box's shorter side that a corner takes.
        var most: Double {
            switch self { case .square: 0; case .round, .squircle: 0.5; case .bevel: 0.4; case .scoop, .notch: 0.25 }
        }
        /// How far in the middle of a corner is, as a share of its size.
        var depth: Double {
            switch self { case .square: 0; case .round: 1 - 0.5.squareRoot(); case .squircle: 1 - pow(0.5, 0.25); case .bevel: 0.5; case .scoop: 0.5.squareRoot(); case .notch: 1 }
        }
    }
    /// Millimeters. A width of 0 draws no line, and the corners still shape the background.
    var width = 1.0
    var style = Style.solid
    var color = "#333333"
    var corner = Corner.square
    /// Millimeters.
    var radius = 5.0
    static let widths = 0.0...10.0, radii = 0.0...100.0

    /// The space around a text without a border.
    static func plainPadding(_ b: Box) -> Double { min(3, b.w / 10, b.h / 10) }
}

/// A border in its box.
struct BorderShape {
    /// Where an outline goes next: straight, or along a curve.
    enum Step {
        case line(CGPoint), curve(CGPoint, CGPoint, CGPoint)
        var end: CGPoint { switch self { case .line(let p): p; case .curve(_, _, let p): p } }
        func map(_ f: (CGPoint) -> CGPoint) -> Step {
            switch self { case .line(let p): .line(f(p)); case .curve(let a, let b, let c): .curve(f(a), f(b), f(c)) }
        }
    }
    /// Dashes or dots along `steps`, which start with a `.line` to where they begin.
    struct Stroke { var steps: [Step], closed: Bool, on, off: Double }

    let border: Border, box: Box
    /// The line's thickness and the corners' size, as much as the box has room for.
    let line, radius: Double

    init(_ border: Border, in box: Box) {
        let s = min(box.w, box.h)
        (self.border, self.box, line, radius) = (border, box, min(border.width, s / 10), min(border.radius, s * border.corner.most))
    }

    /// The space between the box's sides and the text.
    var padding: Double { line + max(radius * border.corner.depth, Border.plainPadding(box)) }

    /// Closed, clockwise from the start of the top side, `d` inside the box's own.
    func outline(_ d: Double = 0) -> [Step] {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        // The top left corner, from the left side to the top side, as if the box started at 0, 0.
        var start = p(d, d), steps: [Step] = []
        let out = radius + d, size = border.corner.depth == 0 ? 0 : radius - d * (1 - 0.5.squareRoot()) / border.corner.depth
        /// `v` of the corner's size back from its end.
        func at(_ v: Double) -> Double { d + size * (1 - v) }
        if radius > 0 {
            switch border.corner {
            case .square: break
            case .scoop:
                // Around the box's own corner, between the two places where it meets the sides.
                let side = (out * out - d * d).squareRoot(), k = 4.0 / 3 * tan((Double.pi / 2 - 2 * asin(d / out)) / 4)
                (start, steps) = (p(d, side), [.curve(p(d + k * side, side - k * d), p(side - k * d, d + k * side), p(side, d))])
            case .notch:
                (start, steps) = (p(d, out), [.line(p(out, out)), .line(p(out, d))])
            case .bevel where size > 0:
                (start, steps) = (p(d, at(0)), [.line(p(at(0), d))])
            case .round where size > 0:
                (start, steps) = (p(d, at(0)), [.curve(p(d, at(0.5523)), p(at(0.5523), d), p(at(0), d))])
            case .squircle where size > 0:
                // Two curves that meet in the middle of the corner.
                let middle = p(at(0.8409), at(0.8409))
                (start, steps) = (p(d, at(0)), [.curve(p(d, at(0.39)), p(at(1.0084), at(0.6734)), middle), .curve(p(at(0.6734), at(1.0084)), p(at(0.39), d), p(at(0), d))])
            default: break
            }
        }
        let all = [Step.line(start)] + steps, x = box.x, y = box.y, right = box.x + box.w, bottom = box.y + box.h
        return [.line(p(x + all.last!.end.x, y + all.last!.end.y))]
            + all.map { $0.map { p(right - $0.y, y + $0.x) } } + all.map { $0.map { p(right - $0.x, bottom - $0.y) } }
            + all.map { $0.map { p(x + $0.y, bottom - $0.x) } } + all.map { $0.map { p(x + $0.x, y + $0.y) } }
    }

    /// Points along an outline, close enough together to measure.
    static func points(_ steps: [Step]) -> [CGPoint] {
        steps.reduce(into: []) { out, s in
            guard case .curve(let b, let c, let d) = s, let a = out.last else { out.append(s.end); return }
            for i in 1...32 {
                let t = Double(i) / 32, u = 1 - t, (k0, k1, k2, k3) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                out.append(CGPoint(x: k0 * a.x + k1 * b.x + k2 * c.x + k3 * d.x, y: k0 * a.y + k1 * b.y + k2 * c.y + k3 * d.y))
            }
        }
    }

    /// The solid parts: each between two distances from the box's sides.
    var rings: [ClosedRange<Double>] {
        guard line > 0 else { return [] }
        switch border.style {
        case .solid: return [0...line]
        case .double: return [0...(line / 3), (line * 2 / 3)...line]
        case .dashed, .dotted: return []
        }
    }
    /// The dashes or dots, drawn `line` wide.
    var strokes: [Stroke] {
        let dots = border.style == .dotted
        guard line > 0, dots || border.style == .dashed else { return [] }
        func whole(_ v: Double) -> Double { (v + 0.5).rounded(.down) }
        if radius == 0 {
            let m = line / 2, end = dots ? m : 0, (x, y, r, b) = (box.x, box.y, box.x + box.w, box.y + box.h)
            func side(_ length: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Stroke {
                let n = whole(dots ? (length - line) / (2 * line) : (length + line) / (3 * line))
                return Stroke(steps: [.line(CGPoint(x: x1, y: y1)), .line(CGPoint(x: x2, y: y2))], closed: false,
                              on: dots ? 0 : 2 * line, off: dots ? (length - line) / n : (length - 2 * line * n) / (n - 1))
            }
            return [side(box.w, x + end, y + m, r - end, y + m), side(box.h, r - m, y + end, r - m, b - end),
                    side(box.w, r - end, b - m, x + end, b - m), side(box.h, x + m, b - end, x + m, y + end)]
        }
        let steps = outline(line / 2), all = Self.points(steps)
        let length = zip(all, all.dropFirst() + all.prefix(1)).reduce(0.0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        let step = length / whole(length / ((dots ? 2 : 3) * line)), on = dots ? 0 : 2 * line
        return [Stroke(steps: steps, closed: true, on: on, off: step - on)]
    }
}
