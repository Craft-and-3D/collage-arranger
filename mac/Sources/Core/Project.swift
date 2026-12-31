// The collage, and the .collage project's project.json (SPEC.md §5): checked when read.

import Foundation

struct CollageError: LocalizedError, Equatable {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Photo: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    /// The original file.
    let data: Data
    /// Size as shown, after the EXIF orientation.
    let width, height: Int
    var crop = Crop()
    var ratio: Double { Double(width) / Double(height) }

    static func == (a: Photo, b: Photo) -> Bool { a.id == b.id && a.crop == b.crop && a.name == b.name }
}

struct Collage: Equatable, Sendable {
    var settings = Settings()
    var photos: [Photo] = []
    var dividers: [String: Offsets] = [:]

    var ratios: [Double] { photos.map(\.ratio) }
    var pageCount: Int { settings.pageCount(photos.count) }
    func key(_ page: Int) -> String { LayoutEngine.key(settings, ratios: ratios, page: page) }
    func layout(_ page: Int) -> (boxes: [Box], edges: [Edge]) {
        LayoutEngine.page(settings, ratios: ratios, page: page, offsets: dividers[key(page)] ?? [:])
    }
    func photos(on page: Int) -> ArraySlice<Photo> { photos[settings.range(page: page, of: photos.count)] }

    mutating func setOffset(_ value: Double, edge: String, page: Int) {
        let k = key(page)
        var map = dividers[k] ?? [:]
        map[edge] = value == 0 ? nil : (value * 1000).rounded() / 1000
        dividers[k] = map.isEmpty ? nil : map
    }
}

enum Limits {
    static let photos = 500, photoBytes = 100 << 20, totalBytes = 1 << 30, pixels = 100_000_000, jsonBytes = 5 << 20
}

struct ProjectFile: Codable {
    struct Layout: Codable { var mode: LayoutMode; var perPage, strips: Int }
    struct Paper: Codable { var width, height: Double; var landscape: Bool; var gap, margin: Double; var color: String }
    struct Item: Codable { var file: String; var name: String?; var zoom, x, y: Double }
    var format: String
    var version: Int
    var layout: Layout
    var paper: Paper
    var photos: [Item]
    var dividers: [String: Offsets]?

    private struct Head: Decodable { var format: String?; var version: Int? }

    static func decode(_ data: Data) throws -> ProjectFile {
        guard data.count <= Limits.jsonBytes else { throw CollageError("Its settings are too large.") }
        let head = try? JSONDecoder().decode(Head.self, from: data)
        guard head?.format == "collage" else { throw CollageError("It isn’t a collage project.") }
        guard head?.version == 1 else { throw CollageError("It was made with a newer version of Collage Arranger.") }
        guard let p = try? JSONDecoder().decode(ProjectFile.self, from: data), p.isValid else { throw CollageError("Its settings are damaged.") }
        return p
    }

    private var isValid: Bool {
        func all(_ s: String, _ pattern: String) -> Bool { s.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil && !s.contains("\n") }
        let unit = 0.0...1.0
        return (1...100).contains(layout.perPage) && (0...10).contains(layout.strips)
            && Settings.sides.contains(paper.width) && Settings.sides.contains(paper.height)
            && Settings.gaps.contains(paper.gap) && Settings.margins.contains(paper.margin)
            && all(paper.color, "#[0-9a-fA-F]{6}")
            && photos.count <= Limits.photos
            && photos.allSatisfy { all($0.file, "photos/[A-Za-z0-9_-][A-Za-z0-9._-]{0,99}") && (1.0...4.0).contains($0.zoom) && unit.contains($0.x) && unit.contains($0.y) }
            && (dividers ?? [:]).count <= 5000
            && (dividers ?? [:]).values.allSatisfy { $0.count <= 200 && $0.allSatisfy { all($0.key, "(band|cell[0-9]+-)[0-9]+") && abs($0.value) <= 1000 } }
    }

    var settings: Settings {
        Settings(mode: layout.mode, perPage: layout.perPage, strips: layout.strips, width: paper.width, height: paper.height,
                 landscape: paper.landscape, gap: paper.gap, margin: paper.margin, color: paper.color.lowercased())
    }

    init(_ c: Collage, files: [String]) {
        let s = c.settings
        format = "collage"
        version = 1
        layout = Layout(mode: s.mode, perPage: s.perPage, strips: s.strips)
        paper = Paper(width: s.width, height: s.height, landscape: s.landscape, gap: s.gap, margin: s.margin, color: s.color)
        photos = zip(c.photos, files).map { Item(file: $1, name: $0.name, zoom: $0.crop.zoom, x: $0.crop.x, y: $0.crop.y) }
        dividers = c.dividers
    }
}

extension Collage {
    /// Reads a .collage file. Photos that are missing or can't be opened are named in `problems`.
    static func open(_ data: Data) throws -> (collage: Collage, problems: [String]) {
        guard data.count <= Limits.totalBytes + (64 << 20) else { throw CollageError("It is larger than 1 GB.") }
        let files = try Zip.read(data)
        guard let json = files["project.json"] else { throw CollageError("It isn’t a collage project.") }
        let p = try ProjectFile.decode(json)
        var c = Collage(settings: p.settings, dividers: p.dividers ?? [:]), problems: [String] = []
        for item in p.photos {
            let name = String((item.name ?? "Photo").prefix(200))
            guard let bytes = files[item.file] else { problems.append("“\(name)” is missing from the project."); continue }
            do {
                var photo = try PhotoReader.read(bytes, name: name)
                photo.crop = Crop(zoom: item.zoom, x: item.x, y: item.y)
                c.photos.append(photo)
            } catch { problems.append("“\(name)” \(error.localizedDescription).") }
        }
        return (c, problems)
    }

    func projectData() throws -> Data {
        let files = photos.enumerated().map { String(format: "photos/%04d.", $0 + 1) + (PhotoReader.kind(of: $1.data)?.ext ?? "img") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let json = try encoder.encode(ProjectFile(self, files: files))
        return try Zip.write([("project.json", json)] + zip(files, photos.map(\.data)).map { ($0, $1) })
    }
}
