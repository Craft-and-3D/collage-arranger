// What one window shows that isn't part of the collage.

import AppKit
import ImageIO
import SwiftUI

@MainActor
@Observable
final class WindowModel {
    var page = 0
    var selection: UUID?
    /// The photo being cropped, and its crop so far.
    var cropping: UUID?
    var draft = Crop()
    /// The collage while something is being dragged; the document changes once, at the end.
    var live: Collage?
    /// The bar's open panel. (COLLAGE_OPEN_PANEL opens one at launch, for screenshots.)
    var open = ProcessInfo.processInfo.environment["COLLAGE_OPEN_PANEL"].flatMap(BarItem.init(rawValue:))
    /// The selected item and the page in the canvas, in points, for what is placed beside them.
    var itemFrame: (id: UUID, frame: CGRect)?
    var pageFrame = CGRect.zero
    nonisolated static let canvas = "canvas"
    /// The selected item's small toolbar waits a moment, for a second click that starts cropping.
    var toolsReady = false
    /// An item is being dragged to another place.
    var dragging = false
    var showList = false
    /// The set arrangements are folded away until they are asked for: for all pages, and for one. (COLLAGE_MORE=1 for screenshots.)
    var moreLayouts = ProcessInfo.processInfo.environment["COLLAGE_MORE"] != nil
    var morePageLayouts = ProcessInfo.processInfo.environment["COLLAGE_MORE"] != nil
    /// So is how captions look.
    var captionStyle = ProcessInfo.processInfo.environment["COLLAGE_MORE"] != nil
    /// The alternating layouts as they were when the switch went off.
    var spare: [Alternating] = []
    /// Text being typed; the document changes when the typing pauses, so undo goes by phrases.
    private(set) var typing: (id: UUID, parts: [TextPart])?
    /// Bumped to put the cursor in the chosen text's field.
    var editText = 0
    var wantsCursor = false
    /// An animated picture shown moving, and its picture now.
    private(set) var playing: UUID?
    private(set) var moving: CGImage?
    private var playCount = 0
    var messages: [String] = []
    var busy: String?
    private(set) var thumbs: [UUID: CGImage] = [:]
    /// The still each thumb shows or will show.
    private var stills: [UUID: Int] = [:]

    // MARK: Zoom, as in Repeat & Crop

    /// 1 = the whole sheet fits the window.
    var zoom = 1.0
    static let zoomRange = 0.25...8.0
    /// Points per mm at zoom 1 (set by the page view from the window size).
    var fitScale = 1.0
    /// The sheet's size on screen against its real size, in percent.
    var zoomPercent: Int { Int((fitScale * zoom / Self.screenPointsPerMM() * 100).rounded()) }

    func setZoom(_ z: Double) {
        let c = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, z))
        zoom = abs(c - 1) < 0.01 ? 1 : c
    }
    func setZoomPercent(_ percent: Double) {
        guard fitScale > 0 else { return }
        setZoom(percent / 100 * Self.screenPointsPerMM() / fitScale)
    }
    /// Points per real millimeter on the front window's screen; 72 per inch when unknown.
    private static func screenPointsPerMM() -> Double {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        if let screen, let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            let mm = CGDisplayScreenSize(CGDirectDisplayID(n.uint32Value)).width
            if mm > 50 { return screen.frame.width / mm }
        }
        return 72 / 25.4
    }

    // MARK: Photos

    func startCrop(_ p: Photo) {
        guard cropping != p.id, busy == nil else { return }
        selection = p.id
        draft = p.crop
        cropping = p.id
    }

    func type(_ parts: [TextPart], into id: UUID) { typing = (id, parts) }
    func endTyping(saveTo document: Binding<CollageDocument>) {
        guard let t = typing else { return }
        typing = nil
        var c = document.wrappedValue.collage
        c.setParts(t.parts, of: t.id)
        if c != document.wrappedValue.collage { document.wrappedValue.collage = c }
    }

    /// Plays an animation in its place until it is stopped or something else is chosen.
    func play(_ p: Photo?) {
        playCount += 1
        (playing, moving) = (p?.id, nil)
        guard let p else { return }
        let run = playCount
        CGAnimateImageDataWithBlock(p.data as CFData, nil) { [weak self] _, im, stop in
            // Called on the main queue.
            MainActor.assumeIsolated {
                if let self, self.playCount == run { self.moving = im } else { stop.pointee = true }
            }
        }
    }

    /// Trades places with the item before or after, and follows it to its sheet.
    func swap(by step: Int, in document: Binding<CollageDocument>) {
        endCrop(saveTo: document)
        let items = document.wrappedValue.collage.items
        guard let i = items.firstIndex(where: { $0.id == selection }), items.indices.contains(i + step) else { return }
        document.wrappedValue.collage.items.swapAt(i, i + step)
        page = document.wrappedValue.collage.page(of: i + step)
    }

    func loadThumbs(_ photos: [Photo]) {
        for p in photos where stills[p.id] != p.frame {
            stills[p.id] = p.frame
            let id = p.id, data = p.data, frame = p.frame
            Task.detached(priority: .userInitiated) {
                let im = await ThumbQueue.shared.make(data, frame: frame)
                await MainActor.run { if self.stills[id] == frame { self.thumbs[id] = im } }
            }
        }
    }

    /// Runs slow work off the main thread, with a note in the window.
    func run<T: Sendable>(_ note: String, _ work: @escaping @Sendable () throws -> T, done: @escaping @MainActor (T) -> Void) {
        guard busy == nil else { return }
        busy = note
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try work() } }.value
            busy = nil
            switch result {
            case .success(let value): done(value)
            case .failure(let e): messages = [e.localizedDescription]
            }
        }
    }
}

/// One at a time, so a hundred large photos don't fill the memory at once.
actor ThumbQueue {
    static let shared = ThumbQueue()
    func make(_ data: Data, frame: Int) -> CGImage? { autoreleasepool { PhotoReader.scaled(data, side: 1400, frame: frame) } }
}
