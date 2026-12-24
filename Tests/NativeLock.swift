import AppKit
import AVFoundation
import IOSurface

/// Request shapes are local Swift fixtures. This host never locks the Mac or
/// installs itself as an extension, and sees only its own generated files.
private struct Presentation {
    let presentationMode: String
    var activityState = "active"
    var isPreview = false
    var directDisplayID: UInt32 = CGMainDisplayID()
    let size = CGSize(width:720,height:480)
    let scaleFactor: CGFloat = 1
}

@main struct NativeLockTest {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            Task { @MainActor in
                do { try await run(); print("ALL NATIVE WALLPAPER TESTS PASSED"); exit(0) }
                catch { print("FAILED",error); exit(1) }
            }
        }
        app.run()
    }

    struct Failure: Error { let reason: String }
    @MainActor static func run() async throws {
        func check(_ ok: Bool, _ label: String) throws {
            guard ok else { throw Failure(reason:label) }
            print("ok",label); fflush(stdout)
        }
        func wait(_ label: String, _ evaluate: () -> Bool) async throws {
            for _ in 0..<110 {
                if evaluate() { try check(true,label); return }
                try await Task.sleep(for:.milliseconds(55))
            }
            throw Failure(reason:label)
        }
        let producer = "local.openwallpaperengine.lockproducer"
        let consumer = "local.openwallpaperengine.locktests"
        guard let own = Bundle.main.bundleIdentifier, [consumer,producer].contains(own),
              NSHomeDirectory().contains(own + "/") else { exit(21) }
        if let name = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("LockHandoff.") }) {
            guard !name.contains("/"), !name.contains(".."),
                  let parent = LockScreenFeed.directory?.deletingLastPathComponent() else { exit(23) }
            let shared = parent.appendingPathComponent(name,isDirectory:true)
            guard LockScreenFeed.privateDirectory(shared) else { exit(24) }
            if own == producer {
                guard let uuid = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())?.takeRetainedValue() else { exit(25) }
                let display = CFUUIDCreateString(nil,uuid)! as String
                let name = "asset-" + String(repeating:"9",count:64) + ".mp4"
                let output = shared.appendingPathComponent(name)
                let index = shared.appendingPathComponent(LockScreenFeed.index)
                try await TestPattern.write(output)
                try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:output.path)
                let feed = LockScreenFeed(process:getpid(),displays:[display:.init(file:name,framing:"fill")])
                try JSONEncoder().encode(feed).write(to:index,options:.atomic)
                try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:index.path)
                print("PRODUCER READY"); fflush(stdout)
                for _ in 0..<240 {
                    try await Task.sleep(for:.milliseconds(100))
                    if !FileManager.default.fileExists(atPath:index.path) { return }
                }
                throw Failure(reason:"no consumer acknowledgement")
            }
            let remote = try LockSurface(request: GWRequest(Presentation(presentationMode:"locked")),directory:shared)
            defer { remote.stop() }
            try await wait("movie from a separate sandbox, verified owner and display") {
                (remote.video?.frameCount ?? 0) >= 3
            }
            let probe = shared.appendingPathComponent("write-not-allowed")
            try check((try? Data([0]).write(to:probe)) == nil, "provider has read-only handoff access")
        }
        guard own == consumer else { exit(26) }
        let library = dlopen("/System/Library/PrivateFrameworks/WallpaperExtensionKit.framework/WallpaperExtensionKit",RTLD_NOW | RTLD_LOCAL)
        try check(library != nil,"load system wallpaper runtime")
        guard let settings = GWSettingsResponse() else { throw Failure(reason:"WallpaperSettingsViewModelsXPC") }
        try check(GWXPCObjectRoundTrip(settings,3),"send desktop-only choices through anonymous XPC")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        guard let screen = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())?.takeRetainedValue() else { exit(22) }
        let id = CFUUIDCreateString(nil,screen)! as String
        let file = "asset-" + String(repeating:"e",count:64) + ".mp4"
        let poster = "asset-" + String(repeating:"b",count:64) + ".jpg"
        let video = dir.appendingPathComponent(file)
        try await TestPattern.write(video)
        try TestPattern.poster(dir.appendingPathComponent(poster),variant:0)
        for name in [file,poster] {
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:dir.appendingPathComponent(name).path)
        }
        func stage(_ name: String, target: String? = nil) throws {
            let feed = LockScreenFeed(process:getpid(),displays:[target ?? id:.init(file:name,framing:"fit")])
            let index = dir.appendingPathComponent(LockScreenFeed.index)
            try JSONEncoder().encode(feed).write(to:index,options:.atomic)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:index.path)
        }
        try stage(file)
        try check(LockScreenFeed.read(dir)?.resolve(id,in:dir)?.0.file == file,"private staged movie")
        let surface = try LockSurface(request:GWRequest(Presentation(presentationMode:"default")),directory:dir)
        defer { surface.stop() }
        guard let context = createRemoteContextXPC(contextId:surface.context.contextId) else { throw Failure(reason:"remote context") }
        try check(GWXPCObjectRoundTrip(context,3),"real remote context transported over XPC")
        try check(surface.video == nil,"no duplicate desktop decoder")
        let initial = await surface.readySnapshot()
        try check(initial.map { GWXPCObjectRoundTrip($0,3) } == true,"snapshot waits for the movie poster")
        struct Partial { let presentationMode: String? }
        try check(GWRequest(Partial(presentationMode:"locked")).locked &&
                  GWRequest(Partial(presentationMode:nil)).mode == nil,"optional presentation modes")
        surface.sessionDidChange(locked:true)
        try await wait("session lock can reuse a desktop context") { (surface.video?.frameCount ?? 0) > 1 }
        surface.update(GWRequest(Presentation(presentationMode:"idle")))
        try check(surface.video == nil,"session change leaves the idle surface alone")
        surface.update(GWRequest(Presentation(presentationMode:"locked",isPreview:true)))
        try check(surface.video == nil,"no session playback in wallpaper settings")
        surface.update(GWRequest(Presentation(presentationMode:"locked")))
        surface.sessionDidChange(locked:false)
        try check(surface.video == nil,"session unlock stops a stale lock context")
        let locked = GWRequest(Presentation(presentationMode:"locked"))
        surface.update(locked)
        try await wait("silent native loop spans two seconds of source frames") { (surface.video?.frameCount ?? 0) >= 33 }
        try check(surface.video?.player.isMuted == true && surface.video?.player.volume == 0 &&
                  surface.video?.player.preventsDisplaySleepDuringVideoPlayback == false,"no audio and no sleep assertion")
        guard let snapshot = surface.snapshot() else { throw Failure(reason:"rendered snapshot") }
        try check(GWXPCObjectRoundTrip(snapshot,3),"IOSurface snapshot over XPC")
        let released = { [weak old = surface.video?.player] in old == nil }
        surface.setSleeping(true)
        try await wait("sleep releases locked player",released)
        surface.setSleeping(false)
        try await wait("wake resumes only the locked surface") { (surface.video?.frameCount ?? 0) > 1 }
        surface.update(GWRequest(Presentation(presentationMode:"idle")))
        try check(surface.video == nil,"screen saver slot is untouched")
        surface.update(GWRequest(Presentation(presentationMode:"locked",activityState:"suspended")))
        try check(surface.video == nil,"suspended surface stays inactive")
        surface.update(locked)
        try await wait("lock again") { (surface.video?.frameCount ?? 0) > 1 }
        surface.update(GWRequest(Presentation(presentationMode:"default")))
        try check(surface.video == nil,"unlock releases player")
        try stage(poster)
        surface.update(locked)
        try check(surface.video == nil && surface.snapshot() != nil,"static scene poster")
        try stage(file,target:UUID().uuidString)
        surface.reload()
        try check(surface.video == nil,"never play a different monitor's movie")
        try stage("../" + file)
        try check(LockScreenFeed.read(dir)?.resolve(id,in:dir) == nil,"reject path traversal")
        surface.stop()
        surface.update(locked)
        try check(surface.video == nil && surface.snapshot() == nil,"invalidated context cannot start again")
    }
}
