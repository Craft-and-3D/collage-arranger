// A collage's window: the toolbar, the page, and the floating bar.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CollageWindow: View {
    @Binding var document: CollageDocument
    var fileURL: URL?
    @State private var model = WindowModel()
    @State private var dropping = false
    @State private var importing = false
    @State private var docStatus = DocumentStatus()

    private var name: String { fileURL?.deletingPathExtension().lastPathComponent ?? "Collage" }
    private var window: NSWindow? { docStatus.window }

    var body: some View {
        // Split into parts so the compiler type-checks each in reasonable time.
        canvas
            .frame(minWidth: 760, minHeight: 560)
            .toolbar { toolbar }
            .background(WindowReader { docStatus.attach($0) })
            .onDrop(of: [.fileURL, .image], isTargeted: $dropping) { providers in
                Task { await drop(providers) }
                return true
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { add(urls: urls) }
            }
            .focusedSceneValue(\.windowActions, actions)
            .onAppear {
                model.messages = document.problems
                model.loadThumbs(document.collage.photos)
                // COLLAGE_SELECT=2 selects an item at launch, COLLAGE_SHEET=2 shows a sheet, for screenshots.
                if let n = ProcessInfo.processInfo.environment["COLLAGE_SHEET"].flatMap(Int.init) { model.page = min(max(0, n - 1), document.collage.pageCount - 1) }
                if let n = ProcessInfo.processInfo.environment["COLLAGE_SELECT"].flatMap(Int.init), document.collage.items.indices.contains(n - 1) {
                    model.page = document.collage.page(of: n - 1)
                    model.selection = document.collage.items[n - 1].id
                }
            }
            .onChange(of: document.collage) { _, new in
                model.loadThumbs(new.photos)
                model.page = min(model.page, new.pageCount - 1)
                // Undo can take the layout away, and more photos can bring a sheet that uses it.
                if let t = model.turn, t >= new.settings.layouts.count || (0..<new.pageCount).contains(where: { $0 % new.settings.layouts.count == t && new.settings.own[$0] == nil }) { model.turn = nil }
                if let id = model.selection, new[id] == nil { model.selection = nil; model.cropping = nil }
            }
            .onChange(of: model.page) { model.turn = nil }
            .onChange(of: model.selection) { old, _ in
                model.play(nil)
                if old != nil { model.endTyping(saveTo: $document) }
            }
    }

    private var canvas: some View {
        ZStack(alignment: .bottom) {
            Color.canvas.ignoresSafeArea().accessibilityHidden(true)
            PageView(document: $document, model: model)
            if document.collage.items.isEmpty { emptyState.frame(maxWidth: .infinity, maxHeight: .infinity) }
            BottomBar(document: $document, model: model)
        }
        .overlay(alignment: .bottomTrailing) {
            if !document.collage.items.isEmpty {
                ZoomControl(model: model, sheets: document.collage.pageCount, turn: turn).padding(.trailing, 18).padding(.bottom, 18)
            }
        }
        .overlay(alignment: .topTrailing) { notifications }
        .overlay(alignment: .top) {
            if let busy = model.busy { note(busy) }
            else if model.cropping != nil { note("Drag to move the photo · Scroll or pinch to zoom") }
        }
        .overlay {
            if dropping { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 4).padding(4).allowsHitTesting(false) }
        }
    }

    private var ready: Bool { !document.collage.items.isEmpty && model.busy == nil }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .padding(.top, 14)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) { DocumentTitleView(status: docStatus).focusEffectDisabled() }
            .withoutGlass()
        ToolbarItem(placement: .navigation) {
            Button { model.showList.toggle() } label: {
                HStack(spacing: 6) {
                    HStack(spacing: -8) {
                        ForEach(document.collage.photos.prefix(3)) { p in
                            ArtworkThumb(image: model.thumbs[p.id], height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1))
                        }
                    }
                    let n = document.collage.photos.count, texts = document.collage.items.count - n
                    Text((n == 0 ? "No photos" : n == 1 ? "1 photo" : "\(n) photos") + (texts == 0 ? "" : texts == 1 ? ", 1 text" : ", \(texts) texts"))
                }
            }
            .buttonStyle(ToolbarTextButtonStyle())
            .toolTip("Photos and texts (⌥⌘L)")
            .popover(isPresented: $model.showList, arrowEdge: .bottom) {
                PhotoList(document: $document, model: model, add: { importing = true }).popoverSurface()
            }
            .focusEffectDisabled()
        }
        .withoutGlass()
        ToolbarItem(placement: .navigation) {
            icon("Add Photos", "plus", "Add photos (⇧⌘A)") { importing = true }.focusEffectDisabled()
        }
        .withoutGlass()
        ToolbarItem(placement: .navigation) {
            icon("Add Text", "textformat", "Add text to this sheet (⇧⌘T)", addText).disabled(model.busy != nil).focusEffectDisabled()
        }
        .withoutGlass()
        FlexibleToolbarSpace()
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 0) {
                icon("Undo", "arrow.uturn.backward", "Undo (⌘Z)") { docStatus.undo() }.disabled(!docStatus.canUndo)
                icon("Redo", "arrow.uturn.forward", "Redo (⇧⌘Z)") { docStatus.redo() }.disabled(!docStatus.canRedo)
                Rectangle().fill(Color.primary.opacity(0.2)).frame(width: 1, height: 18).padding(.horizontal, 8).accessibilityHidden(true)
                Button { printCollage() } label: { Label("Print", systemImage: "printer").labelStyle(.titleAndIcon) }
                    .buttonStyle(ToolbarTextButtonStyle()).toolTip("Print (⌘P)").disabled(!ready)
                Button { export() } label: { Label("Export", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon) }
                    .buttonStyle(ToolbarTextButtonStyle()).toolTip("Export as PDF, images or HTML (⌘E)").disabled(!ready)
            }
            .focusEffectDisabled()
        }
        .withoutGlass()
        ToolbarItem(placement: .primaryAction) {
            icon("Help", "questionmark.circle", "Help Docs Site (⌘?)") { NSWorkspace.shared.open(Links.help) }.focusEffectDisabled()
        }
        .withoutGlass()
    }

    private func icon(_ name: String, _ symbol: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(name, systemImage: symbol).labelStyle(.iconOnly) }
            .buttonStyle(ToolbarTextButtonStyle()).toolTip(tip)
    }

    // MARK: Notifications and empty state

    private var notifications: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(Array(model.messages.prefix(4).enumerated()), id: \.offset) { i, text in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text)
                        if i == 3, model.messages.count > 4 { Text("and \(model.messages.count - 4) more").font(.callout).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    Button { model.messages.remove(at: i) } label: { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }
                        .buttonStyle(.borderless).accessibilityLabel("Dismiss")
                }
                .padding(12).frame(width: 300)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .floatingBorder(12)
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                .accessibilityElement(children: .contain)
            }
        }
        .padding(16)
    }

    /// A small splash for a new collage, as in Repeat & Crop.
    private var emptyState: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 88, height: 88).accessibilityHidden(true)
                Text("Collage Arranger").font(.title.weight(.bold))
                Text("Drop in your photos. Print the collage.").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Divider().padding(.vertical, 20)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down.on.square").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("Drop photos here").font(.headline)
                }
                Text("JPEG, PNG, HEIC, WebP, GIF, SVG or TIFF").font(.callout).foregroundStyle(.secondary)
                Button("Choose Files…") { importing = true }.controlSize(.large).padding(.top, 6)
            }
        }
        .multilineTextAlignment(.center)
        .frame(width: 280)
        .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Actions

    private var actions: WindowActions {
        let c = document.collage
        return WindowActions(
            hasPhotos: ready, hasSelection: model.selection != nil && model.busy == nil, hasText: model.selection.flatMap { c[$0]?.text } != nil, isCropping: model.cropping != nil,
            hasMovedBorders: c.dividers[c.key(model.page)] != nil, canGoBack: model.page > 0, canGoForward: model.page < c.pageCount - 1,
            add: { importing = true }, addText: addText, export: export, print: printCollage,
            crop: { model.cropping == nil ? open() : endCrop() },
            remove: {
                guard let id = model.selection else { return }
                model.cropping = nil
                document.collage.items.removeAll { $0.id == id }
            },
            shuffle: { endCrop(); document.collage.shufflePhotos() },
            resetBorders: { document.collage.dividers[c.key(model.page)] = nil },
            swap: { model.swap(by: $0, in: $document) },
            turnPage: turn,
            show: { item in BarItem.endEditing { model.open = model.open == item ? nil : item } },
            toggleList: { model.showList.toggle() }, zoom: { model.setZoom($0 == 0 ? 1 : model.zoom * $0) },
            landscape: $document.collage.settings.landscape,
            step: { by in
                guard !c.items.isEmpty else { return }
                endCrop()
                let i = c.items.firstIndex { $0.id == model.selection }.map { min(c.items.count - 1, max(0, $0 + by)) } ?? 0
                model.page = c.page(of: i)
                model.selection = c.items[i].id
            },
            deselect: { endCrop(); model.selection = nil })
    }

    private func turn(_ by: Int) {
        endCrop()
        model.selection = nil
        model.page = min(max(0, model.page + by), document.collage.pageCount - 1)
    }
    /// Crops the chosen photo, or edits the chosen text.
    private func open() {
        guard let item = model.selection.flatMap({ document.collage[$0] }) else { return }
        if let p = item.photo { model.startCrop(p) } else { model.editText(item.id) }
    }
    private func addText() {
        endCrop()
        guard model.busy == nil else { return }
        guard document.collage.items.count < Limits.photos else { model.messages = ["A collage holds up to \(Limits.photos) photos and texts."]; return }
        // It looks like the chosen text, if one is.
        var t = model.selection.flatMap { document.collage[$0]?.text } ?? TextBlock()
        (t.id, t.text) = (UUID(), "")
        document.collage.insertText(t, page: model.page, after: model.selection)
        model.editText(t.id)
    }
    private func endCrop() { model.endCrop(saveTo: $document) }

    private func add(urls: [URL]) {
        read(urls.map { url in
            { let ok = url.startAccessingSecurityScopedResource()
              defer { if ok { url.stopAccessingSecurityScopedResource() } }
              guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Limits.photoBytes else { throw CollageError("is over 100 MB, or can’t be read") }
              return try PhotoReader.read(Data(contentsOf: url), name: url.lastPathComponent) }
        }, names: urls.map(\.lastPathComponent))
    }

    private func drop(_ providers: [NSItemProvider]) async {
        var urls: [URL] = [], blobs: [(String, Data)] = []
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let url = await p.fileURL() { urls.append(url) }
            else if let data = await p.imageData() { blobs.append((p.suggestedName ?? "Photo", data)) }
        }
        let all: [(String, @Sendable () throws -> Data)] = urls.map { url in (url.lastPathComponent, { try Data(contentsOf: url) }) } + blobs.map { b in (b.0, { b.1 }) }
        read(all.map { item in { try PhotoReader.read(item.1(), name: item.0) } }, names: all.map(\.0))
    }

    private func read(_ jobs: [@Sendable () throws -> Photo], names: [String]) {
        guard !jobs.isEmpty else { return }
        let have = document.collage.items.count, bytes = document.collage.photos.reduce(0) { $0 + $1.data.count }
        model.run("Adding photos…") {
            var photos: [Photo] = [], problems: [String] = [], total = bytes
            for (job, name) in zip(jobs, names) {
                if have + photos.count >= Limits.photos { problems.append("A collage holds up to \(Limits.photos) photos and texts. The rest were left out."); break }
                do {
                    let p = try autoreleasepool { try job() }
                    total += p.data.count
                    guard total <= Limits.totalBytes else { total -= p.data.count; throw CollageError("would take the collage over 1 GB") }
                    photos.append(p)
                } catch let e as CollageError { problems.append("“\(name)” \(e.message).") } catch { problems.append("“\(name)” can’t be opened.") }
            }
            return (photos, problems)
        } done: { photos, problems in
            model.messages = problems
            endCrop()
            if !photos.isEmpty { document.collage.items += photos.map(Item.photo) }
        }
    }

    private func export() {
        endCrop()
        guard ready else { return }
        Exporter.run(document.collage, name: name, window: window, model: model)
    }
    private func printCollage() {
        endCrop()
        guard ready else { return }
        let c = document.collage, title = name
        model.run("Preparing to print…") { try Renderer.pdf(c, title: title, dpi: 600) } done: { Exporter.print($0, collage: c, title: title, window: window) }
    }
}

extension WindowModel {
    /// Chooses a text and puts the cursor in its field.
    func editText(_ id: UUID) {
        selection = id
        open = .photo
        wantsCursor = true
        editText += 1
    }
    /// Ends the crop, and the typing.
    func endCrop(saveTo document: Binding<CollageDocument>) {
        endTyping(saveTo: document)
        guard let id = cropping else { return }
        cropping = nil
        if let p = document.wrappedValue.collage[id]?.photo, p.crop != draft { document.wrappedValue.collage.update(id, photo: { $0.crop = draft }) }
    }
}

private extension NSItemProvider {
    func fileURL() async -> URL? {
        await withCheckedContinuation { done in _ = loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url?.isFileURL == true ? url : nil) } }
    }
    func imageData() async -> Data? {
        await withCheckedContinuation { done in _ = loadDataRepresentation(for: .image) { data, _ in done.resume(returning: data) } }
    }
}
