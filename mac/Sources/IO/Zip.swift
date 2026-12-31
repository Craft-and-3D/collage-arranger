// The ZIP that a .collage file is (SPEC.md §5): written uncompressed, read stored or deflated.

import Compression
import Foundation

enum Zip {
    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
    }
    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        table.withUnsafeBufferPointer { t in
            data.withUnsafeBytes { for b in $0 { c = t[Int((c ^ UInt32(b)) & 255)] ^ (c >> 8) } }
        }
        return c ^ 0xFFFF_FFFF
    }

    static func write(_ entries: [(name: String, data: Data)]) throws -> Data {
        var out = Data(), central = Data()
        out.reserveCapacity(entries.reduce(1024) { $0 + $1.data.count + 200 })
        for (name, data) in entries {
            guard out.count + data.count < Int(UInt32.max) - (1 << 20) else { throw CollageError("Projects over 4 GB can’t be saved.") }
            let at = UInt32(out.count), crc = crc32(data), size = UInt32(data.count), label = Data(name.utf8)
            func common(_ d: inout Data) {
                for v: UInt16 in [20, 0x800, 0, 0, 0x21] { d.append(v) } // 1 Jan 1980
                for v in [crc, size, size] { d.append(v) }
                d.append(UInt16(label.count))
            }
            out.append(0x0403_4B50 as UInt32)
            common(&out)
            out.append(0 as UInt16)
            out.append(label)
            out.append(data)
            central.append(0x0201_4B50 as UInt32)
            central.append(20 as UInt16)
            common(&central)
            for v: UInt16 in [0, 0, 0, 0] { central.append(v) }
            central.append(0 as UInt32)
            central.append(at)
            central.append(label)
        }
        let start = UInt32(out.count)
        out.append(central)
        out.append(0x0605_4B50 as UInt32)
        for v: UInt16 in [0, 0, UInt16(entries.count), UInt16(entries.count)] { out.append(v) }
        out.append(UInt32(central.count))
        out.append(start)
        out.append(0 as UInt16)
        return out
    }

    static func read(_ input: Data, maxEntries: Int = Limits.photos + 10, maxEntry: Int = Limits.photoBytes, maxTotal: Int = Limits.totalBytes) throws -> [String: Data] {
        let d = input.startIndex == 0 ? input : Data(input)
        let damaged = CollageError("It is damaged.")
        func u16(_ i: Int) throws -> Int {
            guard i >= 0, i + 2 <= d.count else { throw damaged }
            return Int(d[i]) | Int(d[i + 1]) << 8
        }
        func u32(_ i: Int) throws -> Int { try u16(i) | u16(i + 2) << 16 }
        var end = d.count - 22
        while end >= 0, end > d.count - 22 - 65536, try u32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= 0, try u32(end) == 0x0605_4B50 else { throw CollageError("It isn’t a collage project.") }
        let count = try u16(end + 10)
        guard count <= maxEntries else { throw CollageError("It has too many files.") }
        var at = try u32(end + 16), total = 0
        var out: [String: Data] = [:]
        for _ in 0..<count {
            guard try u32(at) == 0x0201_4B50 else { throw damaged }
            let flags = try u16(at + 8), method = try u16(at + 10), crc = try u32(at + 16), packed = try u32(at + 20), size = try u32(at + 24)
            let nameLength = try u16(at + 28), local = try u32(at + 42)
            guard at + 46 + nameLength <= d.count else { throw damaged }
            let name = String(decoding: d[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            at += try 46 + nameLength + u16(at + 30) + u16(at + 32)
            if name.hasSuffix("/") { continue }
            guard flags & 1 == 0 else { throw CollageError("It is encrypted.") }
            total += size
            guard size <= maxEntry, total <= maxTotal else { throw CollageError("It is too large.") }
            guard out[name] == nil, try u32(local) == 0x0403_4B50 else { throw damaged }
            let from = try local + 30 + u16(local + 26) + u16(local + 28)
            guard from + packed <= d.count else { throw CollageError("It is cut short.") }
            let raw = d.subdata(in: from..<(from + packed))
            let data: Data
            switch method {
            case 0: data = raw
            case 8: data = try inflate(raw, size: size)
            default: throw CollageError("It uses a compression Collage Arranger can’t read.")
            }
            guard data.count == size, crc32(data) == UInt32(crc) else { throw CollageError("One of its photos is damaged.") }
            out[name] = data
        }
        return out
    }

    private static func inflate(_ raw: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        // One byte of room to spare shows an entry that is larger than it says.
        var out = Data(count: size + 1)
        let n = out.withUnsafeMutableBytes { dst in
            raw.withUnsafeBytes { src -> Int in
                guard let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size + 1, s, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw CollageError("It is damaged.") }
        return out.prefix(size)
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(_ v: T) { Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) } }
}
