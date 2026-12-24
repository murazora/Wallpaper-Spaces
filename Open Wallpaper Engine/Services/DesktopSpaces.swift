import AppKit
import Darwin

/// A normal Mission Control desktop. The ordinal is for display only.
struct DesktopSpace: Identifiable, Equatable {
    let id: String
    let number: Int
    let displayIDs: [String]
    let isCurrent: Bool
    var name: String { "桌面 \(number)" }
}

struct DesktopLayout: Equatable {
    var spaces: [DesktopSpace] = []
    var ids: Set<String> { Set(spaces.map(\.id)) }
    var current: Set<String> { Set(spaces.filter(\.isCurrent).map(\.id)) }

    /// Only use stable UUIDs. A fullscreen app and a temporary lack of a
    /// Current Space are both "no wallpaper", never a reason to guess a slot.
    static func parse(_ monitors: [[String: Any]], screens: [String], separate: Bool) -> DesktopLayout {
        var result = DesktopLayout()
        var seen = Set<String>()
        for monitor in monitors {
            guard let spaces = monitor["Spaces"] as? [[String: Any]],
                  let display = monitor["Display Identifier"] as? String else { continue }
            let outputs: [String]
            if !separate && monitors.count == 1 {
                outputs = screens
            } else if display == "Main" {
                outputs = Array(screens.prefix(1))
            } else {
                outputs = screens.filter { $0.caseInsensitiveCompare(display) == .orderedSame }
            }
            guard !outputs.isEmpty else { continue }
            let active = monitor["Current Space"] as? [String: Any]
            let currentUUID = (active?["uuid"] as? String)?.uppercased()
            let activeNumber = active?["ManagedSpaceID"] as? NSNumber
            for row in spaces {
                guard (row["type"] as? NSNumber)?.intValue == 0,
                      let raw = row["uuid"] as? String, let id = UUID(uuidString: raw)?.uuidString,
                      seen.insert(id).inserted else { continue }
                let isCurrent = currentUUID == id ||
                    (currentUUID == nil && activeNumber != nil && activeNumber == row["ManagedSpaceID"] as? NSNumber)
                result.spaces.append(DesktopSpace(id: id, number: result.spaces.count + 1, displayIDs: outputs,
                    isCurrent: isCurrent && (active?["type"] as? NSNumber)?.intValue != 4))
            }
        }
        return result
    }
}

extension NSScreen {
    var wallpaperDisplayID: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

/// AppKit notifies us of switches but doesn't enumerate numbered desktops.
/// Resolve the two read-only calls at runtime. Never move a user's windows,
/// change Dock preferences, or write to the system wallpaper store.
enum DesktopDiscovery {
    private typealias Connection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    static func read() -> DesktopLayout {
        guard let library, let connection = dlsym(library, "SLSMainConnectionID"),
              let copySpaces = dlsym(library, "SLSCopyManagedDisplaySpaces") else { return DesktopLayout() }
        let id = unsafeBitCast(connection, to: Connection.self)()
        guard let raw = unsafeBitCast(copySpaces, to: CopySpaces.self)(id)?.takeRetainedValue(),
              let monitors = raw as? [[String: Any]] else { return DesktopLayout() }
        return .parse(monitors, screens: NSScreen.screens.compactMap(\.wallpaperDisplayID),
                      separate: NSScreen.screensHaveSeparateSpaces)
    }
}

/// Folder names are relative to the private library. No machine-specific
/// absolute media paths, transient Space numbers or display order are stored.
struct DesktopAssignments: Equatable {
    static let key = "DesktopWallpapers.v1"
    private static let rotationKey = "DesktopRotations.v1"
    private(set) var folders: [String: String] = [:]
    private(set) var rotations: [String: DesktopRotation] = [:]

    init(defaults: UserDefaults) {
        folders = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        if let entries = defaults.dictionary(forKey: Self.rotationKey) {
            for (id, data) in entries {
                guard let current = folders[id], let data = data as? Data,
                      let rotation = try? JSONDecoder().decode(DesktopRotation.self, from: data),
                      rotation.valid, rotation.folders.contains(current) else { continue }
                rotations[id] = rotation
            }
        }
    }

    func snapshot(_ ids: Set<String>) -> [String: DesktopSelection] {
        Dictionary(uniqueKeysWithValues: ids.map { ($0, DesktopSelection(folder: folders[$0], rotation: rotations[$0])) })
    }
    mutating func restore(_ changes: [String: DesktopSelection], now: Date) {
        for (id, selection) in changes {
            folders[id] = selection.folder
            rotations[id] = selection.rotation
            rotations[id]?.reschedule(after: now)
        }
    }
    mutating func start(_ list: DesktopRotation, on ids: Set<String>, in layout: DesktopLayout) {
        guard list.valid else { return }
        for id in ids.intersection(layout.ids) {
            if !list.folders.contains(folders[id] ?? "") {
                folders[id] = list.folders.first
            }
            rotations[id] = list
        }
    }
    mutating func stop(_ ids: Set<String>) {
        for id in ids { rotations.removeValue(forKey: id) }
    }
    @discardableResult
    mutating func advance(_ id: String, available: Set<String>, backwards: Bool = false,
                          now: Date) -> Bool {
        guard let current = folders[id], let next = rotations[id]?.advance(
            from: current, available: available, backwards: backwards, now: now
        ) else { return false }
        folders[id] = next
        return true
    }

    mutating func assign(_ folder: String?, to selected: Set<String>, in layout: DesktopLayout) {
        for id in selected.intersection(layout.ids) {
            folders[id] = folder
            rotations[id] = nil
        }
    }
    mutating func forget(_ folder: String) {
        for id in Array(rotations.keys) where rotations[id]?.folders.contains(folder) == true {
            rotations[id]?.remove(folder)
            if folders[id] == folder { folders[id] = rotations[id]?.folders.first }
            if rotations[id]?.valid != true { rotations[id] = nil }
        }
        folders = folders.filter { $0.value != folder }
    }
    func save(_ defaults: UserDefaults) {
        defaults.set(folders, forKey: Self.key)
        defaults.set(rotations.compactMapValues { try? JSONEncoder().encode($0) }, forKey: Self.rotationKey)
    }
}

/// Dragging onto a row pins its UUID. Dragging onto a physical screen
/// resolves the currently visible desktop at drop time, even after a swipe.
enum WallpaperDropTarget: Equatable {
    case desktop(String)
    case display(String)

    func resolve(in layout: DesktopLayout) -> DesktopSpace? {
        switch self {
        case .desktop(let id): return layout.spaces.first { $0.id == id }
        case .display(let display):
            let matches = layout.spaces.filter { $0.isCurrent && $0.displayIDs.contains(display) }
            return matches.count == 1 ? matches[0] : nil
        }
    }
}
