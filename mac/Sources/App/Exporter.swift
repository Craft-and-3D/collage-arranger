// Export (a save panel with a format choice), handing the PDF to Illustrator or Affinity, and printing.

import AppKit
import PDFKit
import SwiftUI

@MainActor @Observable
final class ExportOptions {
    var format = OutputFormat(rawValue: UserDefaults.standard.string(forKey: "exportFormat") ?? "") ?? .pdf { didSet { changed?() } }
    /// 0 = the original photos (PDF only).
    var dpi = UserDefaults.standard.integer(forKey: "exportDPI")
    @ObservationIgnored var changed: (() -> Void)?
}

private struct ExportAccessory: View {
    @Bindable var options: ExportOptions
    var body: some View {
        Form {
            Picker("Format", selection: $options.format) { ForEach(OutputFormat.allCases) { Text($0.title).tag($0) } }
            Picker("Quality", selection: Binding(get: { options.dpi == 0 && !options.format.isPDF ? 300 : options.dpi }, set: { options.dpi = $0 })) {
                if options.format.isPDF { Text("Original photos").tag(0) }
                Text("Print, 300 dpi").tag(300)
                Text("Smaller, 200 dpi").tag(200)
                Text("Smallest, 150 dpi").tag(150)
            }
            Text(options.format.note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(width: 440, height: 150, alignment: .top)
    }
}

@MainActor
enum Exporter {
    static func run(_ c: Collage, name: String, window: NSWindow?, model: WindowModel) {
        let options = ExportOptions(), panel = NSSavePanel()
        panel.title = "Export"
        panel.prompt = "Export"
        panel.nameFieldStringValue = name
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [options.format.type]
        options.changed = { [weak panel, weak options] in
            guard let panel, let options else { return }
            panel.allowedContentTypes = [options.format.type]
            panel.nameFieldStringValue = (panel.nameFieldStringValue as NSString).deletingPathExtension
        }
        let view = NSHostingView(rootView: ExportAccessory(options: options))
        view.frame.size = view.fittingSize
        panel.accessoryView = view

        let finish: (NSApplication.ModalResponse) -> Void = { answer in
            guard answer == .OK, let url = panel.url else { return }
            let format = options.format, dpi = options.dpi
            UserDefaults.standard.set(format.rawValue, forKey: "exportFormat")
            UserDefaults.standard.set(dpi, forKey: "exportDPI")
            // The save panel asked about the name it showed, not about numbered ones.
            let files = Renderer.files(format, pages: c.pageCount, to: url)
            if files.count > 1 {
                let there = files.filter { FileManager.default.fileExists(atPath: $0.path) }
                if !there.isEmpty {
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = there.count == 1 ? "Replace “\(there[0].lastPathComponent)”?" : "Replace \(there.count) files?"
                    alert.informativeText = "Each page is saved as its own image, starting with “\(files[0].lastPathComponent)”."
                    alert.addButton(withTitle: "Replace").hasDestructiveAction = true
                    alert.addButton(withTitle: "Cancel")
                    guard alert.runModal() == .alertFirstButtonReturn else { return }
                }
            }
            let title = url.deletingPathExtension().lastPathComponent
            model.run("Exporting…") { try Renderer.write(c, format, dpi: dpi, title: title, to: url) } done: { written in
                AccessibilityNotification.Announcement("Exported \(written.count == 1 ? written[0].lastPathComponent : "\(written.count) files")").post()
                if let app = format.appName { hand(written[0], to: app, model: model) }
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    /// Opens the PDF in Illustrator or Affinity, whichever version is installed.
    private static func hand(_ file: URL, to app: String, model: WindowModel) {
        let ext = app == "Illustrator" ? ".ai" : ".af"
        guard let found = NSWorkspace.shared.urlsForApplications(toOpen: file).first(where: { $0.lastPathComponent.contains(app) }) else {
            model.messages = ["\(app) isn’t on this Mac. “\(file.lastPathComponent)” is ready: open it in \(app) and save it as \(ext)."]
            return
        }
        NSWorkspace.shared.open([file], withApplicationAt: found, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            Task { @MainActor in model.messages = ["“\(file.lastPathComponent)” was saved, but \(app) didn’t open it. \(error.localizedDescription)"] }
        }
    }

    /// Prints at the exact size: nothing scaled, one page per sheet.
    static func print(_ pdf: Data, collage: Collage, title: String, window: NSWindow?) {
        guard let doc = PDFDocument(data: pdf) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo, size = collage.settings.pageSize, k = 72 / 25.4
        info.paperSize = NSSize(width: size.w * k, height: size.h * k)
        info.orientation = collage.settings.landscape ? .landscape : .portrait
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        guard let job = doc.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        job.jobTitle = title
        job.printPanel.options.formUnion([.showsPaperSize, .showsOrientation, .showsScaling])
        if let window { job.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil) } else { job.run() }
    }
}
