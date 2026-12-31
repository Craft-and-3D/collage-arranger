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
    var open: BarItem?
    var messages: [String] = []
    var busy: String?
    private(set) var thumbs: [UUID: CGImage] = [:]
    private var loading: Set<UUID> = []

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
