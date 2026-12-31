// The page: photos in their boxes, borders to drag, crop and swap in place.

import AppKit
import SwiftUI

struct PageView: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    /// Room kept free at the bottom for the floating bar.
    static let bottomInset: CGFloat = 80
    @State private var pinchFrom: Double?
    @State private var dragged: (id: UUID, at: CGPoint)?
    @State private var active: String?
    @State private var panFrom: Crop?
    @State private var zoomFrom: Double?
    @State private var wheel: Any?
    @State private var hovered: (id: UUID, u: Double, v: Double)?
    @FocusState private var focus: UUID?

    private var collage: Collage { model.live ?? document.collage }

    var body: some View {
        GeometryReader { space in
            let size = collage.settings.pageSize
            let fit = max(0.1, min((space.size.width - 64) / size.w, (space.size.height - Self.bottomInset - 72) / size.h))
            let k = fit * model.zoom, zoomed = model.zoom > 1.001
            ZStack {
                if zoomed {
                    // Zoomed, the sheet scrolls behind the floating bar.
                    ScrollView([.horizontal, .vertical]) {
                        page(k).frame(width: size.w * k, height: size.h * k)
                            .padding(.horizontal, 48).padding(.top, 48).padding(.bottom, Self.bottomInset + 48)
                            .background(FreeScrolling())
                            .frame(minWidth: space.size.width, minHeight: space.size.height)
                    }
                } else if !collage.photos.isEmpty {
                    page(k).frame(width: size.w * k, height: size.h * k)
                        .position(x: space.size.width / 2, y: (space.size.height - Self.bottomInset) / 2)
                }
            }
            .onChange(of: fit, initial: true) { _, f in model.fitScale = f }
        }
        .contentShape(Rectangle())
        .onTapGesture { clear() }
        .simultaneousGesture(MagnifyGesture()
            .onChanged { g in
                guard model.cropping == nil else { return }
                let from = pinchFrom ?? model.zoom
                pinchFrom = from
                model.zoom = min(WindowModel.zoomRange.upperBound, max(WindowModel.zoomRange.lowerBound, from * g.magnification))
            }
            .onEnded { _ in pinchFrom = nil })
        .onAppear { startWheel() }
        .onDisappear { if let wheel { NSEvent.removeMonitor(wheel) }; wheel = nil }
    }

    /// A click off the photos: ends the crop, clears the selection and closes the panel.
    private func clear() {
        model.endCrop(saveTo: $document)
        model.selection = nil
        if model.open != nil { BarItem.endEditing { model.open = nil } }
    }

    private func page(_ k: Double) -> some View {
        let c = collage, (boxes, edges) = c.layout(model.page), photos = Array(c.photos(on: model.page))
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(cgColor: Renderer.color(c.settings.color)))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .onTapGesture { clear() }
            ForEach(Array(zip(photos, boxes)), id: \.0.id) { photo, box in
                tile(photo, box, k, boxes: boxes, photos: photos)
            }
            if model.cropping == nil { ForEach(edges) { edge in divider(edge, k) } }
            if let d = dragged, let im = model.thumbs[d.id] {
                Image(decorative: im, scale: 1).resizable().scaledToFill().frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 8)).shadow(radius: 8)
                    .position(d.at).allowsHitTesting(false)
            }
        }
        .coordinateSpace(.named("page"))
    }

    // MARK: Photos

    private func tile(_ p: Photo, _ b: Box, _ k: Double, boxes: [Box], photos: [Photo]) -> some View {
        let cropping = model.cropping == p.id, crop = cropping ? model.draft : p.crop
        let f = LayoutEngine.frame(ratio: p.ratio, crop, w: b.w, h: b.h)
        let target = dragged.flatMap { d in d.id != p.id && rect(b, k).contains(d.at) ? true : nil } ?? false
        return ZStack(alignment: .topLeading) {
            Color.clear
            if let im = model.thumbs[p.id] {
                Image(decorative: im, scale: 1).resizable().interpolation(.high)
                    .frame(width: f.w * k, height: f.h * k)
                    .offset(x: f.x * k, y: f.y * k)
            } else {
                Rectangle().fill(.gray.opacity(0.2))
            }
        }
        .frame(width: b.w * k, height: b.h * k, alignment: .topLeading)
        .clipped()
        .overlay {
            if target { Rectangle().fill(.orange.opacity(0.22)).overlay { Rectangle().strokeBorder(.orange, lineWidth: 4) } }
            else if model.selection == p.id { Rectangle().strokeBorder(Color.accentColor, lineWidth: 2.5) }
            if cropping { Thirds().stroke(.white.opacity(0.55), lineWidth: 1) }
        }
        .contentShape(Rectangle())
        .opacity(model.cropping != nil && !cropping ? 0.35 : dragged?.id == p.id ? 0.45 : 1)
        .onContinuousHover { phase in
            if case .active(let at) = phase { hovered = (p.id, at.x / (b.w * k), at.y / (b.h * k)) } else if hovered?.id == p.id { hovered = nil }
        }
        .gesture(TapGesture(count: 2).onEnded { startCrop(p) })
        .simultaneousGesture(TapGesture().onEnded {
            if model.cropping != p.id { model.endCrop(saveTo: $document) }
            model.selection = p.id
            focus = p.id
        })
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("page"))
            .onChanged { g in
                if model.cropping == p.id {
                    let from = panFrom ?? model.draft
                    panFrom = from
                    model.draft = from.moved(g.translation.width / k, g.translation.height / k, ratio: p.ratio, w: b.w, h: b.h)
                } else if model.cropping == nil { dragged = (p.id, g.location) }
            }
            .onEnded { g in
                panFrom = nil
                guard dragged != nil else { return }
                dragged = nil
                if let i = boxes.firstIndex(where: { rect($0, k).contains(g.location) }), photos[i].id != p.id { swap(p.id, photos[i].id) }
            })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { g in
                guard model.cropping == p.id else { return }
                let from = zoomFrom ?? model.draft.zoom
                zoomFrom = from
                model.draft = model.draft.zoomed(to: from * g.magnification, ratio: p.ratio, w: b.w, h: b.h, u: g.startAnchor.x, v: g.startAnchor.y)
            }
            .onEnded { _ in zoomFrom = nil })
        .focusable(interactions: .activate)
        .focused($focus, equals: p.id)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { key($0, p, b) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Photo \((collage.photos.firstIndex { $0.id == p.id } ?? 0) + 1), \(p.name)")
        .accessibilityAddTraits(model.selection == p.id ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selection = p.id }
        .accessibilityAction(named: "Crop") { startCrop(p) }
        .offset(x: b.x * k, y: b.y * k)
        .zIndex(cropping ? 3 : 0)
    }

    private func rect(_ b: Box, _ k: Double) -> CGRect { CGRect(x: b.x * k, y: b.y * k, width: b.w * k, height: b.h * k) }

    private func startCrop(_ p: Photo) {
        guard model.cropping != p.id else { return }
        model.endCrop(saveTo: $document)
        model.startCrop(p)
        focus = p.id
    }

    private func swap(_ a: UUID, _ b: UUID) {
        guard let i = document.collage.photos.firstIndex(where: { $0.id == a }), let j = document.collage.photos.firstIndex(where: { $0.id == b }) else { return }
        document.collage.photos.swapAt(i, j)
    }

    private func key(_ press: KeyPress, _ p: Photo, _ b: Box) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        guard model.cropping == p.id else {
            if press.key == .return { startCrop(p); return .handled }
            return .ignored
        }
        func move(_ x: Double, _ y: Double) { model.draft = model.draft.moved(x * b.w / 50, y * b.h / 50, ratio: p.ratio, w: b.w, h: b.h) }
        func zoom(_ by: Double) { model.draft = model.draft.zoomed(to: model.draft.zoom + by, ratio: p.ratio, w: b.w, h: b.h) }
        switch press.key {
        case .leftArrow: move(-1, 0)
        case .rightArrow: move(1, 0)
        case .upArrow: move(0, -1)
        case .downArrow: move(0, 1)
        case .return: model.endCrop(saveTo: $document)
        case .escape: model.cropping = nil
        default:
            switch press.characters {
            case "+", "=": zoom(0.1)
            case "-": zoom(-0.1)
            default: return .ignored
            }
        }
        return .handled
    }

    /// The scroll wheel zooms the photo being cropped, around the pointer.
    private func startWheel() {
        guard wheel == nil else { return }
        wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            MainActor.assumeIsolated {
                guard let h = hovered, model.cropping == h.id, let i = collage.photos(on: model.page).firstIndex(where: { $0.id == h.id }) else { return e }
                let b = collage.layout(model.page).boxes[i - collage.photos(on: model.page).startIndex]
                let factor = exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.06))
                model.draft = model.draft.zoomed(to: model.draft.zoom * factor, ratio: collage.photos[i].ratio, w: b.w, h: b.h, u: h.u, v: h.v)
                return nil
            }
        }
    }

    // MARK: Borders

    private func divider(_ e: Edge, _ k: Double) -> some View {
        let length = e.span * k, shown = active == e.id, home = shown && e.offset == 0
        return ZStack {
            Color.clear
            Capsule().fill(home ? Color.orange : Color.accentColor)
                .overlay { Capsule().stroke(.white, lineWidth: 1.5) }
                .frame(width: e.vertical ? 5 : min(28, length * 0.65), height: e.vertical ? min(28, length * 0.65) : 5)
                .opacity(shown ? 1 : 0.8)
        }
        .frame(width: e.vertical ? 14 : length, height: e.vertical ? length : 14)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { (e.vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set() } else { NSCursor.arrow.set() }
        }
        .gesture(TapGesture(count: 2).onEnded { document.collage.setOffset(0, edge: e.id, page: model.page) })
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("page"))
            .onChanged { g in
                active = e.id
                guard let start = document.collage.layout(model.page).edges.first(where: { $0.id == e.id }) else { return }
                var v = start.offset + (e.vertical ? g.translation.width : g.translation.height) / k
                v = min(start.hi, max(start.lo, v))
                if abs(v) * k <= 6, start.lo <= 0, start.hi >= 0 { v = 0 }
                var next = document.collage
                next.setOffset(v, edge: e.id, page: model.page)
                model.live = next
            }
            .onEnded { _ in
                active = nil
                if let next = model.live { model.live = nil; document.collage = next }
            })
        .accessibilityElement()
        .accessibilityLabel(e.full ? (e.vertical ? "Column border" : "Row border") : "Photo border")
        .accessibilityValue("\(Int(e.pos.rounded())) millimeters")
        .accessibilityAdjustableAction { direction in
            document.collage.setOffset(min(e.hi, max(e.lo, e.offset + (direction == .increment ? 1 : -1))), edge: e.id, page: model.page)
        }
        .help("Drag to resize. Double-click to put it back.")
        .offset(x: e.vertical ? e.pos * k - 7 : e.cross * k, y: e.vertical ? e.cross * k : e.pos * k - 7)
        .zIndex(e.full ? 2 : 1)
    }
}

private struct Thirds: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            for i in [1.0, 2.0] {
                p.move(to: CGPoint(x: r.width * i / 3, y: 0)); p.addLine(to: CGPoint(x: r.width * i / 3, y: r.height))
                p.move(to: CGPoint(x: 0, y: r.height * i / 3)); p.addLine(to: CGPoint(x: r.width, y: r.height * i / 3))
            }
        }
    }
}
