// The collage as a document: open, save, autosave and undo come from DocumentGroup.

import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let collageProject = UTType(exportedAs: "com.tombigel.collage.project", conformingTo: .data)
}

struct CollageDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.collageProject] }
    var collage = Collage()
    /// What couldn't be opened, shown once in the window.
    var problems: [String] = []

    init() {
        if ["US", "CA"].contains(Locale.current.region?.identifier) { (collage.settings.width, collage.settings.height) = (215.9, 279.4) }
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        (collage, problems) = try Collage.open(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try collage.projectData())
    }
}
