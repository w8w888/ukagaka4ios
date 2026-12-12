import Foundation
import CLzma
#if canImport(Compression)
import Compression
#endif
#if canImport(zlib)
import zlib
#endif

/// Reads the zip archives ghosts come in (.nar) when ZIPFoundation can't: entries compressed with LZMA (method 14,
/// as Taromati2's are) besides stored and deflated ones, zip64, and file names in Shift_JIS. The app tries
/// ZIPFoundation first and falls back to this.
public enum NarArchive {
    public enum Failure: Error, CustomStringConvertible {
        case notAZip, encrypted(String), unsupportedMethod(String, UInt16), corrupt(String)

        public var description: String {
            switch self {
            case .notAZip: return "not a zip archive"
            case .encrypted(let name): return "\(name) is encrypted"
            case .unsupportedMethod(let name, let method): return "\(name) is compressed with method \(method)"
            case .corrupt(let name): return "\(name) is damaged"
            }
        }
    }

    /// One file or folder in the archive, as the central directory lists it
    struct Entry {
        var path: String
        var method: UInt16
        var flags: UInt16
        var crc: UInt32
        var compressedSize: Int
        var size: Int
        var localHeader: Int
        var isDirectory: Bool { path.hasSuffix("/") }
    }

    /// Unpacks every entry of the archive at `url` into `destination` (made if missing). Windows paths
    /// (`shell\master\…`) become folders; names that would land outside `destination` are left out.
    public static func extract(_ url: URL, to destination: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for entry in try entries(of: data) {
            let parts = entry.path.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." }
            guard !parts.isEmpty, !parts.contains("..") else { continue }
            let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
            if entry.isDirectory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents(of: entry, in: data).write(to: target)
        }
    }

    /// The compression methods the archive's files use (0 stored, 8 deflate, 14 LZMA, …)
    public static func methods(in url: URL) -> Set<UInt16> {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), let list = try? entries(of: data) else { return [] }
        return Set(list.filter { !$0.isDirectory }.map(\.method))
    }

    // MARK: Reading

    static func entries(of data: Data) throws -> [Entry] {
        // The end record: in the last 22 bytes, or further back by up to a 64 KB comment
        let bytes = [UInt8](data.suffix(22 + 65_535))
        let base = data.count - bytes.count
        guard let endAt = stride(from: bytes.count - 22, through: 0, by: -1).first(where: {
            bytes[$0] == 0x50 && bytes[$0 + 1] == 0x4B && bytes[$0 + 2] == 5 && bytes[$0 + 3] == 6
        }) else { throw Failure.notAZip }
        let end = base + endAt
        var count = Int(data.le16(end + 10))
        var directory = Int(data.le32(end + 16))
        // Zip64: the locator just before the end record points to the zip64 end record
        if count == 0xFFFF || directory == 0xFFFF_FFFF, end >= 20, data.le32(end - 20) == 0x0706_4B50 {
            let record = Int(data.le64(end - 20 + 8))
            guard record + 56 <= data.count, data.le32(record) == 0x0606_4B50 else { throw Failure.notAZip }
            count = Int(data.le64(record + 32))
            directory = Int(data.le64(record + 48))
        }
        var list: [Entry] = []
        var at = directory
        for _ in 0..<count {
            guard at + 46 <= data.count, data.le32(at) == 0x0201_4B50 else { throw Failure.notAZip }
            let flags = data.le16(at + 8)
            let nameLength = Int(data.le16(at + 28)), extraLength = Int(data.le16(at + 30)), commentLength = Int(data.le16(at + 32))
            guard at + 46 + nameLength + extraLength <= data.count else { throw Failure.notAZip }
            let name = decodeName(data.subdata(in: at + 46..<at + 46 + nameLength), utf8: flags & 0x800 != 0)
            var entry = Entry(path: name.replacingOccurrences(of: "\\", with: "/"), method: data.le16(at + 10), flags: flags,
                              crc: data.le32(at + 16), compressedSize: Int(data.le32(at + 20)), size: Int(data.le32(at + 24)),
                              localHeader: Int(data.le32(at + 42)))
            // Zip64 sizes and offset, in that order, for each field that is all ones
            var extra = at + 46 + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = data.le16(extra), size = Int(data.le16(extra + 2))
                if id == 1 {
                    var field = extra + 4
                    if entry.size == 0xFFFF_FFFF { entry.size = Int(data.le64(field)); field += 8 }
                    if entry.compressedSize == 0xFFFF_FFFF { entry.compressedSize = Int(data.le64(field)); field += 8 }
                    if entry.localHeader == 0xFFFF_FFFF { entry.localHeader = Int(data.le64(field)) }
                }
                extra += 4 + size
            }
            list.append(entry)
            at += 46 + nameLength + extraLength + commentLength
        }
        return list
    }

    /// A file's uncompressed bytes, checked against its CRC
    static func contents(of entry: Entry, in data: Data) throws -> Data {
        guard entry.flags & 1 == 0 else { throw Failure.encrypted(entry.path) }
        let header = entry.localHeader
        guard header + 30 <= data.count, data.le32(header) == 0x0403_4B50 else { throw Failure.corrupt(entry.path) }
        let start = header + 30 + Int(data.le16(header + 26)) + Int(data.le16(header + 28))
        guard start + entry.compressedSize <= data.count else { throw Failure.corrupt(entry.path) }
        let packed = data.subdata(in: start..<start + entry.compressedSize)
        let out: Data
        switch entry.method {
        case 0:
            out = packed
        case 8:
            out = try inflate(packed, size: entry.size, name: entry.path)
        case 14:
            var buffer = Data(count: entry.size)
            let result = buffer.withUnsafeMutableBytes { dst in
                packed.withUnsafeBytes { src in
                    clzma_decode_zip_entry(src.bindMemory(to: UInt8.self).baseAddress, src.count,
                                           dst.bindMemory(to: UInt8.self).baseAddress, dst.count)
                }
            }
            guard result == 0 else { throw Failure.corrupt(entry.path) }
            out = buffer
        default:
            throw Failure.unsupportedMethod(entry.path, entry.method)
        }
        guard out.count == entry.size, crc32(out) == entry.crc else { throw Failure.corrupt(entry.path) }
        return out
    }

    static func inflate(_ packed: Data, size: Int, name: String) throws -> Data {
        guard size > 0 else { return Data() }
        #if canImport(Compression)
        var out = Data(count: size)
        // COMPRESSION_ZLIB is raw deflate, as zip stores it
        let written = out.withUnsafeMutableBytes { dst in
            packed.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, packed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw Failure.corrupt(name) }
        return out
        #else
        throw Failure.unsupportedMethod(name, 8)
        #endif
    }

    /// Names are UTF-8 when the entry says so; older Japanese archives write Shift_JIS without saying
    static func decodeName(_ data: Data, utf8: Bool) -> String {
        if utf8 || !data.contains(where: { $0 >= 0x80 }), let name = String(data: data, encoding: .utf8) { return name }
        if let name = String(data: data, encoding: .utf8) { return name }
        return String(data: data, encoding: .shiftJIS) ?? String(decoding: data, as: UTF8.self)
    }

    static let crcTable: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    static func crc32(_ data: Data) -> UInt32 {
        #if canImport(zlib)
        return data.withUnsafeBytes { raw in
            UInt32(zlib.crc32(0, raw.bindMemory(to: Bytef.self).baseAddress, uInt(raw.count)))
        }
        #else
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for byte in raw.bindMemory(to: UInt8.self) { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
        return crc ^ 0xFFFF_FFFF
        #endif
    }
}

private extension Data {
    func le16(_ at: Int) -> UInt16 {
        let i = startIndex + at
        return UInt16(self[i]) | UInt16(self[i + 1]) << 8
    }
    func le32(_ at: Int) -> UInt32 { UInt32(le16(at)) | UInt32(le16(at + 2)) << 16 }
    func le64(_ at: Int) -> UInt64 { UInt64(le32(at)) | UInt64(le32(at + 4)) << 32 }
}
