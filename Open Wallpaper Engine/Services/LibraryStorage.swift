import Foundation

/// Housekeeping is deliberately limited to files named by our thumbnail
/// writer. Never infer user intent from access times on projects or posters.
struct LibraryStorage: Equatable {
    var projects: Int64 = 0
    var sharedAssets: Int64 = 0
    var artwork: Int64 = 0
    var posters: Int64 = 0
    var count = 0
    var total: Int64 { projects + sharedAssets + artwork + posters }

    static func read(library: URL, sceneAssets: URL, cache: URL, posters: URL) -> Self {
        let files = FileManager.default
        let count = (try? files.contentsOfDirectory(at: library, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))?
            .filter { files.fileExists(atPath: $0.appendingPathComponent("project.json").path) }.count ?? 0
        return Self(projects: size(library), sharedAssets: size(sceneAssets),
                    artwork: thumbnails(in: cache).reduce(0) { $0 + $1.1 }, posters: size(posters), count: count)
    }

    private static let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
    private static func byteCount(_ url: URL) -> Int64? {
        guard let meta = try? url.resourceValues(forKeys: keys), meta.isRegularFile == true,
              meta.isSymbolicLink == false, let size = meta.fileSize else { return nil }
        return Int64(size)
    }

    private static func size(_ directory: URL) -> Int64 {
        guard let contents = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                                                            options: [.skipsHiddenFiles]) else { return 0 }
        var bytes: Int64 = 0
        for case let url as URL in contents {
            if Task.isCancelled { break }
            bytes += byteCount(url) ?? 0
        }
        return bytes
    }

    private static func thumbnails(in cache: URL) -> [(URL, Int64)] {
        guard (try? cache.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let files = try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: Array(keys))
        else { return [] }
        return files.compactMap { url in
            guard url.pathExtension == "jpg" else { return nil }
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 2, parts.allSatisfy({ UInt64($0) != nil }), let size = byteCount(url) else { return nil }
            return (url, size)
        }
    }

    static func clearArtwork(in cache: URL) throws {
        for (url, _) in thumbnails(in: cache) {
            do { try FileManager.default.removeItem(at: url) }
            catch CocoaError.fileNoSuchFile { continue }
        }
    }
}
