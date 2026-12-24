import Foundation
import Darwin

/// The wallpaper provider runs in a separate sandbox. Only the
/// current, explicitly enabled outputs are passed to it. No library paths,
/// desktop names, credentials or user defaults are shared with that host.
struct LockScreenFeed: Codable, Equatable {
    struct Slot: Codable, Equatable {
        let file: String
        let framing: String
    }
    let process: Int32
    let displays: [String: Slot]
    static let index = "active-v1.json"
    static let didChange = "local.openwallpaperengine.desktops.lockSourceChanged"

    static var directory: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath:String(cString:home), isDirectory:true)
            .appendingPathComponent("Library/Caches/local.openwallpaperengine.lockscreen", isDirectory:true)
    }

    static func isAsset(_ name: String) -> Bool {
        name.range(of:"^asset-[0-9a-f]{64}\\.(mp4|mov|m4v|mpg|mpeg|avi|mkv|webm|jpg)$",
                   options:.regularExpression) != nil && !name.contains("/") && !name.contains("\n")
    }

    static func privateDirectory(_ root: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath:root.path) else { return false }
        return attributes[.type] as? FileAttributeType == .typeDirectory &&
               attributes[.ownerAccountID] as? UInt32 == getuid() &&
               (attributes[.posixPermissions] as? Int ?? 0) & 0o777 == 0o700
    }

    static func ownedFile(_ url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath:url.path) else { return false }
        return attributes[.type] as? FileAttributeType == .typeRegular &&
               attributes[.ownerAccountID] as? UInt32 == getuid() &&
               (attributes[.posixPermissions] as? Int ?? 0o777) & 0o077 == 0
    }

    static func read(_ root: URL) -> Self? {
        let file = root.appendingPathComponent(index)
        guard privateDirectory(root), ownedFile(file),
              let size = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 32_768,
              let data = try? Data(contentsOf:file),
              let feed = try? JSONDecoder().decode(Self.self, from:data),
              feed.process > 0, feed.displays.count <= 64 else { return nil }
        return feed
    }

    func resolve(_ display: String, in root: URL) -> (Slot, URL)? {
        guard let slot = displays[display], Self.isAsset(slot.file), Self.privateDirectory(root) else { return nil }
        let file = root.appendingPathComponent(slot.file)
        guard Self.ownedFile(file) else { return nil }
        return (slot,file)
    }
}
