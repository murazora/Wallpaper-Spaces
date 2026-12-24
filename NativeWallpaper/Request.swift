// Adapted for Wallpaper Spaces from Glimmer (MIT). See Licenses/ and README.md.
import Foundation
import AppKit
import CoreGraphics
import Darwin
import os

let GWBundleID = "local.openwallpaperengine.desktops.LockWallpaper"
let GWChoiceID = "spaces.follow-desktop"
let GWLogger = Logger(subsystem: GWBundleID, category: "NativeWallpaper")
func GWLog(_ message: String) { GWLogger.notice("\(message, privacy: .public)") }
func GWError(_ code: Int, _ message: String) -> NSError {
    NSError(domain: GWBundleID, code: code, userInfo: [NSLocalizedDescriptionKey: message])
}

func GWField(_ name: String, in object: Any?, depth: Int = 0) -> Any? {
    guard let object, depth < 7 else { return nil }
    let mirror = Mirror(reflecting: object)
    for child in mirror.children where child.label == name { return child.value }
    for child in mirror.children {
        if let result = GWField(name, in: child.value, depth: depth + 1) { return result }
    }
    return nil
}

struct GWRequest {
    var size: CGSize
    var scale: CGFloat
    var displayID: UInt32?
    var preview: Bool
    private let hasGeometry: Bool
    private let hasPreview: Bool
    let mode: String?
    let activity: String?
    init(_ value: Any?) {
        hasGeometry = GWField("size", in:value) is CGSize
        hasPreview = GWField("isPreview", in:value) is Bool
        let proposed = GWField("size", in: value) as? CGSize ?? CGSize(width: 1920, height: 1080)
        size = CGSize(width: min(8192, max(1, proposed.width.isFinite ? proposed.width : 1920)),
                      height: min(8192, max(1, proposed.height.isFinite ? proposed.height : 1080)))
        let factor = GWField("scaleFactor", in: value) as? CGFloat ?? 1
        scale = factor.isFinite ? min(4, max(1, factor)) : 1
        displayID = GWField("directDisplayID", in: value) as? UInt32
        preview = GWField("isPreview", in: value) as? Bool ?? false
        mode = Self.label(GWField("presentationMode", in: value))
        activity = Self.label(GWField("activityState", in: value))
    }
    private static func label(_ value: Any?) -> String? {
        guard let value else { return nil }
        let mirror = Mirror(reflecting:value)
        if mirror.displayStyle == .optional { return label(mirror.children.first?.value) }
        if let string = value as? String { return string.lowercased() }
        if let item = mirror.children.first?.label, mirror.displayStyle == .enum { return item.lowercased() }
        return String(describing:value).lowercased()
    }
    func inheritingGeometry(from previous: Self) -> Self {
        var next = self
        if !hasGeometry { next.size = previous.size; next.scale = previous.scale }
        if displayID == nil { next.displayID = previous.displayID }
        if !hasPreview { next.preview = previous.preview }
        return next
    }
    var locked: Bool { mode == "locked" || mode == "lockscreen" }
    var allowsSessionLock: Bool { mode == nil || locked || mode == "desktop" || mode == "default" }
    var active: Bool {
        let state = activity?.lowercased() ?? ""
        return !["inactive","sleep","hidden","suspended"].contains(where:state.contains)
    }
}
