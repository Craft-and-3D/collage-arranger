// Pictures opened from Finder (Open With, a drop on the app's icon, `open -a`): the files
// chosen together go into one window, an untouched empty one or a new one. Without this,
// DocumentGroup tries to open each file as a document of its own. Projects still open as documents.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class FilesToOpen {
    static let shared = FilesToOpen()
    /// Pictures no window has taken yet.
    private(set) var waiting: [URL] = []
    /// What opens as a document; everything else is added to a window, which says so if it can't use it.
    @ObservationIgnored var documentTypes: [UTType] = []

    func open(_ urls: [URL]) {
        for url in urls where isDocument(url) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSDocumentController.shared.presentError(error) }
            }
        }
        let pictures = urls.filter { !isDocument($0) }
        guard !pictures.isEmpty else { return }
        waiting += pictures
        // An empty window takes them as soon as it sees them; with none, a new one does.
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !waiting.isEmpty { NSDocumentController.shared.newDocument(nil) }
        }
    }

    func take() -> [URL] {
        defer { waiting = [] }
        return waiting
    }

    private func isDocument(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return documentTypes.contains { type.conforms(to: $0) }
    }
}

final class OpenFilesDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) { FilesToOpen.shared.open(urls) }
}

extension View {
    /// Hands this window the files opened from Finder while it is `empty` (a new project with nothing in it).
    func takesOpenedFiles(empty: Bool, add: @escaping ([URL]) -> Void) -> some View {
        onChange(of: FilesToOpen.shared.waiting, initial: true) {
            guard empty else { return }
            let urls = FilesToOpen.shared.take()
            // After this update: a window that is just appearing isn't ready to change its document.
            if !urls.isEmpty { DispatchQueue.main.async { add(urls) } }
        }
    }
}

extension Scene {
    /// Opens only when asked for. Otherwise macOS can show a `Window` at launch beside the first project.
    func notAtLaunch() -> some Scene {
        if #available(macOS 15, *) { return defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled) } else { return self }
    }
}
