// The floating bar, as in Repeat & Crop: pills that show an icon and the current value (the
// name is in the tooltip) and open one shared panel, which can be moved by its header. The
// selected photo sits in a capsule of its own. While cropping, the bar holds the crop tools.

import AppKit
import SwiftUI

enum BarItem: String, CaseIterable, Identifiable {
    case sheet, layout, spacing
    /// The selected photo's or text's capsule.
    case photo
    var id: String { rawValue }

    /// The settings pills, in order.
    static let settings: [BarItem] = [.sheet, .layout, .spacing]

    var title: String {
        switch self {
        case .sheet: "Sheet"
        case .layout: "Layout"
        case .spacing: "Spacing"
        case .photo: "This photo"
        }
    }
    var width: CGFloat { self == .sheet ? 270 : self == .photo ? 300 : 320 }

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let edgeInset: CGFloat = 18
    private static let barPadding: CGFloat = 6
    private static let caret = CGSize(width: 18, height: 8)
    private static let caretGap: CGFloat = 4
    private static let margin: CGFloat = 8

    private var s: Settings { (model.live ?? document.collage).settings }
    private var selected: Item? { model.selection.flatMap { document.collage[$0] } }
    private func title(_ item: BarItem) -> String { item == .photo && selected?.text != nil ? "This text" : item.title }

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
                    Color.clear.onChange(of: proxy.size, initial: true) { mover.geometry.canvas = proxy.size }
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
                if let p = selected {
                    button(.photo, value: p.name) {
                        if p.photo == nil { Image(systemName: "textformat") } else { ArtworkThumb(image: model.thumbs[p.id], height: 14) }
                    }
                        .barCapsule(padding: Self.barPadding, accent: true)
                        .accessibilityElement(children: .contain).accessibilityLabel("Selection")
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
        case .layout: { l in
            let turns = s.own[model.page] != nil ? "This sheet: " : s.layouts.count > 1 ? "\(LayoutPanel.letters[model.page % s.layouts.count]): " : ""
            return turns + l.name + (l.mode == .places ? "" : " · \(l.perPage) per sheet")
        }(s.layout(model.page))
        case .spacing: "Gap \(s.gap > 0 ? "\(mm(s.gap)) mm" : "off"), margin \(s.margin > 0 ? "\(mm(s.margin)) mm" : "off")"
        case .photo: ""
        }
    }

    private func setOpen(_ item: BarItem?) {
        guard item != model.open else { return }
        BarItem.endEditing { model.open = item }
    }

    private func button<Icon: View>(_ item: BarItem, value: String, @ViewBuilder icon: @escaping () -> Icon) -> some View {
        // A click on the open panel's button keeps it open; Escape, a click on the canvas or
        // the menu command close it.
        BarPill(label: title(item), value: value, isOpen: model.open == item, action: { setOpen(item) }, icon: icon)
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
            panelBody(item)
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

    private func panelBody(_ item: BarItem) -> some View {
        VStack(spacing: 0) {
            PanelHeader(key: item.rawValue, title: title(item), mover: mover)
            content(item).frame(width: item.width)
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

    @ViewBuilder private func content(_ item: BarItem) -> some View {
        switch item {
        case .sheet: SheetPanel(document: $document)
        case .layout: LayoutPanel(document: $document, model: model)
        case .spacing: SpacingPanel(document: $document, model: model)
        case .photo:
            if let p = selected?.photo { PhotoPanel(document: $document, model: model, photo: p).id(p.id) }
            else if let t = selected?.text { TextPanel(document: $document, model: model, text: t).id(t.id) }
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

/// The layouts that take turns, this sheet's own, and what the chosen one does.
private struct LayoutPanel: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    static let letters = Array("ABCDEFGHIJKL").map(String.init)

    private var s: Settings { document.collage.settings }
    private var own: Bool { model.turn == nil && s.own[model.page] != nil }
    private var at: Int { min(model.turn ?? model.page % s.layouts.count, s.layouts.count - 1) }
    private var layout: Binding<SheetLayout> {
        Binding(get: { own ? s.own[model.page]! : s.layouts[at] },
                set: { l in if l != layout.wrappedValue { document.collage.settings.setLayout(l, turn: at, own: own ? model.page : nil) } })
    }

    private var note: String {
        if own { return "Sheet \(model.page + 1) has a layout of its own." }
        if model.turn != nil { return "No sheet uses layout \(Self.letters[at]) yet." }
        if s.layouts.count > 1 { return "Sheets take turns: \(Self.letters.prefix(s.layouts.count).joined(separator: ", ")), then again. This is \(Self.letters[at])." }
        return "Every sheet uses this layout. Add another and sheets take turns."
    }

    var body: some View {
        let c = document.collage, l = layout.wrappedValue
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        Text("Layouts")
                        Spacer(minLength: 4)
                        ForEach(s.layouts.indices, id: \.self) { i in chip(i) }
                        if s.layouts.count < Limits.layouts {
                            Button(action: add) { Image(systemName: "plus").frame(width: 22, height: 22) }
                                .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6)).help("Add a layout, so sheets take turns").accessibilityLabel("Add a layout, so sheets take turns")
                        }
                    }
                    Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Different layout on this sheet", isOn: Binding(get: { own }, set: { on in
                    let now = layout.wrappedValue
                    model.turn = nil
                    document.collage.settings.own[model.page] = on ? now : nil
                }))
            }
            Section {
                VStack(spacing: 6) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(LayoutMode.flows, id: \.self) { mode in
                            pick(SheetLayout(mode: mode, perPage: l.mode == .places ? 9 : l.perPage, strips: l.mode == .places ? 0 : l.strips), now: l, title: mode == .lanes ? "Whole" : SheetLayout(mode: mode).name)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                        ForEach(Arrangement.all) { a in pick(SheetLayout(mode: .places, places: a.id), now: l) }
                    }
                }
                if l.mode == .places {
                    LabeledContent("Places", value: "\(l.name), \(l.capacity)")
                } else {
                    LabeledContent("Photos per sheet") {
                        NumberBox(title: "Photos per sheet", value: Binding(get: { Double(layout.wrappedValue.perPage) }, set: { layout.wrappedValue.perPage = Int($0.rounded()) }),
                                  range: 1...100, step: 1, show: { String(Int($0.rounded())) }, read: { Double($0.filter(\.isNumber)) }, width: 52)
                    }
                    Picker(l.mode == .justified ? "Rows" : "Columns", selection: layout.strips) {
                        Text("Automatic").tag(0)
                        ForEach(1...10, id: \.self) { Text(String($0)).tag($0) }
                    }
                }
                if s.layouts.count > 1, !own {
                    Button("Remove This Layout", role: .destructive) {
                        let i = at
                        model.turn = nil
                        document.collage.settings.layouts.remove(at: i)
                    }
                }
            }
            Section {
                HStack {
                    Button("Shuffle") { document.collage.shufflePhotos() }.disabled(c.photos.count < 2)
                    Spacer()
                    Button("Reset Borders") { document.collage.dividers[c.key(model.page)] = nil }
                        .disabled(c.dividers[c.key(model.page)] == nil)
                        .help("Put this sheet's borders back where the layout had them")
                }
            }
        }
        .popoverForm()
    }

    /// Shows a turn's layout, on the first sheet that uses it.
    private func show(_ i: Int) {
        let c = document.collage
        if let n = (0..<c.pageCount).first(where: { $0 % c.settings.layouts.count == i && c.settings.own[$0] == nil }) {
            if model.page % c.settings.layouts.count != i || c.settings.own[model.page] != nil { model.page = n }
            model.turn = nil
        } else { model.turn = i }
    }
    private func add() {
        let now = layout.wrappedValue
        document.collage.settings.layouts.append(now)
        show(document.collage.settings.layouts.count - 1)
    }

    private func chip(_ i: Int) -> some View {
        let on = !own && i == at
        return Button { show(i) } label: {
            Text(Self.letters[i]).font(.system(size: 12, weight: .semibold)).frame(width: 22, height: 22)
                .foregroundStyle(on ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.primary))
                .background(on ? Color.accentColor : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6))
        .help(s.layouts[i].name)
        .accessibilityLabel("Layout \(Self.letters[i]), \(s.layouts[i].name)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func pick(_ l: SheetLayout, now: SheetLayout, title: String? = nil) -> some View {
        let on = l.mode == now.mode && l.places == now.places
        return Button { if !on { layout.wrappedValue = l } } label: {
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

/// A small drawing of a layout, made by the layout itself.
private struct LayoutIcon: View {
    let layout: SheetLayout
    var body: some View {
        Canvas { ctx, size in
            let s = Settings(width: size.width, height: size.height, gap: 2, margin: 0)
            let sample = [0.9, 1.6, 1.1, 0.8, 1.4, 1.2], l = SheetLayout(mode: layout.mode, strips: layout.mode == .justified ? 2 : layout.mode == .places ? 0 : 3, places: layout.places)
            for b in LayoutEngine.plan(s, l, ratios: Array((sample + sample).prefix(layout.arrangement?.cells.count ?? 6))).boxes {
                ctx.fill(Path(roundedRect: CGRect(x: b.x, y: b.y, width: b.w, height: b.h), cornerRadius: 1), with: .foreground)
            }
        }
        .accessibilityHidden(true)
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

/// A field whose words show on the sheet while they are typed, and go in the document when the typing pauses.
private struct WordsField: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    let id: UUID
    let title: String
    let words: String
    var tall = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if tall {
                TextEditor(text: $draft).font(.system(size: 13)).frame(height: 72).scrollContentBackground(.hidden).padding(4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6)).floatingBorder(6)
            } else {
                TextField(title, text: $draft, prompt: Text("None"), axis: .vertical).lineLimit(1...4)
            }
        }
        .focused($focused)
        .accessibilityLabel(title)
        .onAppear { draft = words }
        .onChange(of: words) { _, now in if model.typing?.id != id { draft = now } }
        .onChange(of: draft) { _, now in if now != words || model.typing?.id == id { model.type(now, into: id) } }
        .onChange(of: focused) { _, on in if !on { model.endTyping(saveTo: $document) } }
        .task(id: draft) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { model.endTyping(saveTo: $document) }
        }
        .onDisappear { model.endTyping(saveTo: $document) }
        .onChange(of: model.editText, initial: true) { old, now in
            // Only a text asks for the cursor.
            if tall, now > 0, model.wantsCursor { model.wantsCursor = false; DispatchQueue.main.async { focused = true } }
        }
    }
}

private struct FontPicker: View {
    let title: String
    @Binding var font: TextFont
    var body: some View {
        Picker(title, selection: $font) {
            Text("Sans (Heebo)").tag(TextFont.sans)
            Text("Serif (Frank Ruhl)").tag(TextFont.serif)
            Text("Handwritten (Amatic)").tag(TextFont.hand)
        }
    }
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

private struct TextPanel: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    let text: TextBlock

    private func bind<V>(_ path: WritableKeyPath<TextBlock, V>) -> Binding<V> {
        Binding(get: { (document.collage[text.id]?.text ?? text)[keyPath: path] }, set: { v in document.collage.update(text.id, text: { $0[keyPath: path] = v }) })
    }

    var body: some View {
        Form {
            Section {
                WordsField(document: $document, model: model, id: text.id, title: "Text", words: text.text, tall: true)
                    .help("Text that doesn’t fit its place is made smaller.")
                FontPicker(title: "Font", font: bind(\.font))
                LabeledContent("Size") {
                    Toggle("Bold", isOn: bind(\.bold)).toggleStyle(.checkbox).padding(.trailing, 6)
                    NumberBox(title: "Size", value: bind(\.size), range: TextBlock.sizes, step: 1, show: { "\(mm($0)) pt" }, read: { readMM($0) }, width: 60)
                }
                Picker("Align", selection: bind(\.align)) {
                    Image(systemName: "text.alignleft").accessibilityLabel("Left").tag(TextAlign.left)
                    Image(systemName: "text.aligncenter").accessibilityLabel("Center").tag(TextAlign.center)
                    Image(systemName: "text.alignright").accessibilityLabel("Right").tag(TextAlign.right)
                }
                .pickerStyle(.segmented)
                ColorPicker("Color", selection: Binding(get: { Color(hex: text.color) }, set: { bind(\.color).wrappedValue = $0.hex }), supportsOpacity: false)
                LabeledContent("Background") {
                    if !text.fill.isEmpty {
                        ColorPicker("Background color", selection: Binding(get: { Color(hex: text.fill) }, set: { bind(\.fill).wrappedValue = $0.hex }), supportsOpacity: false).labelsHidden()
                    }
                    Toggle("Background", isOn: Binding(get: { !text.fill.isEmpty }, set: { bind(\.fill).wrappedValue = $0 ? "#f2efe8" : "" })).labelsHidden()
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
    var model: WindowModel
    let photo: Photo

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
                WordsField(document: $document, model: model, id: photo.id, title: "Caption", words: photo.caption)
                if !photo.caption.isEmpty {
                    FontPicker(title: "Caption font", font: $document.collage.settings.captions.font)
                    LabeledContent("Caption size") {
                        NumberBox(title: "Caption size", value: $document.collage.settings.captions.size, range: TextBlock.captionSizes, step: 1, show: { "\(mm($0)) pt" }, read: { readMM($0) }, width: 60)
                    }
                    ColorPicker("Caption color", selection: Binding(get: { Color(hex: document.collage.settings.captions.color) }, set: { document.collage.settings.captions.color = $0.hex }), supportsOpacity: false)
                    Text("All captions look the same.").font(.callout).foregroundStyle(.secondary)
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

/// All the photos and texts, in order. Click one to go to its sheet.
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
        .accessibilityLabel("\(document.collage.label(p)), sheet \(document.collage.page(of: i) + 1)")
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

/// Bottom right: the sheet pager (with more than one sheet) and the zoom as a percentage of
/// real size, with a menu.
struct ZoomControl: View {
    @Bindable var model: WindowModel
    let sheets: Int
    var turn: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            if sheets > 1 {
                Button { turn(-1) } label: { Image(systemName: "chevron.left").frame(width: 24, height: 28) }
                    .disabled(model.page == 0).accessibilityLabel("Previous sheet")
                Text("\(model.page + 1) / \(sheets)").monospacedDigit().foregroundStyle(.primary.opacity(0.85))
                    .accessibilityLabel("Sheet \(model.page + 1) of \(sheets)")
                Button { turn(1) } label: { Image(systemName: "chevron.right").frame(width: 24, height: 28) }
                    .disabled(model.page >= sheets - 1).accessibilityLabel("Next sheet")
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
