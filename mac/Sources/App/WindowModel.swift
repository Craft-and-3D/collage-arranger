// What one window shows that isn't part of the collage.

import AppKit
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
    var showList = false
    var messages: [String] = []
    var busy: String?
    private(set) var thumbs: [UUID: CGImage] = [:]
    private var loading: Set<UUID> = []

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

    /// Trades places with the photo before or after, and follows it to its sheet.
    func swap(by step: Int, in document: Binding<CollageDocument>) {
        let photos = document.wrappedValue.collage.photos
        guard let i = photos.firstIndex(where: { $0.id == selection }), photos.indices.contains(i + step) else { return }
        endCrop(saveTo: document)
        document.wrappedValue.collage.photos.swapAt(i, i + step)
        page = (i + step) / document.wrappedValue.collage.settings.perPage
    }

    func loadThumbs(_ photos: [Photo]) {
        for p in photos where thumbs[p.id] == nil && !loading.contains(p.id) {
            loading.insert(p.id)
            let id = p.id, data = p.data
            Task.detached(priority: .userInitiated) {
                let im = await ThumbQueue.shared.make(data)
                await MainActor.run {
                    self.thumbs[id] = im
                    self.loading.remove(id)
                }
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
    func make(_ data: Data) -> CGImage? { autoreleasepool { PhotoReader.scaled(data, side: 1400) } }
}
