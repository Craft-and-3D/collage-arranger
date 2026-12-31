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
    init() {
        // Start with an empty collage, not the Open dialog.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
    }

    var body: some Scene {
        DocumentGroup(newDocument: CollageDocument()) { file in
            CollageWindow(document: file.$document, fileURL: file.fileURL)
                .tint(.brand)
        }
        .defaultSize(width: 1080, height: 800)
        .commands { AppCommands() }

        Window("Keyboard Shortcuts", id: "shortcuts") { ShortcutsView() }
            .windowResizability(.contentSize)
    }
}

extension Color {
    /// The brand green, lighter on dark backgrounds.
    static let brand = Color(nsColor: NSColor(name: nil) { look in
        look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.25, green: 0.70, blue: 0.58, alpha: 1) : NSColor(srgbRed: 0.078, green: 0.392, blue: 0.314, alpha: 1)
    })
}

/// What the front window can do, for the menus.
struct WindowActions {
    var hasPhotos, hasSelection, isCropping, hasMovedBorders, canGoBack, canGoForward: Bool
    var add, export, print, crop, remove, shuffle, resetBorders: () -> Void
    var swap: (Int) -> Void
    var turnPage: (Int) -> Void
    var show: (BarItem) -> Void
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
    @Environment(\.openWindow) private var openWindow

    private var ready: Bool { actions?.hasPhotos == true }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) { Button("About Collage Arranger") { About.show() } }
        CommandGroup(after: .newItem) {
            Divider()
            Button("Add Photos…") { actions?.add() }.keyboardShortcut("a", modifiers: [.command, .shift]).disabled(actions == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Export…") { actions?.export() }.keyboardShortcut("e").disabled(!ready)
            Button("Print…") { actions?.print() }.keyboardShortcut("p").disabled(!ready)
        }
        CommandMenu("Collage") {
            ForEach(BarItem.allCases) { item in
                Button("\(item.title)…") { actions?.show(item) }
                    .keyboardShortcut(KeyEquivalent(item.key)).disabled(actions == nil)
            }
            Divider()
            Button("Shuffle") { actions?.shuffle() }.keyboardShortcut("r").disabled(!ready)
            Button("Reset Borders on This Page") { actions?.resetBorders() }.disabled(actions?.hasMovedBorders != true)
            Divider()
            Button("Previous Page") { actions?.turnPage(-1) }.keyboardShortcut(.pageUp, modifiers: []).disabled(actions?.canGoBack != true)
            Button("Next Page") { actions?.turnPage(1) }.keyboardShortcut(.pageDown, modifiers: []).disabled(actions?.canGoForward != true)
        }
        CommandMenu("Photo") {
            Button(actions?.isCropping == true ? "Finish Cropping" : "Crop") { actions?.crop() }.keyboardShortcut("k").disabled(actions?.hasSelection != true)
            Button("Swap with Previous") { actions?.swap(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(actions?.hasSelection != true)
            Button("Swap with Next") { actions?.swap(1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(actions?.hasSelection != true)
            Divider()
            Button("Remove from Collage") { actions?.remove() }.keyboardShortcut(.delete).disabled(actions?.hasSelection != true)
        }
        CommandGroup(replacing: .help) {
            Button("Collage Arranger Help") { NSWorkspace.shared.open(Links.help) }.keyboardShortcut("?")
            Button("Keyboard Shortcuts") { openWindow(id: "shortcuts") }.keyboardShortcut("/")
            Divider()
            Button("Collage Arranger on the Web") { NSWorkspace.shared.open(Links.web) }
            Button("Report a Bug") { NSWorkspace.shared.open(Links.bug) }
        }
    }
}

enum About {
    @MainActor static func show() {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center]
        let text = NSMutableAttributedString(string: "Photo collages for print or editing\nMade by Tom Bigelajzen\n", attributes: plain)
        for (i, (name, url)) in [("collage.tombigel.com", Links.site), ("tombigel.com", Links.author)].enumerated() {
            if i > 0 { text.append(NSAttributedString(string: " · ", attributes: plain)) }
            text.append(NSAttributedString(string: name, attributes: plain.merging([.link: url]) { $1 }))
        }
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
    }
}

struct ShortcutsView: View {
    private let rows: [(String, String)] = [
        ("⇧⌘A", "Add photos"), ("⌘E", "Export"), ("⌘P", "Print"), ("⌘1 to ⌘3", "Photos, Layout, Paper"), ("⌘R", "Shuffle"),
        ("Double-click or ⌘K", "Crop a photo"), ("Return, Esc", "While cropping: done, or leave it as it was"),
        ("Arrows, + −", "While cropping: move and zoom"), ("⌥⌘← ⌥⌘→", "Swap the photo with its neighbor"),
        ("⌘⌫", "Remove the photo"), ("Page Up, Page Down", "Turn the page"),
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
