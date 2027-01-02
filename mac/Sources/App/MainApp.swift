// The app: one window per collage, the menus, Help and About.

import AppKit
import SwiftUI

enum Links {
    static let site = URL(string: "https://collage.tombigel.com/")!
    static let help = URL(string: "https://collage.tombigel.com/docs.html#mac")!
    static let web = URL(string: "https://web.collage.tombigel.com/")!
    static let author = URL(string: "https://tombigel.com")!
    static let bug = URL(string: "https://github.com/Craft-and-3D/collage-arranger/issues/new")!
}

struct MainApp: App {
    @NSApplicationDelegateAdaptor(OpenFilesDelegate.self) private var openFiles

    init() {
        // Start with an empty collage, not the Open dialog.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
        KeyboardFocus.shared.start()
        FilesToOpen.shared.documentTypes = CollageDocument.readableContentTypes
        // COLLAGE_APPEARANCE=light|dark, for screenshots.
        if let name = ProcessInfo.processInfo.environment["COLLAGE_APPEARANCE"] {
            DispatchQueue.main.async { NSApplication.shared.appearance = NSAppearance(named: name == "dark" ? .darkAqua : .aqua) }
        }
    }

    var body: some Scene {
        DocumentGroup(newDocument: CollageDocument()) { file in
            CollageWindow(document: file.$document, fileURL: file.fileURL).keyboardFocusRings()
        }
        .defaultSize(width: 1200, height: 820)
        .commands {
            AppCommands()
            MovePanelCommands()
        }
    }
}

/// What the front window can do, for the menus.
struct WindowActions {
    var hasPhotos, hasSelection, hasText, isCropping, hasMovedBorders, hasCrops, canGoBack, canGoForward: Bool
    var add, addText, export, print, crop, remove, shuffle, resetBorders, resetCrops: () -> Void
    var swap: (Int) -> Void
    var turnPage: (Int) -> Void
    var show: (BarItem) -> Void
    var toggleList: () -> Void
    /// Multiplies the zoom; 0 fits the page.
    var zoom: (Double) -> Void
    var landscape: Binding<Bool>
    /// Selects the next or previous photo.
    var step: (Int) -> Void
    var deselect: () -> Void
}

struct WindowActionsKey: FocusedValueKey { typealias Value = WindowActions }
extension FocusedValues {
    var windowActions: WindowActions? {
        get { self[WindowActionsKey.self] }
        set { self[WindowActionsKey.self] = newValue }
    }
}

struct AppCommands: Commands {
    @FocusedValue(\.windowActions) private var actions

    private var ready: Bool { actions?.hasPhotos == true }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) { Button("About Collage Arranger") { About.show() } }
        CommandGroup(after: .newItem) {
            Divider()
            Button("Add Photos…") { actions?.add() }.keyboardShortcut("a", modifiers: [.command, .shift]).disabled(actions == nil)
            Button("Add Text") { actions?.addText() }.keyboardShortcut("t", modifiers: [.command, .shift]).disabled(actions == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Export…") { actions?.export() }.keyboardShortcut("e").disabled(!ready)
            Button("Print…") { actions?.print() }.keyboardShortcut("p").disabled(!ready)
        }
        CommandGroup(after: .sidebar) {
            Button("Photo List") { actions?.toggleList() }.keyboardShortcut("l", modifiers: [.command, .option]).disabled(actions == nil)
            Divider()
            Button("Next Page") { actions?.turnPage(1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(actions?.canGoForward != true)
            Button("Previous Page") { actions?.turnPage(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(actions?.canGoBack != true)
        }
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Zoom In") { actions?.zoom(1.25) }.keyboardShortcut("+").disabled(!ready)
            Button("Zoom Out") { actions?.zoom(0.8) }.keyboardShortcut("-").disabled(!ready)
            Button("Zoom to Fit") { actions?.zoom(0) }.keyboardShortcut("0").disabled(!ready)
            Divider()
        }
        CommandMenu("Layout") {
            Button("Sheet…") { actions?.show(.sheet) }.keyboardShortcut("1").disabled(actions == nil)
            Button("Layout…") { actions?.show(.layout) }.keyboardShortcut("2").disabled(actions == nil)
            Button("Page…") { actions?.show(.page) }.keyboardShortcut("3").disabled(actions == nil)
            Button("Spacing…") { actions?.show(.spacing) }.keyboardShortcut("4").disabled(actions == nil)
            Button("Selected Photo or Text…") { actions?.show(.photo) }.keyboardShortcut("i").disabled(actions?.hasSelection != true)
            Divider()
            if let landscape = actions?.landscape { Toggle("Landscape", isOn: landscape).keyboardShortcut("l", modifiers: [.command, .shift]) }
            Button("Shuffle") { actions?.shuffle() }.keyboardShortcut("r").disabled(!ready)
            Divider()
            Button("Reset Borders on This Page") { actions?.resetBorders() }.disabled(actions?.hasMovedBorders != true)
            Button("Reset Crops on This Page") { actions?.resetCrops() }.disabled(actions?.hasCrops != true)
        }
        CommandMenu("Item") {
            Button(actions?.isCropping == true ? "Finish Cropping" : actions?.hasText == true ? "Edit Text" : "Crop") { actions?.crop() }
                .keyboardShortcut("c", modifiers: [.command, .option]).disabled(actions?.hasSelection != true)
            Button("Swap with Previous") { actions?.swap(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .control]).disabled(actions?.hasSelection != true)
            Button("Swap with Next") { actions?.swap(1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .control]).disabled(actions?.hasSelection != true)
            Divider()
            Button("Next Item") { actions?.step(1) }.keyboardShortcut("]", modifiers: [.command, .option]).disabled(!ready)
            Button("Previous Item") { actions?.step(-1) }.keyboardShortcut("[", modifiers: [.command, .option]).disabled(!ready)
            Button("Deselect") { actions?.deselect() }.keyboardShortcut("d", modifiers: [.command, .option]).disabled(actions?.hasSelection != true)
            Divider()
            Button("Remove from Collage") { actions?.remove() }.keyboardShortcut(.delete).disabled(actions?.hasSelection != true)
        }
        CommandGroup(replacing: .help) {
            Button("Collage Arranger Help") { NSWorkspace.shared.open(Links.help) }.keyboardShortcut("?")
            Button("Keyboard Shortcuts") { ShortcutsWindow.show() }.keyboardShortcut("/")
            Divider()
            Button("Collage Arranger on the Web") { NSWorkspace.shared.open(Links.web) }
            Button("Report a Bug") { NSWorkspace.shared.open(Links.bug) }
        }
    }
}

enum About {
    @MainActor static func show() {
        let names = FontInfo.all.filter { $0.like == nil }.map(\.name).joined(separator: ", ")
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center]
        let text = NSMutableAttributedString(string: "Photo collages for print or editing\nMade by Tom Bigelajzen\nFonts under the SIL Open Font License: \(names)\n", attributes: plain)
        for (i, (name, url)) in [("collage.tombigel.com", Links.site), ("tombigel.com", Links.author)].enumerated() {
            if i > 0 { text.append(NSAttributedString(string: " · ", attributes: plain)) }
            text.append(NSAttributedString(string: name, attributes: plain.merging([.link: url]) { $1 }))
        }
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
    }
}

/// The Keyboard Shortcuts window. Not a `Window` scene: SwiftUI opens one at launch beside
/// the first project when the launch doesn't open a project file.
@MainActor
enum ShortcutsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ShortcutsView().keyboardFocusRings()))
            w.title = "Keyboard Shortcuts"
            w.isReleasedWhenClosed = false
            w.tabbingMode = .disallowed
            w.styleMask.remove(.resizable)
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
    }
}

struct ShortcutsView: View {
    private let rows: [(String, String)] = [
        ("⇧⌘A", "Add photos"), ("⇧⌘T", "Add text"), ("⌘E", "Export"), ("⌘P", "Print"),
        ("⌘1 to ⌘4", "Sheet, Layout, Page, Spacing"), ("⌘I", "The selected photo or text"), ("⇧⌘L", "Landscape"), ("⌘R", "Shuffle"),
        ("⌘+ / ⌘−", "Zoom in, zoom out (or pinch)"), ("⌘0", "Zoom to fit"), ("⌥⌘L", "Photos and texts"), ("⌥⌘→ / ⌥⌘←", "Next, previous page"),
        ("⌥⌘] / ⌥⌘[", "Next, previous photo or text"), ("⌥⌘C", "Crop a photo, edit a text (or double-click, or Return)"),
        ("Arrows, + −", "While cropping: move and zoom"), ("Return, Esc", "While cropping: done, or leave it as it was"),
        ("⌃⌘→ / ⌃⌘←", "Swap with the next or previous"), ("⌥⌘D", "Deselect"), ("⌘⌫", "Remove the photo or text"),
        ("⌘?", "Help"), ("⌘/", "Keyboard shortcuts"),
    ]
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 9) {
            ForEach(rows, id: \.0) { row in
                GridRow { Text(row.0).fontWeight(.medium); Text(row.1).foregroundStyle(.secondary) }
            }
        }
        .padding(26)
    }
}
