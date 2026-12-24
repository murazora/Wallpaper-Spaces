import AppKit
import AVFoundation
import IOSurface
import QuartzCore

/// A remote wallpaper layer rendered by macOS. There is no lock window,
/// password field, input event handler or screen saver in this extension.
@MainActor
final class LockSurface {
    let context: CAContext
    private let root = CALayer()
    private let picture = CALayer()
    private var request: GWRequest
    private let directory: URL?
    private var source: URL?
    private var framing = "fill"
    private var poster: CGImage?
    private var imageTask: Task<Void,Never>?
    private(set) var video: LockVideo?
    private var asleep = false
    private var ended = false
    private var observers = [NSObjectProtocol]()
    private var locked = false
    private var sessionLocked = false
    private var sessionTokens = [NSObjectProtocol]()

    init(request: GWRequest, directory: URL? = LockScreenFeed.directory) throws {
        guard CAContext.responds(to:NSSelectorFromString("remoteContext")) else {
            throw GWError(20,"System wallpaper context unavailable")
        }
        let options = request.displayID.map { ["displayId":$0] } ?? [:]
        let value = options.isEmpty ? CAContext.remoteContext() : CAContext.remoteContext(withOptions:options)
        guard let remote = value as? CAContext, remote.contextId != 0 else {
            throw GWError(21,"Could not create a system wallpaper context")
        }
        context = remote
        self.request = request
        self.directory = directory
        locked = request.locked
        root.backgroundColor = NSColor.black.cgColor
        root.addSublayer(picture)
        context.layer = root
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, sleeping) in [(NSWorkspace.screensDidSleepNotification,true), (NSWorkspace.screensDidWakeNotification,false)] {
            observers.append(workspace.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.setSleeping(sleeping) }
            })
        }
        let distributed = DistributedNotificationCenter.default()
        sessionTokens.append(distributed.addObserver(
            forName:Notification.Name(LockScreenFeed.didChange),object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.reload() }
            })
        #if !LOCK_DIAGNOSTICS
        // Some hosts keep the same desktop context throughout a transition.
        // A notification is only a reason to re-read the real session state.
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            sessionTokens.append(distributed.addObserver(forName:Notification.Name(name),object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.sessionDidChange(locked: Self.sessionIsLocked()) }
            })
        }
        sessionLocked = Self.sessionIsLocked()
        #endif
        update(request)
    }

    private static func sessionIsLocked() -> Bool {
        (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    func sessionDidChange(locked value: Bool) {
        guard !ended else { return }
        sessionLocked = value
        if !value { locked = false }
        reload()
    }

    private func selection() -> (LockScreenFeed.Slot,URL)? {
        guard let directory, let feed = LockScreenFeed.read(directory) else { return nil }
        #if LOCK_DIAGNOSTICS
        let ownerID = feed.process == getpid() ? "local.openwallpaperengine.locktests" : "local.openwallpaperengine.lockproducer"
        #else
        let ownerID = "local.openwallpaperengine.desktops"
        #endif
        guard NSRunningApplication(processIdentifier:feed.process)?.bundleIdentifier == ownerID else { return nil }
        if let display = request.displayID, display != 0,
           let value = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue() {
            let id = CFUUIDCreateString(nil,value)! as String
            if let slot = feed.resolve(id,in:directory) { return slot }
            if !request.preview { return nil }
        }
        if feed.displays.count == 1, let id = feed.displays.keys.first { return feed.resolve(id,in:directory) }
        return nil
    }

    func reload() {
        guard !ended else { return }
        let item = selection()
        let candidate = item?.1 ?? URL(fileURLWithPath:"/System/Library/CoreServices/DefaultDesktop.heic")
        let gravity = item?.0.framing ?? "fill"
        if candidate != source || gravity != framing {
            video?.stop()
            video = nil
            source = candidate
            framing = gravity
            picture.contentsGravity = gravity == "stretch" ? .resize : gravity == "fit" ? .resizeAspect : .resizeAspectFill
            imageTask?.cancel()
            imageTask = nil
            if candidate.pathExtension == "jpg" || item == nil {
                poster = Self.image(candidate)
                picture.contents = poster
            } else {
                // Use an early frame for menu colour and static snapshots.
                // No second desktop movie player is kept running.
                poster = nil
                picture.contents = nil
                imageTask = Task { [weak self] in
                    let generator = AVAssetImageGenerator(asset:AVURLAsset(url:candidate))
                    generator.maximumSize = CGSize(width:3840,height:3840)
                    generator.appliesPreferredTrackTransform = true
                    let first = try? await generator.image(at:CMTime(seconds:0.75,preferredTimescale:600))
                    let image: CGImage?
                    if let first { image = first.image }
                    else { image = try? await generator.image(at:.zero).image }
                    guard let self, !ended, !Task.isCancelled, self.source == candidate else { return }
                    poster = image ?? Self.image(URL(fileURLWithPath:"/System/Library/CoreServices/DefaultDesktop.heic"))
                    picture.contents = poster
                    CATransaction.flush()
                }
            }
            GWLog("Source changed: \(item == nil ? "system" : (candidate.pathExtension == "jpg" ? "still" : "movie"))")
        }
        reconcile()
    }

    private static func image(_ file: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(file as CFURL,nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:3840
        ] as CFDictionary)
    }

    func update(_ next: GWRequest) {
        guard !ended else { return }
        if next.mode != nil { locked = next.locked }
        request = next.inheritingGeometry(from:request)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = CGRect(origin:.zero,size:request.size)
        root.contentsScale = request.scale
        picture.frame = root.bounds
        video?.resize(root.bounds.size)
        CATransaction.commit()
        reload()
        CATransaction.flush()
    }

    func setSleeping(_ value: Bool) {
        guard !ended else { return }
        asleep = value
        if value { reconcile() } else { reload() }
    }

    private func reconcile() {
        guard !ended, locked || (sessionLocked && request.allowsSessionLock), request.active, !request.preview, !asleep,
              let source, source.lastPathComponent.hasPrefix("asset-"), source.pathExtension != "jpg" else {
            video?.stop()
            video = nil
            return
        }
        guard video == nil else { return }
        do {
            let decoder = try LockVideo(video:source,framing:framing,parent:root)
            video = decoder
            decoder.start { [weak self, weak decoder] ok in
                guard let self, self.video === decoder else { return }
                if !ok { self.video = nil }
                GWLog(ok ? "Lock movie first frame ready" : "Kept static wallpaper after media error")
            }
        } catch { GWLog("No remote video renderer. Keeping static wallpaper.") }
    }

    /// The host can request a snapshot immediately after acquire. Do not
    /// cache the system default while the first movie frame is being loaded.
    func readySnapshot() async -> AnyObject? {
        if poster == nil, let imageTask { await imageTask.value }
        return snapshot()
    }

    func snapshot() -> AnyObject? {
        guard !ended else { return nil }
        guard let image = poster ?? Self.image(URL(fileURLWithPath:"/System/Library/CoreServices/DefaultDesktop.heic")) else { return nil }
        let ratio = min(1, 1920 / max(1, max(request.size.width,request.size.height)))
        let width = max(2,Int(request.size.width * ratio))
        let height = max(2,Int(request.size.height * ratio))
        let props: [IOSurfacePropertyKey:any Sendable] = [.width:width,.height:height,.bytesPerElement:4,.pixelFormat:0x42475241]
        guard let surface = IOSurface(properties:props) else { return nil }
        surface.lock(options:[],seed:nil)
        defer { surface.unlock(options:[],seed:nil) }
        guard let cg = CGContext(data:surface.baseAddress,width:width,height:height,bitsPerComponent:8,
            bytesPerRow:surface.bytesPerRow,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let area = CGRect(x:0,y:0,width:width,height:height)
        cg.setFillColor(CGColor(gray:0,alpha:1))
        cg.fill(area)
        let x = area.width / CGFloat(image.width), y = area.height / CGFloat(image.height)
        let scale = framing == "fit" ? min(x,y) : max(x,y)
        let w = CGFloat(image.width)*scale, h = CGFloat(image.height)*scale
        let target = CGRect(x:area.midX-w/2, y:area.midY-h/2, width:w, height:h)
        cg.draw(image,in:framing == "stretch" ? area : target)
        return createSnapshotXPC(surface:surface)
    }

    func stop() {
        guard !ended else { return }
        ended = true
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        sessionTokens.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        sessionTokens.removeAll()
        imageTask?.cancel()
        imageTask = nil
        video?.stop()
        video = nil
        poster = nil
        picture.contents = nil
        context.layer = nil
        CATransaction.flush()
    }
}
