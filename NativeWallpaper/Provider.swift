// Adapted for Wallpaper Spaces from Glimmer (MIT). See Licenses/ and README.md.
import AppKit
import AVFoundation
import CoreImage
import ExtensionFoundation
import Foundation
import IOSurface
import QuartzCore

private struct GWBox<T>: @unchecked Sendable { let value: T }

@MainActor
private final class GWSurfaces {
    static let shared = GWSurfaces()
    private var values: [String: LockSurface] = [:]
    private var owners: [String: UUID] = [:]
    func key(_ id: Any?) -> String {
        if let uuid = Self.uuid(in: id) { return uuid.uuidString }
        return String(describing: id ?? "default")
    }
    private static func uuid(in value: Any?, depth: Int = 0) -> UUID? {
        guard let value, depth < 7 else { return nil }
        if let uuid = value as? UUID { return uuid }
        for child in Mirror(reflecting: value).children {
            if let uuid = uuid(in: child.value, depth: depth + 1) { return uuid }
        }
        return nil
    }
    func remove(_ key: String, owner: UUID? = nil) {
        guard owner == nil || owners[key] == owner else { return }
        owners[key] = nil
        values.removeValue(forKey: key)?.stop()
    }
    func claim(_ key: String, owner: UUID) { owners[key] = owner }
    func release(owner: UUID) {
        let keys = owners.filter { $0.value == owner }.map(\.key)
        keys.forEach { remove($0, owner: owner) }
    }
    func removeAll() { let old = values; values.removeAll(); owners.removeAll(); old.values.forEach { $0.stop() } }
    func setSleeping(_ value: Bool) { values.values.forEach { $0.setSleeping(value) } }
    func update(_ key: String, request: GWRequest) {
        guard let surface = values[key] else { return }
        surface.update(request)
    }
    func get(_ key: String) -> (LockSurface)? { values[key] }
    func set(_ surface: LockSurface, key: String) {
        remove(key)
        // A malformed or runaway host must not allocate unbounded decoders.
        if values.count >= 12 { removeAll() }
        values[key] = surface
    }
}

final class GWWallpaperHandler: NSObject, WallpaperExtensionXPCProtocol {
    let owner = UUID()
    func acquire(withId id: Any?, request: Any?, reply: @escaping (Any?, Error?) -> Void) {
        let inputs = GWBox(value: (id, request, reply))
        let owner = self.owner
        Task { @MainActor in
            let (id, request, reply) = inputs.value
            let registry = GWSurfaces.shared
            let key = registry.key(id)
            do {
                let info = GWRequest(request)
                if let existing = registry.get(key),
                   let response = createRemoteContextXPC(contextId: existing.context.contextId) {
                    registry.claim(key, owner: owner)
                    existing.update(info)
                    reply(response, nil)
                    return
                }
                let surface = try LockSurface(request:info)
                guard let response = createRemoteContextXPC(contextId:surface.context.contextId),
                      GWRoundTripObject(response) else {
                    surface.stop()
                    throw GWError(30, "Unsupported wallpaper context")
                }
                registry.set(surface, key:key)
                registry.claim(key, owner:owner)
                GWLog("Acquired system wallpaper. Preview=\(info.preview) mode=\(info.mode ?? "none")")
                reply(response,nil)
            } catch { GWLog("System wallpaper unavailable"); reply(nil,error) }
        }
    }

    func update(withId id: Any?, request: Any?, reply: @escaping (Error?) -> Void) {
        let inputs = GWBox(value: (id, request, reply))
        Task { @MainActor in
            let (id, request, reply) = inputs.value
            let info = GWRequest(request)
            GWLog("wallpaper activity mode=\(info.mode ?? "none") activity=\(info.activity ?? "none") playing=\(info.locked && info.active)")
            GWSurfaces.shared.update(GWSurfaces.shared.key(id), request: info)
            reply(nil)
        }
    }

    func invalidate(withId id: Any?, reply: @escaping (Error?) -> Void) {
        let inputs = GWBox(value: (id, reply))
        Task { @MainActor in
            GWSurfaces.shared.remove(GWSurfaces.shared.key(inputs.value.0))
            inputs.value.1(nil)
        }
    }

    func snapshot(withId id: Any?, reply: @escaping (Any?, Error?) -> Void) {
        let inputs = GWBox(value:(id,reply))
        Task { @MainActor in
            let registry = GWSurfaces.shared
            let key = registry.key(inputs.value.0)
            guard let surface = registry.get(key),
                  let image = await surface.readySnapshot(), registry.get(key) === surface else {
                inputs.value.1(nil,GWError(32,"No wallpaper snapshot"))
                return
            }
            inputs.value.1(image,nil)
        }
    }

    func provideSettingsViewModels(withContentTypes types: Any?, reply: @escaping (Any?, Error?) -> Void) {
        let callback = GWBox(value: reply)
        Task { @MainActor in
            guard let settings = GWSettingsResponse() else { callback.value(nil, GWError(33, "Unsupported wallpaper settings layout")); return }
            GWLog("Provided desktop choices")
            callback.value(settings, nil)
        }
    }
    func selectedChoicesDidChange(for id: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func isChoiceDownloaded(with choiceID: Any?, reply: @escaping (NSNumber?, Error?) -> Void) { reply(NSNumber(value: true), nil) }
    func handleNotification(withNamed name: Any?, reply: @escaping (Error?) -> Void) {
        let text = String(describing: name ?? "").lowercased()
        let callback = GWBox(value: reply)
        Task { @MainActor in
            if text.contains("terminate") { GWSurfaces.shared.removeAll() }
            // Sleep is not invalidation: the host may only update the same
            // context on wake, without acquiring a replacement surface.
            else if text.contains("wake") { GWSurfaces.shared.setSleeping(false) }
            else if text.contains("sleep") { GWSurfaces.shared.setSleeping(true) }
            callback.value(nil)
        }
    }
    func addChoiceRequest(withChoiceRequest request: Any?, onBehalfOfProcess process: Any?, reply: @escaping (Any?, Error?) -> Void) { reply(nil, GWError(40, "Choose wallpapers in Wallpaper Spaces")) }
    func removeChoiceRequest(withChoiceRequest request: Any?, reply: @escaping (Error?) -> Void) { reply(GWError(40, "Manage wallpapers in Wallpaper Spaces")) }
    func invokeContextMenuAction(withMenuItemID menuItemID: Any?, groupItemID: Any?, reply: @escaping (Error?) -> Void) { reply(GWError(40, "No context menu actions")) }
    func download(withChoiceID choiceID: Any?, reply: @escaping (Error?) -> Void) -> Any? { reply(nil); return nil }
    func pauseDownload(for choiceID: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func cancelDownload(for choiceID: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func resumeDownload(for choiceID: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func removeDownload(for choiceID: Any?, reply: @escaping (Error?) -> Void) { reply(GWError(40, "Manage wallpaper in Wallpaper Spaces")) }
    func migrateSelectedChoice(for id: Any?, reply: @escaping (Any?, Error?) -> Void) { reply(nil, GWError(40, "Migration unavailable")) }
    func migrate(from: Any?, to: Any?, reply: @escaping (Error?) -> Void) { reply(GWError(40, "Migration unavailable")) }
    func skipShuffledContent(withId id: Any?, reply: @escaping (Error?) -> Void) { reply(GWError(40, "Shuffle unavailable")) }
    func canSkipShuffledContent(withId id: Any?, reply: @escaping (Bool, Error?) -> Void) { reply(false, nil) }
    func handleDebugRequest(for request: Any?, reply: @escaping (Any?, Error?) -> Void) { reply(nil, GWError(40, "Debug request unavailable")) }
}

struct GWExtensionConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        guard GWApplePeer(connection) else { GWLog("rejected non-Apple or cross-user XPC peer"); return false }
        let exported = NSXPCInterface(with: (any WallpaperExtensionXPCProtocol).self)
        let allowed = NSMutableSet(array: [NSString.self, NSNumber.self, NSData.self, NSArray.self, NSDictionary.self, NSURL.self, NSError.self])
        for name in ["WallpaperIDXPC", "WallpaperCreationRequestXPC", "WallpaperUpdateRequestXPC", "WallpaperRemoteContextXPC", "WallpaperSnapshotXPC", "WallpaperContentTypeSetXPC", "WallpaperChoiceIDXPC", "WallpaperChoiceIDsXPC", "WallpaperExtensionChoiceRequestXPC", "WallpaperChoiceRequestAdditionResultXPC", "WallpaperDebugRequestXPC", "WallpaperDebugResponseXPC", "WallpaperMigrationVersionXPC", "WallpaperSettingsViewModelsXPC", "AuditTokenXPC"] {
            if let cls = objc_getClass(name) { allowed.add(cls) }
        }
        let classes = Set(allowed.compactMap { $0 as? AnyHashable })
        guard classes.count == allowed.count else { return false }
        let selectors: [(String, Int, Bool)] = [
            ("acquireWithId:request:reply:",0,false),("acquireWithId:request:reply:",1,false),("acquireWithId:request:reply:",0,true),
            ("updateWithId:request:reply:",0,false),("updateWithId:request:reply:",1,false),
            ("invalidateWithId:reply:",0,false),("snapshotWithId:reply:",0,false),("snapshotWithId:reply:",0,true),
            ("provideSettingsViewModelsWithContentTypes:reply:",0,false),("provideSettingsViewModelsWithContentTypes:reply:",0,true),
            ("selectedChoicesDidChangeFor:reply:",0,false),("isChoiceDownloadedWith:reply:",0,false),("isChoiceDownloadedWith:reply:",0,true),
            ("handleNotificationWithNamed:reply:",0,false),
            ("addChoiceRequestWithChoiceRequest:onBehalfOfProcess:reply:",0,false),("addChoiceRequestWithChoiceRequest:onBehalfOfProcess:reply:",1,false),("addChoiceRequestWithChoiceRequest:onBehalfOfProcess:reply:",0,true),
            ("removeChoiceRequestWithChoiceRequest:reply:",0,false),("invokeContextMenuActionWithMenuItemID:groupItemID:reply:",0,false),("invokeContextMenuActionWithMenuItemID:groupItemID:reply:",1,false),
            ("downloadWithChoiceID:reply:",0,false),("pauseDownloadFor:reply:",0,false),("cancelDownloadFor:reply:",0,false),("resumeDownloadFor:reply:",0,false),("removeDownloadFor:reply:",0,false),
            ("migrateSelectedChoiceFor:reply:",0,false),("migrateSelectedChoiceFor:reply:",0,true),("migrateFrom:to:reply:",0,false),("migrateFrom:to:reply:",1,false),
            ("skipShuffledContentWithId:reply:",0,false),("canSkipShuffledContentWithId:reply:",0,false),("handleDebugRequestFor:reply:",0,false),("handleDebugRequestFor:reply:",0,true)
        ]
        for (name, index, reply) in selectors { exported.setClasses(classes, for: NSSelectorFromString(name), argumentIndex: index, ofReply: reply) }
        connection.exportedInterface = exported
        connection.remoteObjectInterface = NSXPCInterface(with: (any WallpaperExtensionProxyXPCProtocol).self)
        let handler = GWWallpaperHandler()
        connection.exportedObject = handler
        let owner = handler.owner
        connection.invalidationHandler = {
            Task { @MainActor in GWSurfaces.shared.release(owner: owner) }
        }
        connection.interruptionHandler = {
            Task { @MainActor in GWSurfaces.shared.release(owner: owner) }
        }
        connection.resume()
        return true
    }
}
