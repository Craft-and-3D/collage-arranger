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

    private var collage: Collage {
        var c = model.live ?? document.collage
        if let t = model.typing { c.setParts(t.parts, of: t.id) }
        return c
    }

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
                } else if !collage.items.isEmpty {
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
        let c = collage, plan = c.plan(model.page), placed = c.placed(model.page, plan: plan, setter: Fonts.setter)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(cgColor: Renderer.color(c.settings.color)))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WindowModel.canvas)) } action: { model.pageFrame = $0 }
                .onTapGesture { clear() }
            ForEach(placed) { tile($0, k, placed: placed) }
            if model.cropping == nil { ForEach(plan.edges) { edge in divider(edge, k) } }
            if let d = dragged {
                ItemThumb(item: c[d.id], image: model.thumbs[d.id]).frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 8)).shadow(radius: 8)
                    .position(d.at).allowsHitTesting(false)
            }
        }
        .coordinateSpace(.named("page"))
        .onChange(of: dragged?.id) { _, id in model.dragging = id != nil }
    }

    // MARK: Photos and texts

    private func tile(_ p: Placed, _ k: Double, placed: [Placed]) -> some View {
        let cropping = model.cropping == p.id, b = p.cell
        let target = dragged.flatMap { d in d.id != p.id && rect(b, k).contains(d.at) ? true : nil } ?? false
        return ZStack(alignment: .topLeading) {
            Color.clear
            if let photo = p.item.photo { picture(photo, p, k, cropping: cropping) }
            if let t = p.text {
                TextView(text: t, k: k).offset(x: (t.box.x - b.x) * k, y: (t.box.y - b.y) * k).opacity(cropping ? 0.35 : 1)
            }
            if p.item.text?.words.isEmpty == true {
                // Only on the screen: an empty text prints as an empty place.
                Rectangle().strokeBorder(.gray.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .overlay { Image(systemName: "textformat").foregroundStyle(.gray) }
            }
        }
        .frame(width: b.w * k, height: b.h * k, alignment: .topLeading)
        .clipped()
        .overlay {
            if target { Rectangle().fill(.orange.opacity(0.22)).overlay { Rectangle().strokeBorder(.orange, lineWidth: 4) } }
            else if model.selection == p.id, !cropping { Rectangle().strokeBorder(Color.accentColor, lineWidth: 2.5) }
        }
        .background {
            if model.selection == p.id {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WindowModel.canvas)) } action: { model.itemFrame = (p.id, $0) }
            }
        }
        .contentShape(Rectangle())
        .opacity(model.cropping != nil && !cropping ? 0.35 : dragged?.id == p.id ? 0.45 : 1)
        .onContinuousHover { phase in
            if case .active(let at) = phase { hovered = (p.id, (at.x / k - p.box.x + b.x) / p.box.w, (at.y / k) / p.box.h) } else if hovered?.id == p.id { hovered = nil }
        }
        .gesture(TapGesture(count: 2).onEnded { open(p.item) })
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
                    model.draft = from.moved(g.translation.width / k, g.translation.height / k, ratio: p.item.ratio, w: p.box.w, h: p.box.h)
                } else if model.cropping == nil { dragged = (p.id, g.location) }
            }
            .onEnded { g in
                panFrom = nil
                guard dragged != nil else { return }
                dragged = nil
                if let to = placed.first(where: { rect($0.cell, k).contains(g.location) }), to.id != p.id { swap(p.id, to.id) }
            })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { g in
                guard model.cropping == p.id else { return }
                let from = zoomFrom ?? model.draft.zoom
                zoomFrom = from
                model.draft = model.draft.zoomed(to: from * g.magnification, ratio: p.item.ratio, w: p.box.w, h: p.box.h, u: g.startAnchor.x, v: min(1, g.startAnchor.y * b.h / p.box.h))
            }
            .onEnded { _ in zoomFrom = nil })
        .focusable(interactions: .activate)
        .focused($focus, equals: p.id)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { key($0, p) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(collage.label(p.item))
        .accessibilityAddTraits(model.selection == p.id ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selection = p.id }
        .accessibilityAction(named: p.item.photo == nil ? "Edit Text" : "Crop") { open(p.item) }
        .accessibilityActions {
            if p.item.photo != nil {
                Button("Caption") { model.endCrop(saveTo: $document); model.editText(p.id) }
                Button("More About This Photo") { model.endCrop(saveTo: $document); model.selection = p.id; model.open = .photo }
            }
            Button("Remove from Collage") { model.cropping = nil; document.collage.items.removeAll { $0.id == p.id } }
        }
        .offset(x: b.x * k, y: b.y * k)
        .zIndex(cropping ? 3 : 0)
    }

    /// The photo in its box, cropped; moving while it plays.
    private func picture(_ photo: Photo, _ p: Placed, _ k: Double, cropping: Bool) -> some View {
        let b = p.box, f = cropping ? LayoutEngine.frame(ratio: photo.ratio, model.draft, w: b.w, h: b.h) : p.frame
        return ZStack(alignment: .topLeading) {
            Color.clear
            if let im = (model.playing == photo.id ? model.moving : nil) ?? model.thumbs[photo.id] {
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
            if cropping {
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 2.5)
                Thirds().stroke(.white.opacity(0.55), lineWidth: 1)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if photo.frames > 1, model.playing != photo.id, model.cropping == nil {
                Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.white).padding(5).background(.black.opacity(0.55), in: Circle()).padding(6)
                    .help("An animated image: one still prints, the HTML export moves")
            }
        }
        .offset(x: (b.x - p.cell.x) * k, y: (b.y - p.cell.y) * k)
    }

    private func rect(_ b: Box, _ k: Double) -> CGRect { CGRect(x: b.x * k, y: b.y * k, width: b.w * k, height: b.h * k) }

    /// A double-click or Return: crops a photo, edits a text.
    private func open(_ item: Item) {
        guard model.cropping != item.id else { return }
        model.endCrop(saveTo: $document)
        if let p = item.photo, let now = document.collage[p.id]?.photo {
            model.startCrop(now)
            focus = p.id
        } else { model.editText(item.id) }
    }

    private func swap(_ a: UUID, _ b: UUID) {
        model.endTyping(saveTo: $document)
        guard let i = document.collage.items.firstIndex(where: { $0.id == a }), let j = document.collage.items.firstIndex(where: { $0.id == b }) else { return }
        document.collage.items.swapAt(i, j)
    }

    private func key(_ press: KeyPress, _ p: Placed) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        guard model.cropping == p.id else {
            if press.key == .return { open(p.item); return .handled }
            if press.key == .escape, model.selection != nil { model.selection = nil; return .handled }
            return .ignored
        }
        let b = p.box, r = p.item.ratio
        func move(_ x: Double, _ y: Double) { model.draft = model.draft.moved(x * b.w / 50, y * b.h / 50, ratio: r, w: b.w, h: b.h) }
        func zoom(_ by: Double) { model.draft = model.draft.zoomed(to: model.draft.zoom + by, ratio: r, w: b.w, h: b.h) }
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
                guard let h = hovered, model.cropping == h.id, let p = collage.placed(model.page).first(where: { $0.id == h.id }) else { return e }
                let factor = exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.06))
                model.draft = model.draft.zoomed(to: model.draft.zoom * factor, ratio: p.item.ratio, w: p.box.w, h: p.box.h, u: h.u, v: min(1, h.v))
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
                guard let start = document.collage.plan(model.page).edges.first(where: { $0.id == e.id }) else { return }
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
        .accessibilityLabel(e.full ? (e.vertical ? "Column border" : "Row border") : "Border")
        .accessibilityValue("\(Int(e.pos.rounded())) millimeters")
        .accessibilityAdjustableAction { direction in
            document.collage.setOffset(min(e.hi, max(e.lo, e.offset + (direction == .increment ? 1 : -1))), edge: e.id, page: model.page)
        }
        .help("Drag to resize. Double-click to put it back.")
        .offset(x: e.vertical ? e.pos * k - 7 : e.cross * k, y: e.vertical ? e.cross * k : e.pos * k - 7)
        .zIndex(e.full ? 2 : 1)
    }
}

extension Collage {
    func placed(_ page: Int) -> [Placed] { placed(page, plan: plan(page), setter: Fonts.setter) }
    /// "Photo 3, Beach.jpg", with its caption; "Text: Summer".
    func label(_ item: Item) -> String {
        guard let p = item.photo else { return "Text: \(item.name)" }
        return "Photo \((photos.firstIndex { $0.id == p.id } ?? 0) + 1), \(p.name)" + (p.caption.isEmpty ? "" : ", \(p.caption.words)")
    }
}

/// Text on the sheet, drawn by the same code as the PDF's.
private struct TextView: View {
    let text: TextDraw
    let k: Double
    var body: some View {
        Canvas { g, size in
            g.withCGContext { ctx in
                ctx.translateBy(x: 0, y: size.height)
                ctx.scaleBy(x: k, y: -k)
                ctx.translateBy(x: -text.box.x, y: 0)
                Renderer.draw(text, height: text.box.y + text.box.h, in: ctx)
            }
        }
        .frame(width: text.box.w * k, height: text.box.h * k)
        .allowsHitTesting(false)
    }
}

/// An item in lists and while it is dragged.
struct ItemThumb: View {
    let item: Item?
    let image: CGImage?
    var body: some View {
        if let t = item?.text {
            Rectangle().fill(t.fill.isEmpty ? Color(nsColor: .textBackgroundColor) : Color(hex: t.fill))
                .overlay {
                    Text(t.words.isEmpty ? "T" : String(t.words.prefix(24))).font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center)
                        .foregroundStyle(t.fill.isEmpty ? Color(nsColor: .textColor) : Color(hex: t.parts[0].look.color)).padding(3)
                }
        } else if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { Color.gray.opacity(0.2) }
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
