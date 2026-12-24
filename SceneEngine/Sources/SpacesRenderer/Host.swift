import AppKit
import Foundation

enum OWELog {
    enum Category { case scene, shader, script, settings, audio, texture, library, workshop, perf, app, video, editor, ipc, web }
    static func info(_ c: Category, _ text: @autoclosure () -> String) {}
    static func error(_ c: Category, _ text: @autoclosure () -> String) {
        if ProcessInfo.processInfo.environment["SPACES_RENDER_DIAGNOSTICS"] == "1" {
            print("Scene renderer", c, text().prefix(380))
        }
    }
    static func debug(_ c: Category, _ text: @autoclosure () -> String) {}
}
enum AppBundleLayout {
    static var framework: Bundle { Bundle.main }
    static func playedVideo(for location: URL) -> URL { location }
}
struct AppStorageLocation {
    static let current = Self()
    static let environmentKey = "SPACES_SCENE_DIAGNOSTICS"
    let isolationTag: String? = nil
    let supportDirectory = FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0].appendingPathComponent("Scenes")
    let appCachesDirectory = FileManager.default.urls(for:.cachesDirectory, in:.userDomainMask)[0].appendingPathComponent("Scenes")
    var cachesDirectory: URL { appCachesDirectory }
}
extension UserDefaults {
    static var app: UserDefaults { .standard }
}
extension FileManager {
    var wallpapersDirectory: URL { urls(for: .documentDirectory, in: .userDomainMask)[0] }
}
enum WallpaperEngineAssets {
    static var directory: URL? {
        let url = AppStorageLocation.current.supportDirectory.appendingPathComponent("assets")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    static var searchDirectories: [URL] { [directory].compactMap { $0 } }
    static func locate(_ names: [String], in roots: [URL]) -> URL? {
        for root in roots {
            for name in names {
                if let url = AssetPathResolver.fileURL(name, in: root) { return url }
            }
        }
        return nil
    }
}
struct AppHostContext {
    static let current = Self()
    let isTestHost = false
}
final class SystemAudioCapture: @unchecked Sendable {
    let audioLevel: Double = 0
    let audioSpectrumSnapshot = AudioSpectrumSnapshot.silent
    let demand = AudioCaptureDemand { seconds, job in DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:job) }
    func recheckCapturePermission() {}
    func makeAudioSpectrumClock(publishes: Bool) -> AudioSpectrumClock {
        AudioSpectrumClock(feed: AudioSpectrumFeed(), publishes: publishes)
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
extension SceneTimelineClock {
    mutating func scrub(to seconds: Float) {
        if frameDuration > 0 { setFrame(seconds / frameDuration) }
    }
}
enum PlayInWindowWindow {
    static let identifier = NSUserInterfaceItemIdentifier("WallpaperSpaces.ScenePreview")
}
enum VideoMemoryWatch {
    static func isOutOfMemory(_ error: Error?) -> Bool {
        guard let error = error as? MTLCommandBufferError else { return false }
        return error.code == .outOfMemory || error.code == .memoryless
    }
}
enum AppRelauncher {
    static var helperExecutable: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SceneCompiler")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }
}
public func runSceneCompiler() -> Int32 { ShaderCompileHelperServer.run() }

extension Notification.Name { static let videoMemoryCommandBufferFailed = Notification.Name("WallpaperSpaces.metalFrameFailure") }
