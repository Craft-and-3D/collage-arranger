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
    @State private var window: NSWindow?

    private var collage: Collage { model.live ?? document.collage }
    private var name: String { fileURL?.deletingPathExtension().lastPathComponent ?? "Collage" }

    var body: some View {
        VStack(spacing: 0) {
            messages
            PageView(document: $document, model: model, add: { importing = true })
                .padding(.horizontal, 48).padding(.top, 28)
            Text(hint).font(.caption).foregroundStyle(.secondary).padding(.vertical, 10)
            BottomBar(document: $document, model: model, add: { importing = true })
                .padding(.bottom, 16)
        }
        .frame(minWidth: 620, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
        .background(WindowFinder(window: $window))
        .overlay {
            if dropping { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.brand, lineWidth: 4).padding(4).allowsHitTesting(false) }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $dropping) { providers in
            Task { await drop(providers) }
            return true
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { add(urls: urls) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Add Photos", systemImage: "photo.badge.plus") { importing = true }.help("Add photos (⇧⌘A)")
                Button("Print", systemImage: "printer") { printCollage() }.help("Print (⌘P)").disabled(!ready)
                Button("Export", systemImage: "square.and.arrow.up") { export() }.help("Export (⌘E)").disabled(!ready)
            }
        }
        .focusedSceneValue(\.windowActions, actions)
        .onAppear {
            model.messages = document.problems
            document.collage.photos.isEmpty ? () : model.loadThumbs(document.collage.photos)
        }
        .onChange(of: document.collage) { _, new in
            model.loadThumbs(new.photos)
            model.page = min(model.page, new.pageCount - 1)
            if let id = model.selection, !new.photos.contains(where: { $0.id == id }) { model.selection = nil; model.cropping = nil }
        }
    }

    private var ready: Bool { !document.collage.photos.isEmpty && model.busy == nil }
    private var hint: String {
        if let busy = model.busy { return busy }
        if collage.photos.isEmpty { return " " }
        return model.cropping != nil ? "Drag to move the photo · Scroll or pinch to zoom" : "Drag borders to resize · Double-click a photo to crop · Drag photos to swap"
    }

    @ViewBuilder private var messages: some View {
        if !model.messages.isEmpty {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) { ForEach(model.messages.prefix(6), id: \.self) { Text($0) }
                    if model.messages.count > 6 { Text("and \(model.messages.count - 6) more") }
                }
                Spacer()
                Button("Dismiss", systemImage: "xmark") { model.messages = [] }.labelStyle(.iconOnly).buttonStyle(.plain)
            }
            .padding(10)
            .background(.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            .padding([.horizontal, .top], 14)
        }
    }

    // MARK: Actions

    private var actions: WindowActions {
        let c = document.collage
        return WindowActions(
            hasPhotos: ready, hasSelection: model.selection != nil && model.busy == nil, isCropping: model.cropping != nil,
            hasMovedBorders: c.dividers[c.key(model.page)] != nil, canGoBack: model.page > 0, canGoForward: model.page < c.pageCount - 1,
            add: { importing = true }, export: export, print: printCollage,
            crop: { model.cropping == nil ? startCrop() : endCrop() },
            remove: {
                guard let id = model.selection else { return }
                model.cropping = nil
                document.collage.photos.removeAll { $0.id == id }
            },
            shuffle: { endCrop(); document.collage.photos.shuffle() },
            resetBorders: { document.collage.dividers[c.key(model.page)] = nil },
            swap: { by in
                guard let i = c.photos.firstIndex(where: { $0.id == model.selection }), c.photos.indices.contains(i + by) else { return }
                endCrop()
                document.collage.photos.swapAt(i, i + by)
                model.page = (i + by) / c.settings.perPage
            },
            turnPage: { endCrop(); model.selection = nil; model.page = min(max(0, model.page + $0), c.pageCount - 1) },
            show: { model.open = model.open == $0 ? nil : $0 })
    }

    private func startCrop() {
        guard let p = document.collage.photos.first(where: { $0.id == model.selection }) else { return }
        model.draft = p.crop
        model.cropping = p.id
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
        let have = document.collage.photos.count, bytes = document.collage.photos.reduce(0) { $0 + $1.data.count }
        model.run("Adding photos…") {
            var photos: [Photo] = [], problems: [String] = [], total = bytes
            for (job, name) in zip(jobs, names) {
                if have + photos.count >= Limits.photos { problems.append("A collage holds up to \(Limits.photos) photos. The rest were left out."); break }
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
            if !photos.isEmpty { document.collage.photos += photos }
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
    func endCrop(saveTo document: Binding<CollageDocument>) {
        guard let id = cropping else { return }
        cropping = nil
        if let i = document.wrappedValue.collage.photos.firstIndex(where: { $0.id == id }), document.wrappedValue.collage.photos[i].crop != draft {
            document.wrappedValue.collage.photos[i].crop = draft
        }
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

struct WindowFinder: NSViewRepresentable {
    @Binding var window: NSWindow?
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { window = v.window }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}
