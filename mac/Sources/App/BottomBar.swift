// The floating bar, as in Repeat & Crop: pills that show an icon and the current value and
// open a panel, a pager, and the selected photo's capsule. While cropping, the crop tools.

import SwiftUI

enum BarItem: String, CaseIterable, Identifiable {
    case photos, layout, paper
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String { self == .photos ? "photo.on.rectangle" : self == .layout ? "rectangle.3.group" : "doc" }
    var key: Character { self == .photos ? "1" : self == .layout ? "2" : "3" }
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

struct BottomBar: View {
    @Binding var document: CollageDocument
    @Bindable var model: WindowModel
    var add: () -> Void

    private var s: Settings { (model.live ?? document.collage).settings }
    private var count: Int { document.collage.photos.count }

    var body: some View {
        HStack(spacing: 10) {
            if model.cropping != nil { crop.capsule() } else {
                HStack(spacing: 2) { ForEach(BarItem.allCases) { pill($0) } }.capsule()
                if document.collage.pageCount > 1 { pager.capsule() }
                if model.selection != nil { photo.capsule() }
            }
        }
        .disabled(model.busy != nil)
        .fixedSize()
    }

    private func value(_ item: BarItem) -> String {
        switch item {
        case .photos: count == 0 ? "Add photos" : count == 1 ? "1 photo" : "\(count) photos"
        case .layout: "\(s.mode == .masonry ? "Masonry" : "Justified"), \(s.perPage) per page"
        case .paper: "\(Paper.of(s)?.name ?? "\(mm(s.width)) × \(mm(s.height)) mm") \(s.landscape ? "landscape" : "portrait")"
        }
    }
    private func mm(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }

    private func pill(_ item: BarItem) -> some View {
        let isOpen = Binding(get: { model.open == item }, set: { model.open = $0 ? item : (model.open == item ? nil : model.open) })
        return Button {
            if item == .photos && count == 0 { add() } else { model.open = item }
        } label: {
            Label(value(item), systemImage: item.icon).font(.system(size: 13, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOpen.wrappedValue ? Color.brand : .primary)
        .background(isOpen.wrappedValue ? Color.brand.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .help(item.title)
        .accessibilityLabel(item.title).accessibilityValue(value(item))
        .popover(isPresented: isOpen, arrowEdge: .top) { panel(item).tint(.brand) }
    }

    @ViewBuilder private func panel(_ item: BarItem) -> some View {
        switch item {
        case .photos: PhotosPanel(document: $document, model: model, add: add)
        case .layout: layoutPanel
        case .paper: PaperPanel(document: $document, model: model)
        }
    }

    private var layoutPanel: some View {
        let c = document.collage
        return Form {
            Picker("Style", selection: $document.collage.settings.mode) {
                Text("Masonry").tag(LayoutMode.masonry)
                Text("Justified").tag(LayoutMode.justified)
            }
            .pickerStyle(.segmented).labelsHidden()
            LabeledContent("Photos per page") {
                TextField("Photos per page", value: Binding(get: { c.settings.perPage }, set: { document.collage.settings.perPage = min(100, max(1, $0)) }), format: .number)
                    .labelsHidden().frame(width: 52).multilineTextAlignment(.trailing)
                Stepper("Photos per page", value: $document.collage.settings.perPage, in: 1...100).labelsHidden()
            }
            Picker(c.settings.mode == .masonry ? "Columns" : "Rows", selection: $document.collage.settings.strips) {
                Text("Automatic").tag(0)
                ForEach(1...10, id: \.self) { Text(String($0)).tag($0) }
            }
            HStack {
                Button("Shuffle") { document.collage.photos.shuffle() }.disabled(count < 2)
                Button("Reset Borders") { document.collage.dividers[c.key(model.page)] = nil }.disabled(c.dividers[c.key(model.page)] == nil)
            }
        }
        .formStyle(.grouped).scrollDisabled(true).frame(width: 300).fixedSize(horizontal: false, vertical: true)
    }

    private var pager: some View {
        HStack(spacing: 4) {
            step("Previous Page", "chevron.left", -1).disabled(model.page == 0)
            Text("\(model.page + 1) / \(document.collage.pageCount)").monospacedDigit().frame(minWidth: 44)
                .accessibilityLabel("Page \(model.page + 1) of \(document.collage.pageCount)")
            step("Next Page", "chevron.right", 1).disabled(model.page >= document.collage.pageCount - 1)
        }
    }
    private func step(_ name: String, _ icon: String, _ by: Int) -> some View {
        Button(name, systemImage: icon) { model.selection = nil; model.page += by }
            .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 30, height: 34).contentShape(Rectangle()).help(name)
    }

    private var photo: some View {
        HStack(spacing: 4) {
            Button("Crop", systemImage: "crop") {
                guard let p = document.collage.photos.first(where: { $0.id == model.selection }) else { return }
                model.draft = p.crop
                model.cropping = p.id
            }
            Button("Remove", systemImage: "trash") { document.collage.photos.removeAll { $0.id == model.selection } }
        }
        .buttonStyle(BarButton())
    }

    private var crop: some View {
        HStack(spacing: 6) {
            Slider(value: Binding(get: { model.draft.zoom }, set: { zoom($0) }), in: 1...4).frame(width: 150).accessibilityLabel("Zoom")
            Text(model.draft.zoom, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 44)
            Button("Reset") { model.draft = Crop() }.buttonStyle(BarButton())
            Button("Cancel") { model.cropping = nil }.buttonStyle(BarButton()).keyboardShortcut(.cancelAction)
            Button("Done") { model.endCrop(saveTo: $document) }.buttonStyle(.borderedProminent).tint(.brand).keyboardShortcut(.defaultAction)
        }
        .padding(.leading, 8).frame(height: 34)
    }
    private func zoom(_ z: Double) {
        let c = document.collage, on = c.photos(on: model.page)
        guard let i = on.firstIndex(where: { $0.id == model.cropping }) else { return }
        let b = c.layout(model.page).boxes[i - on.startIndex]
        model.draft = model.draft.zoomed(to: z, ratio: on[i].ratio, w: b.w, h: b.h)
    }
}

private struct BarButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 9).frame(height: 34).contentShape(Rectangle())
            .background(configuration.isPressed ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }
}

private extension View {
    func capsule() -> some View {
        padding(6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.1)) }
            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}

/// All the photos, in order. Click one to go to its page.
private struct PhotosPanel: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    var add: () -> Void
    var body: some View {
        let c = document.collage
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 6)], spacing: 6) {
                    ForEach(Array(c.photos.enumerated()), id: \.element.id) { i, p in
                        Button {
                            model.endCrop(saveTo: $document)
                            model.page = i / c.settings.perPage
                            model.selection = p.id
                        } label: {
                            Color.gray.opacity(0.2).aspectRatio(1, contentMode: .fit)
                                .overlay { if let im = model.thumbs[p.id] { Image(decorative: im, scale: 1).resizable().scaledToFill() } }
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay { if model.selection == p.id { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.brand, lineWidth: 3) } }
                        }
                        .buttonStyle(.plain)
                        .help(p.name)
                        .accessibilityLabel("Photo \(i + 1), \(p.name), page \(i / c.settings.perPage + 1)")
                        .contextMenu { Button("Remove") { document.collage.photos.removeAll { $0.id == p.id } } }
                    }
                }
                .padding(2)
            }
            .frame(height: min(330, Double((c.photos.count + 3) / 4) * 72 + 6))
            HStack {
                Button("Add Photos…", action: add)
                Spacer()
                Button("Remove All") { model.cropping = nil; document.collage.photos = [] }.disabled(c.photos.isEmpty)
            }
        }
        .padding(14).frame(width: 310)
    }
}

private struct PaperPanel: View {
    @Binding var document: CollageDocument
    var model: WindowModel
    @State private var custom = false

    var body: some View {
        let s = (model.live ?? document.collage).settings
        Form {
            Picker("Orientation", selection: $document.collage.settings.landscape) {
                Text("Portrait").tag(false)
                Text("Landscape").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            Picker("Size", selection: Binding(get: { custom ? nil : Paper.of(s) }, set: { p in
                custom = p == nil
                if let p { document.collage.settings.width = p.w; document.collage.settings.height = p.h }
            })) {
                ForEach(Paper.all) { Text($0.name).tag(Optional($0)) }
                Divider()
                Text("Custom size").tag(Paper?.none)
            }
            if custom || Paper.of(s) == nil {
                side("Width (mm)", \.width)
                side("Height (mm)", \.height)
            }
            slider("Spacing", \.gap, Settings.gaps)
            slider("Margins", \.margin, Settings.margins)
            ColorPicker("Paper color", selection: Binding(get: { Color(cgColor: Renderer.color(s.color)) }, set: { new in
                if let c = NSColor(new).usingColorSpace(.sRGB) {
                    func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
                    document.collage.settings.color = String(format: "#%02x%02x%02x", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
                }
            }), supportsOpacity: false)
        }
        .formStyle(.grouped).scrollDisabled(true).frame(width: 320).fixedSize(horizontal: false, vertical: true)
    }

    private func side(_ name: String, _ path: WritableKeyPath<Settings, Double>) -> some View {
        TextField(name, value: Binding(get: { document.collage.settings[keyPath: path] }, set: {
            document.collage.settings[keyPath: path] = min(Settings.sides.upperBound, max(Settings.sides.lowerBound, $0))
        }), format: .number.precision(.fractionLength(0...1)))
    }

    /// Shows the page while it moves; one undo step when let go.
    private func slider(_ name: String, _ path: WritableKeyPath<Settings, Double>, _ range: ClosedRange<Double>) -> some View {
        let value = (model.live ?? document.collage).settings[keyPath: path]
        return LabeledContent(name) {
            Slider(value: Binding(get: { value }, set: { v in
                var c = model.live ?? document.collage
                c.settings[keyPath: path] = (v * 2).rounded() / 2
                model.live = c
            }), in: range) { editing in
                if !editing, let c = model.live { model.live = nil; if c != document.collage { document.collage = c } }
            }
            .frame(width: 120).accessibilityLabel(name)
            Text("\(value.formatted()) mm").monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
}
