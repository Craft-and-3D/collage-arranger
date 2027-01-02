// The floating bar, as in Repeat & Crop: pills that show an icon and the current value (the
// name is in the tooltip) and open one shared panel, which can be moved by its header. The
// capsule on the left is about what you look at: the page, and the selected photo. While cropping, the bar holds the crop tools.

import AppKit
import SwiftUI

enum BarItem: String, CaseIterable, Identifiable {
    case sheet, layout, page, spacing
    /// The selected photo's or text's capsule.
    case photo
    var id: String { rawValue }

    /// The settings pills, in order.
    static let settings: [BarItem] = [.sheet, .layout, .spacing]

    var title: String {
        switch self {
        case .sheet: "Sheet"
        case .layout: "Layout"
        case .page: "Page"
        case .spacing: "Spacing"
        case .photo: "This photo"
        }
    }
    var width: CGFloat { self == .sheet ? 270 : 320 }

    /// Ends typing in a text field first, so its value is kept, then runs `body`.
    @MainActor static func endEditing(then body: @escaping @MainActor () -> Void) {
        if let window = NSApp.keyWindow, window.firstResponder is NSText {
            window.makeFirstResponder(nil)
            DispatchQueue.main.async { body() }
        } else {
            body()
        }
    }
}

struct Paper: Hashable, Identifiable {
    var name: String, w, h: Double
    var id: String { name }
    static let all = [
        Paper(name: "A4", w: 210, h: 297), Paper(name: "A5", w: 148, h: 210), Paper(name: "A3", w: 297, h: 420),
        Paper(name: "US Letter", w: 215.9, h: 279.4), Paper(name: "US Tabloid", w: 279.4, h: 431.8),
        Paper(name: "10 × 15 cm (4 × 6 in)", w: 100, h: 150), Paper(name: "13 × 18 cm (5 × 7 in)", w: 130, h: 180),
        Paper(name: "20 × 25 cm (8 × 10 in)", w: 200, h: 250), Paper(name: "Square, 200 × 200 mm", w: 200, h: 200),
    ]
    static func of(_ s: Settings) -> Paper? { all.first { $0.w == s.width && $0.h == s.height } }
}

/// The bar's buttons, by item, so the panel can point at the open one.
private struct BarButtonAnchors: PreferenceKey {
    static let defaultValue: [BarItem: Anchor<CGRect>] = [:]
    static func reduce(value: inout [BarItem: Anchor<CGRect>], nextValue: () -> [BarItem: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct BottomBar: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    @State private var mover = PanelMover()
    @State private var positions = PanelPositions.shared
    @State private var width: CGFloat = 1200
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let edgeInset: CGFloat = 18
    private static let barPadding: CGFloat = 6
    private static let caret = CGSize(width: 18, height: 8)
    private static let caretGap: CGFloat = 4
    private static let margin: CGFloat = 8

    private var s: Settings { (model.live ?? document.collage).settings }
    private var selected: Item? { model.selection.flatMap { document.collage[$0] } }
    private func title(_ item: BarItem) -> String {
        item == .photo && selected?.text != nil ? "This text" : item == .page ? "Page \(model.page + 1)" : item.title
    }
    /// Icons alone when the values would run into the zoom control.
    private var showsValues: Bool { width >= (selected == nil ? 920 : 1180) }

    var body: some View {
        bar
            .disabled(model.busy != nil)
            .padding(.bottom, Self.edgeInset)
            // Fills the canvas so the panel can be placed anywhere in it; the empty parts
            // take no clicks.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .overlayPreferenceValue(BarButtonAnchors.self) { anchors in
                GeometryReader { proxy in
                    if let item = model.open, let anchor = anchors[item] {
                        panel(item, button: proxy[anchor], in: proxy.size)
                    }
                }
                .coordinateSpace(.named(PanelMover.space))
                .onPreferenceChange(PanelFrameKey.self) { frame in
                    // Called on the main thread (the closure is only marked Sendable).
                    MainActor.assumeIsolated { mover.frame = frame }
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size, initial: true) { mover.geometry.canvas = proxy.size; width = proxy.size.width }
                }
            }
            // Selecting a photo opens its panel, unless a second click starts cropping it;
            // the panel closes with the selection.
            .task(id: model.selection) {
                guard model.selection != nil else {
                    if model.open == .photo { setOpen(nil) }
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled, model.cropping == nil { setOpen(.photo) }
            }
            .onChange(of: model.cropping) { _, id in if id != nil { setOpen(nil) } }
            .onAppear { mover.geometry.reserved = barRoom }
            .onChange(of: model.open) { mover.cancelDrag() }
            .focusedSceneValue(\.openBarPanel, OpenBarPanel(key: model.open?.rawValue))
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: model.open)
            .background {
                // Esc closes the panel (only while it is open).
                if model.open != nil {
                    Button("Close Panel") { setOpen(nil) }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }

    @ViewBuilder private var bar: some View {
        if model.cropping != nil {
            crop.barCapsule(padding: Self.barPadding).accessibilityElement(children: .contain).accessibilityLabel("Crop")
        } else {
            HStack(spacing: 12) {
                if !document.collage.items.isEmpty {
                    // These two always say what they are about.
                    HStack(spacing: 4) {
                        button(.page, value: value(.page), named: true) { BarIcon(item: .page).frame(width: 18, height: 18) }
                        if let p = selected {
                            Divider().frame(height: 20).padding(.horizontal, 2)
                            button(.photo, value: showsValues ? p.name : p.photo == nil ? "Text" : "Photo", named: true) {
                                if p.photo == nil { Image(systemName: "textformat") } else { ArtworkThumb(image: model.thumbs[p.id], height: 14) }
                            }
                        }
                    }
                    .barCapsule(padding: Self.barPadding, accent: selected != nil)
                    .accessibilityElement(children: .contain).accessibilityLabel("This page")
                }
                HStack(spacing: 4) {
                    ForEach(BarItem.settings) { item in
                        button(item, value: value(item)) { BarIcon(item: item).frame(width: 18, height: 18) }
                    }
                }
                .barCapsule(padding: Self.barPadding)
                .accessibilityElement(children: .contain).accessibilityLabel("Layout")
            }
        }
    }

    private func value(_ item: BarItem) -> String {
        switch item {
        case .sheet: "\(Paper.of(s)?.name ?? "\(mm(s.width)) × \(mm(s.height)) mm") \(s.landscape ? "landscape" : "portrait")"
        case .layout: s.base.name + (s.base.mode == .places ? "" : ", \(s.base.perPage)")
        case .page: "Page \(model.page + 1)" + (showsValues && s.own[model.page] != nil ? ", own layout" : "")
        case .spacing: "Gap \(mm(s.gap)), margin \(mm(s.margin))"
        case .photo: ""
        }
    }

    private func setOpen(_ item: BarItem?) {
        guard item != model.open else { return }
        BarItem.endEditing { model.open = item }
    }

    private func button<Icon: View>(_ item: BarItem, value: String, named: Bool = false, @ViewBuilder icon: @escaping () -> Icon) -> some View {
        // A click on the open panel's button keeps it open; Escape, a click on the canvas or
        // the menu command close it.
        BarPill(label: title(item), value: value, isOpen: model.open == item, showsValue: named || showsValues, action: { setOpen(item) }, icon: icon)
            .anchorPreference(key: BarButtonAnchors.self, value: .bounds) { [item: $0] }
    }

    // MARK: The panel

    /// The room the bar takes, which panels in corners keep clear of.
    private var barRoom: EdgeInsets { EdgeInsets(top: 0, leading: 0, bottom: Self.edgeInset + 36 + 2 * Self.barPadding, trailing: 0) }

    /// The open panel and its pointer, above the open button. A panel that was moved sits
    /// where it was put, without the pointer.
    private func panel(_ item: BarItem, button: CGRect, in size: CGSize) -> some View {
        let spot = mover.spot(for: item.rawValue, in: positions)
        let moved = PanelGeometry(canvas: size, reserved: barRoom)
        let reach = Self.barPadding + Self.caretGap, caret = Self.caret, m = Self.margin
        let caretFrame = CGRect(x: button.midX - caret.width / 2, y: button.minY - reach - caret.height, width: caret.width, height: caret.height)

        return ZStack(alignment: .topLeading) {
            // Pins the alignment line to the canvas corner, so the guides below are canvas
            // positions. (It draws nothing and takes no clicks.)
            Color.clear.frame(width: size.width, height: size.height)
            panelBody(item, limit: size.height - barRoom.bottom - caret.height - Self.caretGap - 44)
                .alignmentGuide(.leading) { d in
                    if let spot { return -moved.origin(spot, size: CGSize(width: d.width, height: d.height)).x }
                    return -max(m, min(button.midX - d.width / 2, size.width - d.width - m))
                }
                .alignmentGuide(.top) { d in
                    if let spot { return -moved.origin(spot, size: CGSize(width: d.width, height: d.height)).y }
                    return -(caretFrame.minY + 1 - d.height)
                }
            if spot == nil {
                PanelCaret(edge: .bottom)
                    .frame(width: caretFrame.width, height: caretFrame.height)
                    .alignmentGuide(.leading) { _ in -caretFrame.minX }
                    .alignmentGuide(.top) { _ in -caretFrame.minY }
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .transition(.opacity)
    }

    private func panelBody(_ item: BarItem, limit: CGFloat) -> some View {
        VStack(spacing: 0) {
            PanelHeader(key: item.rawValue, title: title(item), mover: mover)
            content(item, limit: limit).frame(width: item.width)
        }
        .fixedSize()
        .background { PanelBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .floatingBorder(12)
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title(item))
        .measuredPanelFrame()
    }

    @ViewBuilder private func content(_ item: BarItem, limit: CGFloat) -> some View {
        switch item {
        case .sheet: SheetPanel(document: $document)
        case .layout: UpTo(limit: limit) { LayoutPanel(document: $document, model: model) { setOpen(.page) } }
        case .page: UpTo(limit: limit) { PagePanel(document: $document, model: model) }
        case .spacing: SpacingPanel(document: $document, model: model)
        case .photo:
            // Never over the bar, which has the page's button too.
            UpTo(limit: limit) {
                if let p = selected?.photo { PhotoPanel(document: $document, model: model, photo: p).id(p.id) }
                else if let t = selected?.text { TextPanel(document: $document, model: model, text: t).id(t.id) }
            }
        }
    }

    // MARK: Cropping

    private var crop: some View {
        HStack(spacing: 6) {
            Image(systemName: "crop").foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { model.draft.zoom }, set: { zoom($0) }), in: 1...4).frame(width: 150).accessibilityLabel("Zoom")
            Text(model.draft.zoom, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 44)
            Button("Reset") { model.draft = Crop() }.buttonStyle(ToolbarTextButtonStyle())
            Button("Cancel") { model.cropping = nil }.buttonStyle(ToolbarTextButtonStyle()).keyboardShortcut(.cancelAction)
            Button("Done") { model.endCrop(saveTo: $document) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 8).frame(height: 36)
    }
    private func zoom(_ z: Double) {
        guard let p = document.collage.placed(model.page).first(where: { $0.id == model.cropping }) else { return }
        model.draft = model.draft.zoomed(to: z, ratio: p.item.ratio, w: p.box.w, h: p.box.h)
    }
}

/// "210" or "215.9".
func mm(_ v: Double) -> String { v.formatted(.number.grouping(.never).precision(.fractionLength(0...1))) }

private func readMM(_ text: String) -> Double? {
    Double(text.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." })
}

// MARK: - Panels

/// Orientation, the sizes as a menu with a check, then a custom size.
private struct SheetPanel: View {
    @Binding var document: CollageDocument
    @State private var customOpen = false

    var body: some View {
        let s = document.collage.settings, current = Paper.of(s)
        VStack(alignment: .leading, spacing: 0) {
            Picker("Orientation", selection: $document.collage.settings.landscape) {
                Label("Portrait", systemImage: "rectangle.portrait").tag(false)
                Label("Landscape", systemImage: "rectangle").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            .padding(.horizontal, 6).padding(.vertical, 6)
            MenuSeparator()
            ForEach(Paper.all) { p in
                MenuRow(action: { document.collage.settings.width = p.w; document.collage.settings.height = p.h; customOpen = false }, selected: p == current) {
                    MenuCheck(on: p == current)
                    Text(p.name).lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(mm(p.w)) × \(mm(p.h))").font(.system(size: 12)).monospacedDigit().lineLimit(1).menuDim()
                }
                .accessibilityLabel("\(p.name), \(mm(p.w)) by \(mm(p.h)) millimeters")
            }
            MenuSeparator()
            MenuRow(action: { customOpen.toggle() }, open: customOpen, expanded: customOpen) {
                MenuCheck(on: current == nil)
                Text("Custom size…")
                Spacer()
                if current == nil { Text("\(mm(s.width)) × \(mm(s.height))").menuDim() }
            }
            if customOpen {
                HStack(spacing: 6) {
                    side("Width", $document.collage.settings.width)
                    Text("×").foregroundStyle(.secondary).accessibilityHidden(true)
                    side("Height", $document.collage.settings.height)
                    Text("mm").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
        .font(.system(size: 13))
        .padding(5)
    }

    private func side(_ name: String, _ value: Binding<Double>) -> some View {
        NumberBox(title: name, value: value, range: Settings.sides, step: 1, show: { mm($0) }, read: { readMM($0) }, width: 60)
    }
}

extension SheetLayout {
    var name: String {
        switch mode {
        case .masonry: "Masonry"
        case .justified: "Justified"
        case .grid: "Grid"
        case .lanes: "Whole photos"
        case .places: arrangement?.name ?? ""
        }
    }
}

extension SheetLayout {
    /// For menus and for telling what is chosen: the mode, or the arrangement.
    var kind: String { mode == .places ? "places:" + places : mode.rawValue }
    /// Another kind of layout, with this one's numbers where it has any.
    func changed(to kind: String) -> SheetLayout {
        if kind.hasPrefix("places:") { return SheetLayout(mode: .places, places: String(kind.dropFirst(7))) }
        return SheetLayout(mode: LayoutMode(rawValue: kind) ?? .masonry, perPage: mode == .places ? 9 : perPage, strips: mode == .places ? 0 : strips)
    }
    /// A start for an alternating layout that looks different from this one.
    var another: SheetLayout { kind == "places:one" ? SheetLayout(mode: .grid, perPage: 4) : SheetLayout(mode: .places, places: "one") }
}

/// The layout of every page, and the ones that alternate with it.
private struct LayoutPanel: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    /// Opens the page’s panel.
    var showPage: () -> Void

    private var s: Settings { document.collage.settings }

    var body: some View {
        Form {
            Section {
                if s.own[model.page] != nil {
                    HStack {
                        note("Page \(model.page + 1) has its own layout.")
                        Spacer(minLength: 4)
                        Button("Page Options", action: showPage).buttonStyle(.link)
                    }
                } else if let a = s.alternate(model.page) {
                    note("Page \(model.page + 1) uses the alternating layout for every \(a.every) pages.")
                }
                LayoutPicker(layout: $document.collage.settings.base, more: $model.moreLayouts)
            }
            Section {
                Toggle("Alternating layouts", isOn: Binding(get: { !s.alternating.isEmpty }, set: { on in
                    if !on { model.spare = s.alternating }
                    document.collage.settings.alternating = !on ? [] : model.spare.isEmpty ? [Alternating(every: 2, layout: s.base.another)] : model.spare
                }))
                ForEach(s.alternating.indices, id: \.self) { i in AlternatingRow(document: $document, index: i) }
                if !s.alternating.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        if s.alternating.count < Limits.alternating { Button("Add Layout Every…", action: add) }
                        let e = s.alternating[0].every
                        note(s.alternating.count > 1 ? "On a page where two meet, the rarer one is used." : "That is pages \(e), \(2 * e), \(3 * e) and so on.")
                    }
                }
            }
        }
        .popoverForm()
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func add() {
        let every = Settings.every.first { n in !s.alternating.contains { $0.every == n } } ?? 2
        document.collage.settings.alternating.append(Alternating(every: every, layout: s.base.another))
    }
}

/// "Every 3 pages: Grid", with a button that removes it.
private struct AlternatingRow: View {
    @Binding var document: CollageDocument
    let index: Int

    /// Reading stays safe while a removed row goes away.
    private var line: Binding<Alternating> {
        Binding(get: { let all = document.collage.settings.alternating; return all.indices.contains(index) ? all[index] : Alternating(every: 2, layout: SheetLayout()) },
                set: { v in if document.collage.settings.alternating.indices.contains(index), v != line.wrappedValue { document.collage.settings.alternating[index] = v } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Every")
                NumberBox(title: "Every how many pages", value: Binding(get: { Double(line.wrappedValue.every) }, set: { line.wrappedValue.every = Int($0.rounded()) }),
                          range: 2...100, step: 1, show: { String(Int($0.rounded())) }, read: { Double($0.filter(\.isNumber)) }, width: 40)
                Text("pages")
                Spacer(minLength: 0)
                Button { document.collage.settings.alternating.remove(at: index) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 20) }
                    .buttonStyle(RingedPlainButtonStyle(cornerRadius: 5)).foregroundStyle(.secondary)
                    .help("Remove").accessibilityLabel("Remove alternating layout \(index + 1)")
            }
            Picker("Alternating layout \(index + 1)", selection: Binding(get: { line.wrappedValue.layout.kind }, set: { line.wrappedValue.layout = line.wrappedValue.layout.changed(to: $0) })) {
                ForEach(LayoutMode.flows, id: \.self) { LayoutLabel(layout: SheetLayout(mode: $0)).tag(SheetLayout(mode: $0).kind) }
                Divider()
                ForEach(Arrangement.all) { a in LayoutLabel(layout: SheetLayout(mode: .places, places: a.id)).tag("places:" + a.id) }
            }
            .labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
        if line.wrappedValue.layout.mode != .places { PerPageRow(layout: line.layout) }
    }
}

private struct PerPageRow: View {
    @Binding var layout: SheetLayout
    var body: some View {
        LabeledContent("Photos per page") {
            NumberBox(title: "Photos per page", value: Binding(get: { Double(layout.perPage) }, set: { layout.perPage = Int($0.rounded()) }),
                      range: 1...100, step: 1, show: { String(Int($0.rounded())) }, read: { Double($0.filter(\.isNumber)) }, width: 52)
        }
    }
}

/// The common layouts on one line, the set arrangements under More Layouts, and the numbers of the chosen one.
private struct LayoutPicker: View {
    @Binding var layout: SheetLayout
    @Binding var more: Bool

    var body: some View {
        VStack(spacing: 6) {
            grid(4) { ForEach(LayoutMode.flows, id: \.self) { mode in pick(layout.changed(to: mode.rawValue), title: mode == .lanes ? "Whole" : SheetLayout(mode: mode).name) } }
            Button { more.toggle() } label: {
                HStack(spacing: 8) {
                    Text("More layouts")
                    Spacer(minLength: 4)
                    if layout.mode == .places { Text(layout.name).fontWeight(.medium).foregroundStyle(Color.accentColor) }
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(more ? 180 : 0))
                }
                .padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6))
            .accessibilityValue((layout.mode == .places ? layout.name + ", " : "") + (more ? "open" : "closed"))
            if more { grid(6) { ForEach(Arrangement.all) { a in pick(SheetLayout(mode: .places, places: a.id)) } } }
        }
        if layout.mode != .places {
            PerPageRow(layout: $layout)
            Picker(layout.mode == .justified ? "Rows" : "Columns", selection: $layout.strips) {
                Text("Automatic").tag(0)
                ForEach(1...10, id: \.self) { Text(String($0)).tag($0) }
            }
        }
    }

    private func grid<C: View>(_ columns: Int, @ViewBuilder _ content: () -> C) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6, content: content)
    }

    private func pick(_ l: SheetLayout, title: String? = nil) -> some View {
        let on = l.kind == layout.kind
        return Button { if !on { layout = l } } label: {
            VStack(spacing: 3) {
                LayoutIcon(layout: l).frame(width: 30, height: 24)
                if let title { Text(title).font(.system(size: 11)).lineLimit(1) }
            }
            .foregroundStyle(on ? Color.accentColor : .secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(on ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 7))
        .help(l.name)
        .accessibilityLabel(l.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What is set for the page that shows: its own layout, and a way back from what was moved by hand.
private struct PagePanel: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel

    var body: some View {
        let c = document.collage, page = model.page, borders = c.hasMovedBorders(page), crops = c.hasCrops(page)
        Form {
            Section {
                Toggle("Different layout on this page", isOn: Binding(get: { c.settings.own[page] != nil }, set: { on in
                    document.collage.settings.own[page] = on ? c.settings.layout(page) : nil
                }))
                if c.settings.own[page] != nil {
                    LayoutPicker(layout: Binding(get: { document.collage.settings.layout(page) }, set: { document.collage.settings.own[page] = $0 }), more: $model.morePageLayouts)
                }
            }
            if borders || crops {
                Section {
                    HStack {
                        if borders {
                            Button("Reset Borders") { document.collage.resetBorders(page) }.help("Put this page’s borders back where the layout had them")
                        }
                        Spacer(minLength: 0)
                        if crops {
                            Button("Reset Crops") { document.collage.resetCrops(page) }.help("Put this page’s photos back to no zoom, centered")
                        }
                    }
                }
            }
        }
        .popoverForm()
    }
}

/// Its content, or the content in a scroll view when it is higher than `limit`.
private struct UpTo<Content: View>: View {
    let limit: CGFloat
    @ViewBuilder let content: () -> Content

    private struct Cap: Layout {
        let limit: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: limit)) ?? .zero
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
    var body: some View {
        Cap(limit: limit) {
            ViewThatFits(in: .vertical) {
                content()
                ScrollView(.vertical) { content() }
                    // COLLAGE_SCROLL=1 shows the end of a panel, for screenshots.
                    .defaultScrollAnchor(ProcessInfo.processInfo.environment["COLLAGE_SCROLL"] != nil ? .bottom : nil)
            }
        }
    }
}

/// A small drawing of a layout, made by the layout itself.
private struct LayoutIcon: View {
    let layout: SheetLayout
    var body: some View {
        Canvas { ctx, size in
            for box in Self.boxes(layout, size, gap: 2) { ctx.fill(Path(roundedRect: box, cornerRadius: 1), with: .foreground) }
        }
        .accessibilityHidden(true)
    }

    static func boxes(_ layout: SheetLayout, _ size: CGSize, gap: Double) -> [CGRect] {
        let s = Settings(width: size.width, height: size.height, gap: gap, margin: 0)
        let sample = [0.9, 1.6, 1.1, 0.8, 1.4, 1.2], l = SheetLayout(mode: layout.mode, strips: layout.mode == .justified ? 2 : layout.mode == .places ? 0 : 3, places: layout.places)
        return LayoutEngine.plan(s, l, ratios: Array((sample + sample).prefix(layout.arrangement?.cells.count ?? 6))).boxes.map { CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h) }
    }

    /// The same drawings for menus, which take images only. Templates, so the menu colors them like its text, also in the highlighted row.
    @MainActor static let images: [String: NSImage] = {
        let all = LayoutMode.flows.map { SheetLayout(mode: $0) } + Arrangement.all.map { SheetLayout(mode: .places, places: $0.id) }
        return Dictionary(uniqueKeysWithValues: all.map { l in
            // 4 pt of room on the right: the closed button puts the name right against the image.
            let image = NSImage(size: NSSize(width: 24, height: 16), flipped: true) { _ in
                NSColor.black.setFill()
                for b in boxes(l, CGSize(width: 20, height: 16), gap: 1.5) {
                    // Edges on half points, which are whole pixels on a Retina screen.
                    let x = (b.minX * 2).rounded() / 2, y = (b.minY * 2).rounded() / 2
                    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: (b.maxX * 2).rounded() / 2 - x, height: (b.maxY * 2).rounded() / 2 - y), xRadius: 0.75, yRadius: 0.75).fill()
                }
                return true
            }
            image.isTemplate = true
            return (l.kind, image)
        })
    }()
}

/// A layout's drawing and name, for a menu.
private struct LayoutLabel: View {
    let layout: SheetLayout
    var body: some View {
        Label { Text(layout.name) } icon: { if let image = LayoutIcon.images[layout.kind] { Image(nsImage: image) } }
            .labelStyle(.titleAndIcon)
    }
}

private struct SpacingPanel: View {
    @Binding var document: CollageDocument
    var model: WindowModel

    var body: some View {
        Form {
            Section {
                length("Gap", \.gap, Settings.gaps)
                length("Margin", \.margin, Settings.margins)
            }
            Section {
                ColorPicker("Background color", selection: Binding(
                    get: { Color(hex: document.collage.settings.color) },
                    set: { document.collage.settings.color = $0.hex }), supportsOpacity: false)
            }
        }
        .popoverForm()
    }

    /// A slider that shows the sheet while it moves (one undo step when let go), and a box to type in.
    private func length(_ name: String, _ path: WritableKeyPath<Settings, Double>, _ range: ClosedRange<Double>) -> some View {
        let value = (model.live ?? document.collage).settings[keyPath: path]
        return LabeledContent(name) {
            HStack(spacing: 8) {
                Slider(value: Binding(get: { value }, set: { v in
                    var c = model.live ?? document.collage
                    c.settings[keyPath: path] = (v * 2).rounded() / 2
                    model.live = c
                }), in: range) { editing in
                    if !editing, let c = model.live { model.live = nil; if c != document.collage { document.collage = c } }
                }
                .frame(width: 96).accessibilityLabel(name)
                NumberBox(title: name, value: Binding(get: { value }, set: { document.collage.settings[keyPath: path] = $0 }),
                          range: range, step: 0.5, show: { "\(mm($0)) mm" }, read: { readMM($0) }, width: 60)
            }
        }
    }
}

/// The editor of a text or a caption. What is typed shows on the page at once, and goes in the document when the typing pauses.
private struct WordsField: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    let id: UUID
    let title: String
    let parts: [TextPart]
    let background: String
    let text: RichText
    var tall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !tall { Text(title) }
            RichTextField(text: text, title: title, background: background).frame(height: tall ? 96 : 46)
                .clipShape(RoundedRectangle(cornerRadius: 6)).floatingBorder(6)
        }
        .onAppear {
            text.changed = { parts, now in
                model.type(parts, into: id)
                if now { model.endTyping(saveTo: $document) }
            }
            text.load(parts, selectAll: true)
        }
        .onChange(of: parts) { _, now in if model.typing?.id != id { text.load(now, selectAll: false) } }
        .task(id: text.edits) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { model.endTyping(saveTo: $document) }
        }
        .onDisappear { model.endTyping(saveTo: $document) }
        .onChange(of: model.editText, initial: true) { old, now in
            // Only a text asks for the cursor.
            if tall, now > 0, model.wantsCursor {
                model.wantsCursor = false
                DispatchQueue.main.async { text.view.window?.makeFirstResponder(text.view); text.view.selectAll(nil) }
            }
        }
    }
}

/// What the looks have in common, nil when they differ.
private func common<V: Hashable>(_ looks: [TextLook], _ path: WritableKeyPath<TextLook, V>, _ change: @escaping ((inout TextLook) -> Void) -> Void) -> Binding<V?> {
    Binding(get: { Set(looks.map { $0[keyPath: path] }).count == 1 ? looks[0][keyPath: path] : nil }, set: { v in if let v { change { $0[keyPath: path] = v } } })
}

private struct FontRows: View {
    let looks: [TextLook]
    let change: ((inout TextLook) -> Void) -> Void
    /// The ones this Mac has.
    private static let fonts = FontInfo.all.filter(Fonts.has)

    var body: some View {
        let font = common(looks, \.font, change)
        Picker("Font", selection: font) {
            if let id = font.wrappedValue, !Self.fonts.contains(where: { $0.id == id }) { Text((FontInfo.named(id)?.name ?? id) + " (missing)").tag(String?.some(id)) }
            if font.wrappedValue == nil { Text("Mixed").tag(String?.none) }
            ForEach(FontGroup.allCases, id: \.self) { g in
                Section(g.title) { ForEach(Self.fonts.filter { $0.group == g && $0.like == nil }) { Text($0.name).tag(String?.some($0.id)) } }
            }
            Section("Mac Only") { ForEach(Self.fonts.filter { $0.like != nil }) { Text($0.name).tag(String?.some($0.id)) } }
        }
        if let f = font.wrappedValue.flatMap(FontInfo.named), let like = f.like.flatMap(FontInfo.named) {
            Text("Comes with the Mac. Elsewhere it is shown in \(like.name).").font(.callout).foregroundStyle(.secondary)
        }
    }
}
private struct SizeBox: View {
    let looks: [TextLook]
    let sizes: ClosedRange<Double>
    let change: ((inout TextLook) -> Void) -> Void
    var body: some View {
        NumberBox(title: "Size", value: Binding(get: { looks.first?.size ?? 12 }, set: { v in change { $0.size = v } }), range: sizes, step: 1,
                  show: { looks.contains { $0.size != looks[0].size } ? "" : "\(mm($0)) pt" }, read: { readMM($0) }, width: 60)
    }
}
private struct KindPicker: View {
    let text: RichText
    var body: some View {
        let kinds = Set(text.touched.map(\.kind))
        Picker("Kind of paragraph", selection: Binding(get: { kinds.count == 1 ? kinds.first : nil }, set: { if let k = $0 { text.setKind(k) } })) {
            if kinds.count != 1 { Text("Mixed").tag(BlockKind?.none) }
            Text("Heading 1").tag(BlockKind?.some(.h1))
            Text("Heading 2").tag(BlockKind?.some(.h2))
            Text("Heading 3").tag(BlockKind?.some(.h3))
            Text("Paragraph").tag(BlockKind?.some(.p))
        }
        .labelsHidden().fixedSize()
    }
}

/// One flat row, as in Letters Designer: color, bold and italic for the selected words, then alignment and direction.
/// A small triangle marks what opens something; the others act at once.
private struct StyleRow: View {
    let text: RichText
    /// What the alignment and direction are of: the paragraphs the selection touches, or the caption.
    let parts: [TextPart]
    let align: (TextAlign) -> Void
    let turn: (TextFlow) -> Void

    private static let names: [TextAlign: String] = [.left: "Left", .center: "Center", .right: "Right"]
    private static func icon(_ a: TextAlign) -> String { a == .left ? "text.alignleft" : a == .center ? "text.aligncenter" : "text.alignright" }

    var body: some View {
        let ink = text.style.color.isEmpty ? parts.first?.look.color ?? "#333333" : text.style.color
        let aligns = Set(parts.map(\.look.align)), shown = parts.first?.look.align ?? .center
        let reads = parts.first?.reads ?? .ltr, other: TextFlow = reads == .rtl ? .ltr : .rtl
        HStack(spacing: 0) {
            Button { InkPanel.shared.open(ink) { [text] in text.setColor($0) } } label: {
                VStack(spacing: 1) {
                    Text("A").font(.system(size: 13, weight: .semibold, design: .serif))
                    RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: ink)).frame(width: 16, height: 4)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.primary.opacity(0.3), lineWidth: 0.5))
                }
                .modifier(Flat(on: false))
            }
            .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6)).overlay { corner }
            .accessibilityLabel("Color of the selected text").help("Color of the selected text")
            rule
            letter("B", "Bold", "Bold (⌘B)", text.style.bold, .system(size: 14, weight: .bold, design: .serif)) { text.toggleBold() }
            Spacer(minLength: 0)
            letter("I", "Italic", "Italic (⌘I)", text.style.italic, .system(size: 14, design: .serif).italic()) { text.toggleItalic() }
            rule
            Menu {
                Picker("Alignment", selection: Binding(get: { aligns.count == 1 ? aligns.first : nil }, set: { if let a = $0 { align(a) } })) {
                    ForEach(TextAlign.allCases, id: \.self) { a in Label(Self.names[a]!, systemImage: Self.icon(a)).tag(TextAlign?.some(a)) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: { Image(systemName: Self.icon(shown)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.primary)
                .frame(width: 34, height: 28).overlay { corner }
                .accessibilityLabel("Alignment: " + (aligns.count == 1 ? Self.names[shown]! : "Mixed")).help("Alignment")
            Spacer(minLength: 0)
            Button { turn(other) } label: {
                VStack(spacing: 0) {
                    Image(systemName: "paragraphsign").font(.system(size: 10, weight: .medium))
                    Image(systemName: reads == .rtl ? "arrow.left" : "arrow.right").font(.system(size: 9, weight: .semibold))
                }
                .modifier(Flat(on: false))
            }
            .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6))
            .accessibilityLabel("Direction: " + Self.way(reads)).help("\(Self.way(reads)). Click for \(Self.way(other).lowercased()).")
        }
        .onDisappear { InkPanel.shared.close() }
    }
    private static func way(_ d: TextFlow) -> String { d == .rtl ? "Right to left" : "Left to right" }
    private var rule: some View {
        HStack(spacing: 0) { Spacer(minLength: 0); Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 20); Spacer(minLength: 0) }.accessibilityHidden(true)
    }
    private var corner: some View {
        Path { p in p.move(to: CGPoint(x: 31, y: 19)); p.addLine(to: CGPoint(x: 31, y: 24)); p.addLine(to: CGPoint(x: 26, y: 24)); p.closeSubpath() }
            .fill(Color.primary.opacity(0.6)).frame(width: 34, height: 28).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func letter(_ c: String, _ name: String, _ tip: String, _ on: Bool, _ font: Font, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(c).font(font).modifier(Flat(on: on)) }
            .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6)).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : []).help(tip)
    }
    private struct Flat: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View {
            content.frame(width: 34, height: 28).foregroundStyle(on ? Color.accentColor : .primary)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor.opacity(0.18) : .clear)).contentShape(Rectangle())
        }
    }
}
/// The system's color panel, for the words that are selected.
@MainActor private final class InkPanel: NSObject {
    static let shared = InkPanel()
    private var pick: ((String) -> Void)?
    func open(_ color: String, _ pick: @escaping (String) -> Void) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = false
        panel.color = RichText.color(color)
        self.pick = pick
        panel.setTarget(self)
        panel.setAction(#selector(picked(_:)))
        panel.orderFront(nil)
    }
    func close() {
        guard pick != nil else { return }
        pick = nil
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.setAction(nil)
        NSColorPanel.shared.close()
    }
    @objc private func picked(_ panel: NSColorPanel) { pick?(Color(nsColor: panel.color).hex) }
}

/// Swap and remove, the same for photos and texts.
private struct PlaceSection: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    let id: UUID
    var body: some View {
        let items = document.collage.items, i = items.firstIndex { $0.id == id } ?? 0
        Section {
            HStack {
                Text("Swap")
                Button("Previous") { model.swap(by: -1, in: $document) }.disabled(i == 0).help("Trade places with the one before")
                Button("Next") { model.swap(by: 1, in: $document) }.disabled(i >= items.count - 1).help("Trade places with the one after")
                Spacer(minLength: 0)
                Button("Remove", role: .destructive) { document.collage.items.removeAll { $0.id == id } }.help("Remove from the collage")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A background: transparent, or the color beside it. Both are always there, with a ring around the one in use.
private struct FillRow: View {
    @Binding var fill: String
    /// The color the well shows while the background is transparent.
    @State private var last = "#ffffff"

    var body: some View {
        LabeledContent("Background") {
            HStack(spacing: 10) {
                Button { InkPanel.shared.close(); fill = "" } label: {
                    swatch(on: fill.isEmpty) {
                        Canvas { g, size in
                            g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                            for x in 0..<Int(size.width / 5 + 1) { for y in 0..<Int(size.height / 5 + 1) where (x + y) % 2 == 1 {
                                g.fill(Path(CGRect(x: x * 5, y: y * 5, width: 5, height: 5)), with: .color(Color(white: 0.8)))
                            } }
                            g.stroke(Path { $0.move(to: CGPoint(x: 0, y: size.height)); $0.addLine(to: CGPoint(x: size.width, y: 0)) }, with: .color(.red), lineWidth: 1.5)
                        }
                    }
                }
                .accessibilityLabel("Transparent").accessibilityAddTraits(fill.isEmpty ? .isSelected : []).help("Transparent")
                Button {
                    // The color that is there is a choice too, without changing it in the panel.
                    let color = fill.isEmpty ? last : fill
                    fill = color
                    InkPanel.shared.open(color) { last = $0; fill = $0 }
                } label: { swatch(on: !fill.isEmpty) { Color(hex: fill.isEmpty ? last : fill) } }
                    .accessibilityLabel("Background color").accessibilityAddTraits(fill.isEmpty ? [] : .isSelected).help("Pick a color")
            }
            .buttonStyle(RingedPlainButtonStyle(cornerRadius: 8))
        }
        .onChange(of: fill, initial: true) { _, now in if !now.isEmpty { last = now } }
        .onDisappear { InkPanel.shared.close() }
    }
    private func swatch(on: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: 34, height: 18).clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.35), lineWidth: 1))
            .padding(3).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color.accentColor : .clear, lineWidth: 2)).contentShape(Rectangle())
    }
}

private struct TextPanel: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    let text: TextBlock

    @State private var rich = RichText(split: true, most: Limits.text)
    /// What a text without a border gets when it is given one.
    @State private var spare = Border()

    private func change(_ edit: (inout Border) -> Void) {
        guard var b = (document.collage[text.id]?.text ?? text).border else { return }
        edit(&b)
        bind(\.border).wrappedValue = b
    }
    private func length(_ name: String, _ value: Double, _ range: ClosedRange<Double>, step: Double, _ set: @escaping (Double) -> Void) -> some View {
        NumberBox(title: name, value: Binding(get: { value }, set: set), range: range, step: step, show: { "\(mm($0)) mm" }, read: { readMM($0) }, width: 60)
    }
    private func bind<V>(_ path: WritableKeyPath<TextBlock, V>) -> Binding<V> {
        Binding(get: { (document.collage[text.id]?.text ?? text)[keyPath: path] }, set: { v in
            model.endTyping(saveTo: $document)
            document.collage.update(text.id, text: { $0[keyPath: path] = v })
        })
    }
    private var note: String {
        guard document.collage.placed(model.page).contains(where: { $0.id == text.id && $0.text?.cut == true }) else {
            return text.fit == .cut ? "The text keeps its size. Lines that don’t fit are left out." : "Text that doesn’t fit its place is made smaller."
        }
        return text.fit == .cut ? "Some lines don’t fit and are left out." : "Even at the smallest size, some lines don’t fit and are left out."
    }

    var body: some View {
        Form {
            Section {
                WordsField(document: $document, model: model, id: text.id, title: "Text", parts: text.parts, background: text.fill.isEmpty ? document.collage.settings.color : text.fill, text: rich, tall: true)
                HStack {
                    KindPicker(text: rich)
                    Spacer(minLength: 0)
                    SizeBox(looks: rich.touched.map(\.look), sizes: TextBlock.sizes) { rich.edit($0) }
                }
                FontRows(looks: rich.touched.map(\.look)) { rich.edit($0) }
                StyleRow(text: rich, parts: rich.touched, align: { a in rich.edit { $0.align = a } }, turn: { rich.turn(to: $0) })
            } footer: {
                Text("Color, bold and italic are for the words you select, the rest for whole paragraphs.").font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Picker("If it doesn’t fit", selection: bind(\.fit)) {
                    Text("Shrink").tag(TextFit.shrink)
                    Text("Cut off").tag(TextFit.cut)
                }
                .pickerStyle(.segmented)
                Text(note).font(.callout).foregroundStyle(.secondary)
            }
            Section {
                FillRow(fill: bind(\.fill))
                Picker("Border", selection: Binding(get: { text.border?.style }, set: { style in
                    if let b = text.border { spare = b }
                    var b = text.border ?? spare
                    if let style { b.style = style }
                    bind(\.border).wrappedValue = style == nil ? nil : b
                })) {
                    Text("None").tag(Border.Style?.none)
                    ForEach(Border.Style.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Border.Style?.some($0)) }
                }
                if let border = text.border {
                    LabeledContent("Width") { length("Width", border.width, Border.widths, step: 0.1) { v in change { $0.width = v } } }
                    ColorPicker("Color", selection: Binding(get: { Color(hex: border.color) }, set: { c in change { $0.color = c.hex } }), supportsOpacity: false)
                    Picker("Corners", selection: Binding(get: { border.corner }, set: { corner in change { $0.corner = corner } })) {
                        ForEach(Border.Corner.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    if border.corner != .square {
                        LabeledContent("Corner size") { length("Corner size", border.radius, Border.radii, step: 0.5) { v in change { $0.radius = v } } }
                    }
                }
            }
            PlaceSection(document: $document, model: model, id: text.id)
        }
        .popoverForm()
    }
}

/// The selected photo: its size and sharpness in print, crop, caption, still, swap and remove.
private struct PhotoPanel: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    let photo: Photo
    @State private var rich = RichText(split: false, most: Limits.caption)

    /// The look of all captions, or of this one.
    private func edit(_ change: (inout TextLook) -> Void) {
        model.endTyping(saveTo: $document)
        if photo.caption.look == nil { change(&document.collage.settings.captions) } else { document.collage.update(photo.id, photo: { p in if var l = p.caption.look { change(&l); p.caption.look = l } }) }
    }

    var body: some View {
        let drawing = PhotoReader.kind(of: photo.data) == .svg
        Form {
            Section {
                LabeledContent("Original", value: drawing ? "SVG, sharp at any size" : "\(photo.width) × \(photo.height) px")
                if !drawing, let dpi { LabeledContent("Printed at", value: "\(dpi) dpi") }
                LabeledContent("Crop") {
                    Button("Crop…") { model.startCrop(photo) }.help("Or double-click the photo, or press Return on it")
                }
            }
            if photo.frames > 1 {
                Section {
                    LabeledContent("Still") {
                        HStack(spacing: 6) {
                            NumberBox(title: "Still", value: Binding(get: { Double(photo.frame + 1) }, set: { v in
                                model.play(nil)
                                document.collage.update(photo.id, photo: { $0.frame = Int(v.rounded()) - 1 })
                            }), range: 1...Double(photo.frames), step: 1, show: { String(Int($0.rounded())) }, read: { Double($0.filter(\.isNumber)) }, width: 44)
                            Text("of \(photo.frames)").foregroundStyle(.secondary)
                            Button(model.playing == photo.id ? "Stop" : "Play") { model.play(model.playing == photo.id ? nil : photo) }
                        }
                    }
                    Text("The still prints. The HTML export moves.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                let shared = document.collage.settings.captions, look = photo.caption.look ?? shared
                WordsField(document: $document, model: model, id: photo.id, title: "Caption", parts: [TextPart(look: look, runs: photo.caption.runs)], background: look.fill.isEmpty ? document.collage.settings.color : look.fill, text: rich)
                let part = TextPart(look: look, runs: rich.touched.first?.runs ?? photo.caption.runs)
                StyleRow(text: rich, parts: [part], align: { a in edit { $0.align = a } }, turn: { to in edit { $0 = part.turned(to: to) } })
                if photo.caption.look == nil { Text("Alignment and direction are for all captions.").font(.callout).foregroundStyle(.secondary) }
                if !(rich.touched.first?.runs ?? photo.caption.runs).isEmpty || !photo.caption.isEmpty {
                    DisclosureGroup("Caption style", isExpanded: $model.captionStyle) {
                        Toggle("Different style for this caption", isOn: Binding(get: { photo.caption.look != nil }, set: { on in
                            model.endTyping(saveTo: $document)
                            document.collage.update(photo.id, photo: { $0.caption.look = on ? shared : nil })
                        }))
                        FontRows(looks: [look], change: edit)
                        LabeledContent("Size") { SizeBox(looks: [look], sizes: TextBlock.captionSizes, change: edit) }
                        ColorPicker("Color", selection: Binding(get: { Color(hex: look.color) }, set: { c in edit { $0.color = c.hex } }), supportsOpacity: false)
                        FillRow(fill: Binding(get: { look.fill }, set: { v in edit { $0.fill = v } }))
                        Text(photo.caption.look == nil ? "All captions look like this." : "Only this caption looks like this.").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            PlaceSection(document: $document, model: model, id: photo.id)
        }
        .popoverForm()
    }

    /// Pixels per inch where it is drawn, crop included.
    private var dpi: Int? {
        document.collage.placed(model.page).first { $0.id == photo.id }.map { Int((Double(photo.width) / $0.frame.w * 25.4).rounded()) }
    }
}

/// All the photos and texts, in order. Click one to go to its page.
struct PhotoList: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    var add: () -> Void

    var body: some View {
        let c = document.collage
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos and texts").font(.headline).accessibilityAddTraits(.isHeader)
            if c.items.isEmpty { Text("No photos yet.").foregroundStyle(.secondary) } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 6)], spacing: 6) {
                        ForEach(Array(c.items.enumerated()), id: \.element.id) { i, p in thumb(i, p) }
                    }
                    .padding(2)
                }
                .frame(height: min(330, Double((c.items.count + 3) / 4) * 72 + 6))
            }
            Divider().padding(.vertical, 2)
            HStack {
                Button("Add Photos…") { model.showList = false; add() }.buttonStyle(.link)
                Spacer()
                Button("Shuffle") { document.collage.shufflePhotos() }.buttonStyle(.link).disabled(c.photos.count < 2)
                Spacer()
                Button("Remove All") { model.cropping = nil; document.collage.items = [] }.buttonStyle(.link).disabled(c.items.isEmpty)
            }
        }
        .padding(12).frame(width: 310)
    }

    private func thumb(_ i: Int, _ p: Item) -> some View {
        Button {
            model.endCrop(saveTo: $document)
            model.page = document.collage.page(of: i)
            model.selection = p.id
            model.showList = false
        } label: {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { ItemThumb(item: p, image: model.thumbs[p.id]) }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay { if model.selection == p.id { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2.5) } }
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6))
        .help(p.name)
        .accessibilityLabel("\(document.collage.label(p)), page \(document.collage.page(of: i) + 1)")
        .contextMenu { Button("Remove") { document.collage.items.removeAll { $0.id == p.id } } }
    }
}

/// The bar's icons, drawn like Repeat & Crop's (18 × 18, 1.4 stroke).
struct BarIcon: View {
    let item: BarItem

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 18, y: size.width / 18)
            let style = StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            let ink = GraphicsContext.Shading.foreground
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
            }
            switch item {
            case .sheet:
                var p = Path()
                p.move(to: CGPoint(x: 4, y: 1.75)); p.addLine(to: CGPoint(x: 11, y: 1.75)); p.addLine(to: CGPoint(x: 14, y: 4.75))
                p.addLine(to: CGPoint(x: 14, y: 16.25)); p.addLine(to: CGPoint(x: 4, y: 16.25)); p.closeSubpath()
                p.move(to: CGPoint(x: 11, y: 1.75)); p.addLine(to: CGPoint(x: 11, y: 4.75)); p.addLine(to: CGPoint(x: 14, y: 4.75))
                ctx.stroke(p, with: ink, style: style)
            case .layout:
                for r in [rect(2.5, 2.5, 5.5, 8, 1), rect(2.5, 13, 5.5, 2.5, 1), rect(10.5, 2.5, 5, 3.5, 1), rect(10.5, 8.5, 5, 7, 1)] {
                    ctx.stroke(r, with: ink, style: style)
                }
            case .page:
                ctx.stroke(rect(4, 1.75, 10, 14.5, 1), with: ink, style: style)
                ctx.stroke(rect(6.5, 5, 5, 4.5, 0.5), with: ink, style: style)
                var p = Path()
                p.move(to: CGPoint(x: 6.5, y: 12.5)); p.addLine(to: CGPoint(x: 11.5, y: 12.5))
                ctx.stroke(p, with: ink, style: style)
            case .spacing:
                ctx.stroke(rect(5, 5, 8, 8, 1), with: ink, style: style)
                ctx.stroke(rect(2, 2, 14, 14, 2), with: ink, style: StrokeStyle(lineWidth: 1.4, dash: [2, 2]))
            case .photo:
                break // its pill shows a thumbnail
            }
        }
        .accessibilityHidden(true)
    }
}

/// Bottom right: the page turner (with more than one page) and the zoom as a percentage of
/// real size, with a menu.
struct ZoomControl: View {
    @Bindable var model: WindowModel
    let pages: Int
    var turn: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            if pages > 1 {
                Button { turn(-1) } label: { Image(systemName: "chevron.left").frame(width: 24, height: 28) }
                    .disabled(model.page == 0).accessibilityLabel("Previous page")
                Text("\(model.page + 1) / \(pages)").monospacedDigit().foregroundStyle(.primary.opacity(0.85))
                    .accessibilityLabel("Page \(model.page + 1) of \(pages)")
                Button { turn(1) } label: { Image(systemName: "chevron.right").frame(width: 24, height: 28) }
                    .disabled(model.page >= pages - 1).accessibilityLabel("Next page")
                Divider().frame(height: 18).padding(.horizontal, 4)
            }
            Menu {
                Button("Zoom In") { model.setZoom(model.zoom * 1.25) }
                Button("Zoom Out") { model.setZoom(model.zoom / 1.25) }
                Button("Zoom to Fit") { model.setZoom(1) }
                Divider()
                Button("Actual Size") { model.setZoomPercent(100) }
                Button("200%") { model.setZoomPercent(200) }
            } label: { Text("\(model.zoomPercent)%").monospacedDigit() }
                .menuStyle(.button).buttonStyle(.borderless).fixedSize()
                .accessibilityLabel("Zoom").accessibilityValue("\(model.zoomPercent) percent")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 13))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.floatingSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .floatingBorder(14)
        .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}
