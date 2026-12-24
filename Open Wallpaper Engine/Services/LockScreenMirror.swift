import AppKit
import Combine
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// A serial, local handoff. APFS can clone a large movie without reading or
/// copying all of its frames. Scene previews are flattened to one JPEG.
struct LockScreenAsset: Equatable, Sendable {
    let source: URL
    let name: String
    let framing: VideoFraming
    let size: Int

    init?(wallpaper: WEWallpaper, framing: VideoFraming) {
        let still = wallpaper.isWeb || wallpaper.isScene
        guard let url = still ? wallpaper.previewURL : wallpaper.media, url.isFileURL,
              let values = try? url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let size = values.fileSize, size > 0 else { return nil }
        let ext = still ? "jpg" : url.pathExtension.lowercased()
        guard still || ext != "jpg" else { return nil }
        let tag = "\(still)|\(url.path)|\(size)|\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        let hash = SHA256.hash(data:Data(tag.utf8)).map { String(format:"%02x",$0) }.joined()
        let name = "asset-" + hash + "." + ext
        guard LockScreenFeed.isAsset(name) else { return nil }
        self.source = url
        self.name = name
        self.framing = still ? .fill : framing
        self.size = size
    }

    func prepare(in root: URL) throws {
        let fm = FileManager.default
        let file = root.appendingPathComponent(name)
        let still = name.hasSuffix(".jpg")
        if LockScreenFeed.ownedFile(file),
           let length = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize,
           still ? length > 0 : length == size { return }
        let staging = root.appendingPathComponent(".copy-" + UUID().uuidString)
        defer { try? fm.removeItem(at:staging) }
        guard (try? source.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == false else {
            throw CocoaError(.fileReadNoPermission)
        }
        if still {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                            kCGImageSourceCreateThumbnailWithTransform:true,
                                            kCGImageSourceThumbnailMaxPixelSize:3840]
            guard let input = CGImageSourceCreateWithURL(source as CFURL,nil),
                  let frame = CGImageSourceCreateThumbnailAtIndex(input,0,options as CFDictionary),
                  let output = CGImageDestinationCreateWithURL(staging as CFURL,UTType.jpeg.identifier as CFString,1,nil)
            else { throw CocoaError(.fileReadCorruptFile) }
            CGImageDestinationAddImage(output,frame,[kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary)
            guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        } else if clonefile(source.path, staging.path, UInt32(CLONE_NOFOLLOW)) != 0 {
            // The library and handoff folder need not live on the same volume.
            try fm.copyItem(at:source,to:staging)
        }
        let attributes = try fm.attributesOfItem(atPath:staging.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              still || (attributes[.size] as? Int == size) else { throw CocoaError(.fileReadCorruptFile) }
        try fm.setAttributes([.posixPermissions:0o600], ofItemAtPath:staging.path)
        guard LockScreenFeed.ownedFile(staging), rename(staging.path,file.path) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

extension LockScreenFeed {
    static func clear(_ root: URL, retaining keep: Set<String> = []) {
        let fm = FileManager.default
        guard privateDirectory(root), let files = try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) else { return }
        for url in files {
            let file = url.lastPathComponent
            let partial = file.hasPrefix(".copy-") && UUID(uuidString:String(file.dropFirst(6))) != nil
            guard file == index || isAsset(file) || partial, !keep.contains(file) else { continue }
            try? fm.removeItem(at:url)
        }
    }

    @discardableResult
    static func publish(_ desired: [String:LockScreenAsset], in root: URL) throws -> Int {
        if desired.isEmpty { clear(root); return 0 }
        let fm = FileManager.default
        if !fm.fileExists(atPath:root.path) {
            try fm.createDirectory(at:root, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        }
        guard privateDirectory(root) else { throw CocoaError(.fileWriteNoPermission) }
        let indexURL = root.appendingPathComponent(index)
        // Never display the previous Space if preparing the next one fails.
        if fm.fileExists(atPath:indexURL.path) { try fm.removeItem(at:indexURL) }
        var slots = [String:Slot]()
        for (display, asset) in desired {
            do { try asset.prepare(in:root) } catch { continue }
            slots[display] = Slot(file:asset.name, framing:asset.framing.rawValue)
        }
        guard !slots.isEmpty else { clear(root); return 0 }
        let feed = Self(process:getpid(),displays:slots)
        let temp = root.appendingPathComponent(".copy-" + UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        try JSONEncoder().encode(feed).write(to:temp)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:temp.path)
        try fm.moveItem(at:temp,to:indexURL)
        clear(root,retaining:Set(slots.values.map(\.file)).union([index]))
        return slots.count
    }
}

/// Keep a per-display source even when a full-screen app is frontmost. A
/// switch to an ordinary desktop always supersedes the remembered source,
/// including a switch to a desktop without an assignment.
enum LockScreenSources {
    static func resolve(previous: [String:String], layout: DesktopLayout,
                        selected: Set<PictureTarget>, assigned: Set<String>) -> [String:String] {
        var result = [String:String]()
        for space in layout.spaces where assigned.contains(space.id) {
            for display in space.displayIDs where selected.contains(PictureTarget(space:space.id,display:display)) {
                let current = layout.spaces.filter { $0.isCurrent && $0.displayIDs.contains(display) }
                if current.count == 1 ? current[0].id == space.id : current.isEmpty && previous[display] == space.id {
                    result[display] = space.id
                }
            }
        }
        return result
    }
}

@MainActor final class LockScreenMirror: ObservableObject {
    static let preference = "FollowCurrentSpaceOnLock.v1"
    private static let sourceKey = "LockDisplaySources.v1"
    @Published private(set) var enabled: Bool
    @Published private(set) var selected = Set<PictureTarget>()
    @Published private(set) var readable = true
    private let selection: NativeWallpaperSelection
    private var lastVisible: [String:String] = [:]
    private var retryAt: Date?
    @Published private(set) var message = ""
    private let defaults: UserDefaults
    private let root: URL?
    private let queue = DispatchQueue(label:"WallpaperSpaces.LockScreen",qos:.userInitiated)
    private var last: [String:LockScreenAsset]?
    private var generation = 0
    private var isPreparing = false

    init(defaults: UserDefaults, directory: URL?, index: URL?) {
        self.defaults = defaults
        root = directory
        selection = NativeWallpaperSelection(url:index)
        // The user opts in per desktop in the native Wallpaper chooser.
        enabled = defaults.object(forKey:Self.preference) as? Bool ?? true
        if enabled { lastVisible = defaults.dictionary(forKey:Self.sourceKey) as? [String:String] ?? [:] }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value,forKey:Self.preference)
        last = nil
        if !value {
            lastVisible.removeAll()
            defaults.removeObject(forKey:Self.sourceKey)
            clear()
        }
    }

    func refreshSelection(_ layout: DesktopLayout) {
        let value = selection.read(layout)
        if readable != (value != nil) { readable = value != nil }
        if let value, selected != value { selected = value }
    }

    func isSelected(_ target: PictureTarget, in layout: DesktopLayout) -> Bool? {
        selection.read(layout)?.contains(target)
    }

    func reconcile(layout: DesktopLayout, playing: [String:WEWallpaper], settings: [String:DesktopPlayback]) {
        guard enabled, let root, !layout.spaces.isEmpty else { return }
        let visible = LockScreenSources.resolve(previous:lastVisible, layout:layout,
                                                 selected:selected, assigned:Set(playing.keys))
        if lastVisible != visible {
            lastVisible = visible
            defaults.set(visible,forKey:Self.sourceKey)
        }
        var desired: [String:LockScreenAsset] = [:]
        var missing = false
        for target in selected where target.space == lastVisible[target.display] && readable {
            guard let item = playing[target.space] else { continue }
            let framing = settings[target.space]?.framing ?? .fill
            guard let asset = LockScreenAsset(wallpaper:item,framing:framing) else { missing = true; continue }
            desired[target.display] = asset
        }
        let expired = !desired.isEmpty && (LockScreenFeed.read(root)?.process != getpid() ||
            desired.values.contains { !LockScreenFeed.ownedFile(root.appendingPathComponent($0.name)) })
        guard last != desired || (retryAt.map { Date() >= $0 } ?? expired && !isPreparing) else { return }
        retryAt = nil
        last = desired
        generation += 1
        let stamp = generation
        let incomplete = missing
        let selection = desired
        isPreparing = true
        message = "正在准备锁屏画面…"
        queue.async { [weak self] in
            let ready = try? LockScreenFeed.publish(selection, in:root)
            Self.notifyChange()
            Task { @MainActor [weak self] in
                guard let self, self.generation == stamp else { return }
                self.isPreparing = false
                if ready != selection.count || incomplete {
                    self.message = "部分画面未能准备好，将使用系统底图。"
                    self.retryAt = Date().addingTimeInterval(25)
                } else if selection.isEmpty {
                    self.message = "当前桌面使用系统底图。"
                } else {
                    self.message = "已为 \(selection.count) 个显示器准备好锁屏画面。"
                }
            }
        }
    }

    func clear() {
        generation += 1
        isPreparing = false
        last = nil
        message = ""
        if let root { queue.sync { LockScreenFeed.clear(root); Self.notifyChange() } }
    }

    private nonisolated static func notifyChange() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(LockScreenFeed.didChange),object:nil,userInfo:nil,deliverImmediately:true)
    }
}
