import Foundation
import Darwin

/// Only macOS owns its wallpaper store. Inspect the selected desktop provider,
/// never write this file and never infer a desktop selection from the Idle slot.
final class NativeWallpaperSelection {
    static let identifier = "local.openwallpaperengine.desktops.LockWallpaper"
    static var systemIndex: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString:home), isDirectory:true)
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    }

    private let url: URL?
    private var cached: [String:Any]?
    private var revision: Date?

    init(url: URL?) { self.url = url }

    func read(_ layout: DesktopLayout) -> Set<PictureTarget>? {
        guard let url else { return [] }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath:url.path),
              attrs[.type] as? FileAttributeType == .typeRegular, let bytes = attrs[.size] as? Int,
              bytes > 0, bytes < 8_388_608, let date = attrs[.modificationDate] as? Date else { return nil }
        if cached == nil || revision != date {
            guard let data = try? Data(contentsOf:url),
                  let root = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
                  root["Spaces"] != nil || root["AllSpacesAndDisplays"] != nil else { return nil }
            cached = root
            revision = date
        }
        return Self.selected(in:cached ?? [:], layout:layout)
    }

    static func selected(in root:[String:Any], layout:DesktopLayout) -> Set<PictureTarget> {
        typealias Row = [String:Any]
        let spaces = root["Spaces"] as? [String:Row] ?? [:]
        let all = root["AllSpacesAndDisplays"] as? Row
        let displays = root["Displays"] as? [String:Row] ?? [:]
        var result = Set<PictureTarget>()
        func lookup(_ id:String, in rows:[String:Row]) -> Row? {
            rows[id] ?? rows[id.lowercased()] ?? rows[id.uppercased()]
        }
        func follows(_ row:Row?) -> Bool? {
            guard let row, let slot = (row["Desktop"] ?? row["Linked"]) as? Row,
                  let content = slot["Content"] as? Row,
                  let choices = content["Choices"] as? [Row], let choice = choices.first,
                  let provider = choice["Provider"] as? String else { return nil }
            return choices.count == 1 && provider == identifier
        }
        for space in layout.spaces {
            let row = lookup(space.id,in:spaces) ?? [:]
            let overrides = row["Displays"] as? [String:Row] ?? [:]
            for display in space.displayIDs {
                let values = [lookup(display,in:overrides), row["Default"] as? Row,
                              lookup(display,in:displays), all]
                // A desktop-specific Apple default is an explicit choice.
                if values.lazy.compactMap(follows).first == true {
                    result.insert(PictureTarget(space:space.id,display:display))
                }
            }
        }
        return result
    }
}
