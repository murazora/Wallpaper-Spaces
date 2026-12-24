import AppKit
import MetalKit
import Foundation

/// The host keeps ownership of Spaces, windows and playback policy. One surface
/// owns one content generation. Expensive parsing and texture work runs off-main.
@MainActor public final class SceneSurface: NSView {
    private var renderer: SceneMetalRenderer?
    private var loader: SceneContentLoader?
    private let viewport: MTKView
    private var load: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var rate: Float = 1
    private var volume: Float = 0
    private var finished = false
    private var stopped = false
    private var ready: ((Bool) -> Void)?
    private static let scriptStorage = SceneScriptStorage(directory: SceneScriptStorage.defaultDirectory)

    public static var assets: URL {
        AppStorageLocation.current.supportDirectory.appendingPathComponent("assets", isDirectory: true)
    }
    public static var hasAssets: Bool {
        let root = assets
        return ["shaders", "materials", "effects"].allSatisfy {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path, isDirectory: &isDirectory)
                && isDirectory.boolValue
        }
    }
    public nonisolated static func validates(package url: URL, fileName: String) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size < 2_147_483_647,
              let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let pkg = try? PKGParser(data: data),
              let scene = pkg.extractFile(named: fileName), !scene.isEmpty else { return false }
        return true
    }
    public init(frame: NSRect, directory: URL, ready: @escaping (Bool) -> Void) {
        viewport = MTKView(frame: CGRect(origin: .zero, size: frame.size), device: MTLCreateSystemDefaultDevice())
        self.ready = ready
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        viewport.autoresizingMask = [.width, .height]
        viewport.preferredFramesPerSecond = 30
        viewport.isPaused = true
        viewport.enableSetNeedsDisplay = false
        addSubview(viewport)
        let settings = SceneRenderSettings(GlobalSettings())
        load = Task { [weak self] in
            let parsed = await Task.detached(priority: .userInitiated) { () -> SceneContentLoader? in
                guard let project = try? WEProject.read(in: directory),
                      project.type.lowercased() == "scene",
                      !project.file.isEmpty, AssetPathResolver.sanitize(project.file) != nil else { return nil }
                let loader = SceneContentLoader(wallpaper: WEWallpaper(using: project, where: directory))
                loader.setRenderSettings(settings)
                return loader
            }.value
            guard let self, !Task.isCancelled, !stopped else { return }
            guard let parsed else { complete(false); return }
            loader = parsed
            parsed.setEmbeddedVideoRate(rate)
            parsed.contentAsync { [weak self] content in
                guard let self, !self.stopped else { return }
                guard let content, !content.layers.isEmpty || !content.particleSystems.isEmpty ||
                        !content.spatial.models.isEmpty || content.scripts != nil else {
                    self.complete(false)
                    return
                }
                let services = SceneScriptServices(prelude: .load(), storage: Self.scriptStorage, media: SilentMediaSession(),
                                                   spectrum: { .silent })
                guard let renderer = SceneMetalRenderer(view: self.viewport, scriptServices: services) else {
                    self.complete(false)
                    return
                }
                self.renderer = renderer
                renderer.renderSettings = settings
                renderer.sounds.setTarget(level: self.volume, audible: self.rate > 0 && self.volume > 0)
                renderer.playbackRate = { [weak self] in Double(self?.rate ?? 0) }
                renderer.setContent(content)
                self.watchFirstFrame()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func watchFirstFrame() {
        timer = Task { [weak self] in
            for n in 0..<600 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, !stopped, let renderer else { return }
                if renderer.hasCompleteFrame || (n > 65 && renderer.hasContent && renderer.lastCommandBuffer != nil) {
                    let hasImage = !renderer.layers.isEmpty || !renderer.particleSystems.isEmpty || !renderer.spatial.models.isEmpty
                    complete(hasImage)
                    return
                }
            }
            self?.complete(false)
        }
    }
    private func complete(_ success: Bool) {
        guard !finished, !stopped else { return }
        finished = true
        timer?.cancel()
        viewport.isPaused = rate <= 0 || !success
        let callback = ready
        ready = nil
        callback?(success)
    }
    public func setFrameRate(_ fps: Int) {
        guard !stopped else { return }
        let limit = max(1, min(fps, 60))
        if viewport.preferredFramesPerSecond != limit { viewport.preferredFramesPerSecond = limit }
    }
    public func update(rate: Float, volume: Float) {
        guard !stopped else { return }
        if self.rate != rate { loader?.setEmbeddedVideoRate(rate) }
        self.rate = rate
        self.volume = volume
        renderer?.sounds.setTarget(level: volume, audible: rate > 0 && volume > 0)
        if finished { viewport.isPaused = rate <= 0 }
    }
    public func stop() {
        guard !stopped else { return }
        stopped = true
        ready = nil
        timer?.cancel()
        load?.cancel()
        viewport.isPaused = true
        viewport.delegate = nil
        loader?.setEmbeddedVideoRate(0)
        renderer?.setContent(nil)
        renderer = nil
        loader = nil
    }
}
