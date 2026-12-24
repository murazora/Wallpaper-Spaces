import AppKit
import Darwin

/// An ordinary Space on one physical display. Screen numbers are transient,
/// so the durable record contains only UUIDs.
struct PictureTarget: Hashable, Codable {
    let space: String
    let display: String
}

typealias PictureSettings = [String: Any]

protocol PictureAccess {
    func read(_ target: PictureTarget) -> PictureSettings?
    func write(_ value: PictureSettings, to target: PictureTarget) -> Bool
}

/// NSWorkspace targets the visible desktop. These optional macOS 26 calls
/// let us address the requested desktop even when a different one is visible.
struct SpacePictures: PictureAccess {
    typealias Getter = @convention(c) (UInt32, Int32, CFString) -> Unmanaged<CFDictionary>?
    typealias Setter = @convention(c) (UInt32, CFDictionary, Int32, Int32, CFString) -> Void
    private static let library = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY)
    private let getPicture: Getter
    private let setPicture: Setter

    init?() {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26,
              let library = Self.library,
              let read = dlsym(library, "DesktopPictureCopyDisplayForSpace"),
              let write = dlsym(library, "DesktopPictureSetDisplayForSpace") else { return nil }
        getPicture = unsafeBitCast(read, to: Getter.self)
        setPicture = unsafeBitCast(write, to: Setter.self)
    }
    private func displayNumber(_ target: PictureTarget) -> UInt32? {
        guard UUID(uuidString: target.space) != nil,
              let screen = NSScreen.screens.first(where: { $0.wallpaperDisplayID == target.display }),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              DesktopDiscovery.read().spaces.contains(where: {
                  $0.id == target.space && $0.displayIDs.contains(target.display)
              }) else { return nil }
        return id.uint32Value
    }
    func read(_ target: PictureTarget) -> PictureSettings? {
        guard let number = displayNumber(target) else { return nil }
        return getPicture(number, 0, target.space as CFString)?.takeRetainedValue() as? PictureSettings
    }
    func write(_ value: PictureSettings, to target: PictureTarget) -> Bool {
        guard let number = displayNumber(target) else { return false }
        setPicture(number, value as CFDictionary, 0, 0, target.space as CFString)
        return true // Submitted. Only read-back confirms that the OS accepted the change.
    }
}

/// Record the exact prior dictionary before the first write. When the user
/// chooses a different picture in System Settings, that picture wins.
final class PictureLedger {
    static let systemImage = URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")
        .resolvingSymlinksInPath()
    private struct Record: Codable {
        var original: Data
        var owned: Set<String>
        var confirmed: Bool = false
        var requestedDefaultImage: Bool = false
        // A fallback marker is not an outstanding restore. It records that
        // macOS substituted a bundled image for an empty configuration.
        var fallbackMarker: Bool { requestedDefaultImage && owned.isEmpty && !confirmed }
    }
    enum Outcome: Equatable { case done, waiting, manualChange, defaultImage, unavailable, unsafeOriginal, storageError }
    let root: URL
    let access: PictureAccess
    private var records: [PictureTarget: Record]
    private var file: URL { root.appendingPathComponent("originals.plist") }
    var targets: Set<PictureTarget> { Set(records.compactMap { $0.value.fallbackMarker ? nil : $0.key }) }

    init(root: URL, access: PictureAccess) throws {
        self.root = root.standardizedFileURL
        self.access = access
        records = [:]
        if FileManager.default.fileExists(atPath: file.path) {
            records = try PropertyListDecoder().decode([PictureTarget: Record].self, from: Data(contentsOf: file))
        }
    }
    private func save(_ value: Record?, for key: PictureTarget) throws {
        if value == nil && records[key] == nil { return }
        var updated = records
        updated[key] = value
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try PropertyListEncoder().encode(updated).write(to: file, options: .atomic)
        records = updated
    }
    static func path(_ value: PictureSettings) -> String? {
        guard let path = value["ImageFilePath"] as? String, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }
    private func decode(_ record: Record) throws -> PictureSettings {
        guard let original = try PropertyListSerialization.propertyList(from: record.original, format: nil) as? PictureSettings else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return original
    }
    private func matches(_ current: PictureSettings, _ original: PictureSettings) -> Bool {
        if let path = Self.path(original) { return Self.path(current) == path }
        return (current as NSDictionary).isEqual(to: original)
    }
    private func isFallback(_ settings: PictureSettings) -> Bool {
        guard let path = Self.path(settings) else { return false }
        return URL(fileURLWithPath:path).resolvingSymlinksInPath() == Self.systemImage
    }

    /// A user can select the native wallpaper in System Settings without
    /// enabling menu colour sync. Retain the last known, restorable picture,
    /// but never replace an existing original with one of our own posters.
    func rememberForNative(_ target: PictureTarget, original: PictureSettings) {
        guard !targets.contains(target), original["Change"] == nil, original["ChangeTime"] == nil else { return }
        if !original.isEmpty {
            guard let path = Self.path(original), !path.hasPrefix(root.path + "/") else { return }
        }
        let value: PictureSettings = records[target]?.fallbackMarker == true && isFallback(original) ? [:] : original
        guard let data = try? PropertyListSerialization.data(fromPropertyList:value,format:.binary,options:0) else { return }
        try? save(Record(original:data,owned:[],confirmed:true), for:target)
    }

    /// Each operation is idempotent. The caller checks again after the agent
    /// settles. Never replace a recorded original with a previous poster.
    func synchronize(_ target: PictureTarget, desired: URL?, issueWrite: Bool = true,
                     retryEmptyRestore: Bool = false, nativeSelected: Bool = false) -> Outcome {
        if desired == nil && !targets.contains(target) { return .done }
        guard let current = access.read(target) else { return .unavailable }
        let path = Self.path(current)
        do {
            var saved = records[target]
            let fallback = saved?.requestedDefaultImage == true && !nativeSelected && isFallback(current)
            if fallback, let data = saved?.original, desired == nil {
                try save(Record(original:data,owned:[],requestedDefaultImage:true),for:target)
                return .defaultImage
            }
            if saved?.fallbackMarker == true || fallback { saved = nil }
            let original = try saved.map(decode) ?? (fallback ? [:] : current)
            let owned = (nativeSelected && saved != nil) || path.map { saved?.owned.contains($0) == true } == true
            if nativeSelected && saved == nil { return .unsafeOriginal }
            let awaitingPoster = saved?.confirmed == false && original.isEmpty && isFallback(current)
            if saved != nil && !owned && !awaitingPoster && (!matches(current, original) || (desired != nil && saved?.confirmed == true)) {
                try save(nil, for: target)
                return .manualChange
            }
            if let desired {
                let output = desired.standardizedFileURL
                guard output.deletingLastPathComponent().path == root.path, output.lastPathComponent.hasPrefix("frame-"),
                      output.pathExtension == "jpg", FileManager.default.fileExists(atPath: output.path)
                else { return .storageError }
                if path == output.path && owned {
                    if var updated = saved, !updated.confirmed {
                        updated.confirmed = true
                        try save(updated, for: target)
                    }
                    return .done
                }
                guard issueWrite else { return .waiting }
                if saved == nil {
                    // Never adopt a poster whose recovery record was lost.
                    if let path, path.hasPrefix(root.path + "/") { return .unsafeOriginal }
                    if !current.isEmpty && path == nil { return .unsafeOriginal }
                    if current["Change"] != nil || current["ChangeTime"] != nil { return .unsafeOriginal }
                }
                var record: Record
                if let saved { record = saved }
                else { record = Record(original: try PropertyListSerialization.data(fromPropertyList: original, format: .binary, options: 0), owned: []) }
                if record.owned.insert(output.path).inserted || record.requestedDefaultImage {
                    record.requestedDefaultImage = false
                    try save(record, for: target)
                }
                let settings: PictureSettings = ["ImageFilePath": output.path, "Placement": "Crop"]
                guard access.write(settings, to: target) else { return .unavailable }
                return .waiting
            }
            if !owned {
                try save(nil, for: target)
                return .done
            }
            guard issueWrite else { return .waiting }
            // Some macOS builds ignore an empty legacy dictionary. If the
            // poster is still ours, restore the bundled image in that case
            // only. Never substitute it for a user's original photo.
            if retryEmptyRestore {
                guard original.isEmpty, var record = saved,
                      FileManager.default.isReadableFile(atPath: Self.systemImage.path) else { return .waiting }
                record.requestedDefaultImage = true
                try save(record, for: target)
                let fallback: PictureSettings = ["ImageFilePath": Self.systemImage.path, "Placement": "Crop"]
                return access.write(fallback, to: target) ? .waiting : .unavailable
            }
            guard access.write(original, to: target) else { return .unavailable }
            return .waiting
        } catch { return .storageError }
    }
}
