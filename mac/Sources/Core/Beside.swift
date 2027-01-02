// Where the selected item's small toolbar and its panel go, so that neither hides the item.
// Everything is in points, in the window's canvas, with y down.

import CoreGraphics

enum Beside {
    /// Clear of the borders around the item, which take the pointer 7 points to each side.
    static let gap: CGFloat = 8

    /// The toolbar: above or below the item, where it covers less of the page. Inside the item's lower
    /// edge when it fills the view; nil when the item is scrolled out of `area`.
    static func tools(_ size: CGSize, item: CGRect, page: CGRect, area: CGRect) -> CGPoint? {
        let seen = item.intersection(area)
        guard seen.width >= 1, seen.height >= 1 else { return nil }
        let x = within(seen.midX - size.width / 2, size.width, area.minX, area.maxX)
        let outside = [item.minY - gap - size.height, item.maxY + gap]
            .filter { $0 >= area.minY && $0 + size.height <= area.maxY }
            .map { CGRect(origin: CGPoint(x: x, y: $0), size: size) }
        if let best = outside.min(by: { shared($0, page) < shared($1, page) }) { return best.origin }
        return CGPoint(x: x, y: within(seen.maxY - gap - size.height, size.height, area.minY, area.maxY))
    }

    /// The panel: on the side where it hides the least of the item, then the least of the page.
    static func panel(_ size: CGSize, item: CGRect, page: CGRect, area: CGRect) -> CGPoint {
        let spots = [
            CGPoint(x: item.maxX + gap, y: item.minY), CGPoint(x: item.minX - gap - size.width, y: item.minY),
            CGPoint(x: item.midX - size.width / 2, y: item.maxY + gap), CGPoint(x: item.midX - size.width / 2, y: item.minY - gap - size.height),
        ].map { CGRect(x: within($0.x, size.width, area.minX, area.maxX), y: within($0.y, size.height, area.minY, area.maxY), width: size.width, height: size.height) }
        return spots.min { (shared($0, item), shared($0, page)) < (shared($1, item), shared($1, page)) }!.origin
    }

    /// The area two rectangles share, in whole points so that equal spots stay equal.
    private static func shared(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let both = a.intersection(b)
        return both.isNull ? 0 : (both.width * both.height).rounded()
    }
    private static func within(_ v: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(v, high - length)) }
}
