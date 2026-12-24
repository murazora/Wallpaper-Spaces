import Foundation

/// Wallpaper Engine's package layout: a Workshop scene's `scene.pkg` (magic `PKGV…`) and the
/// mobile `.mpkg` (`PKGM0014`).
///
/// ```
/// u32 length + magic
/// u32 entry count
/// per entry: u32 length + path (UTF-8), u32 offset, u32 size   (offset from the end of the table)
/// the entries' bytes, back to back, in the table's order
/// ```
///
/// Entries are sorted by their paths' bytes, as WE's packages list them, so a package's bytes
/// depend only on its files. Numbers are little-endian; offsets are 32-bit, so a package holds at
/// most 4 GiB of files.
public enum WEPackage {
    /// The magic of the scene packages WE's editor writes when it publishes a scene.
    public static let sceneMagic = "PKGV0001"
    public static let maximumDataSize = UInt64(UInt32.max)

    public enum Failure: Error, Equatable {
        case duplicatePath(String)
        case tooLarge(UInt64)
        case unreadable(String)
        case malformed
    }

    /// `paths` in the package's order: by their UTF-8 bytes.
    public static func ordered(_ paths: [String]) -> [String] {
        paths.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
    }

    /// The header and entry table for `paths` (already `ordered`) of `sizes` bytes each.
    public static func header(magic: String, paths: [String], sizes: [UInt64]) -> Data {
        var header = Data()
        func append(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) } }
        append(UInt32(magic.utf8.count))
        header.append(contentsOf: Array(magic.utf8))
        append(UInt32(paths.count))
        var offset: UInt64 = 0
        for (path, size) in zip(paths, sizes) {
            append(UInt32(path.utf8.count))
            header.append(contentsOf: Array(path.utf8))
            append(UInt32(offset))
            append(UInt32(size))
            offset += size
        }
        return header
    }

    /// Writes `files` (package path → file on disk) as a package at `url`, through a partial file
    /// beside it that is moved into place. Each file is read mapped, one at a time.
    public static func write(_ files: [String: URL], magic: String = sceneMagic, to url: URL) throws {
        let paths = ordered(Array(files.keys))
        let manager = FileManager.default
        let sizes = try paths.map { path -> UInt64 in
            guard let size = (try manager.attributesOfItem(atPath: files[path]!.path)[.size] as? NSNumber)?.uint64Value else {
                throw Failure.unreadable(path)
            }
            return size
        }
        let total = sizes.reduce(0, +)
        guard total <= maximumDataSize else { throw Failure.tooLarge(total) }
        let partial = url.deletingLastPathComponent().appending(path: ".partial-\(url.lastPathComponent)", directoryHint: .notDirectory)
        if manager.fileExists(atPath: partial.path) { try manager.removeItem(at: partial) }
        guard manager.createFile(atPath: partial.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: partial.path])
        }
        do {
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() } // Closing after a failed write only reports that failure again.
            try handle.write(contentsOf: header(magic: magic, paths: paths, sizes: sizes))
            for (path, size) in zip(paths, sizes) {
                let data = try Data(contentsOf: files[path]!, options: .mappedIfSafe)
                guard UInt64(data.count) == size else { throw Failure.unreadable(path) }
                try handle.write(contentsOf: data)
            }
            try handle.close()
            if manager.fileExists(atPath: url.path) { try manager.removeItem(at: url) }
            try manager.moveItem(at: partial, to: url)
        } catch {
            try? manager.removeItem(at: partial) // The partial file of a failed write.
            throw error
        }
    }

    /// The files of a package by their paths, and its magic.
    public static func read(_ data: Data) throws -> (magic: String, files: [String: Data]) {
        let bytes = [UInt8](data)
        var cursor = 0
        func u32() throws -> Int {
            guard cursor + 4 <= bytes.count else { throw Failure.malformed }
            defer { cursor += 4 }
            return Int(bytes[cursor]) | Int(bytes[cursor + 1]) << 8 | Int(bytes[cursor + 2]) << 16 | Int(bytes[cursor + 3]) << 24
        }
        func string(_ length: Int) throws -> String {
            guard length >= 0, cursor + length <= bytes.count,
                  let value = String(bytes: bytes[cursor..<(cursor + length)], encoding: .utf8) else { throw Failure.malformed }
            cursor += length
            return value
        }
        let magic = try string(try u32())
        let count = try u32()
        var entries: [(path: String, offset: Int, size: Int)] = []
        for _ in 0..<count { entries.append((try string(try u32()), try u32(), try u32())) }
        var files: [String: Data] = [:]
        for entry in entries {
            let start = cursor + entry.offset
            guard start + entry.size <= bytes.count else { throw Failure.malformed }
            guard files[entry.path] == nil else { throw Failure.duplicatePath(entry.path) }
            files[entry.path] = Data(bytes[start..<(start + entry.size)])
        }
        return (magic, files)
    }
}
