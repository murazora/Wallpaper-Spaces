import SwiftUI
import class SpacesRenderer.SceneSurface

struct WallpaperSample {
    let wallpaper: WEWallpaper
    let temporary: Bool
}

enum SceneResources {
    static func validate(_ item: WEWallpaper) throws {
        guard item.isScene, let media = item.media else { throw WorkshopError.invalidProject }
        if media.pathExtension.lowercased() == "pkg" {
            guard let name = WEWallpaper.relative(item.project.file),
                  SceneSurface.validates(package: media, fileName: name) else {
                throw WorkshopError("场景包中缺少可读取的场景文件。")
            }
        } else {
            guard let size = try media.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size < 64 * 1024 * 1024,
                  (try? JSONSerialization.jsonObject(with: Data(contentsOf: media))) is [String: Any]
            else { throw WorkshopError.invalidProject }
        }
    }

    @MainActor static var available: Bool { SceneSurface.hasAssets }

    @MainActor static func install(from staging: URL) throws {
        let files = FileManager.default
        let source = staging.appendingPathComponent("assets", isDirectory: true)
        let destination = SceneSurface.assets
        guard !available else { return }
        guard ["shaders", "materials", "effects"].allSatisfy({ name in
            let url = source.appendingPathComponent(name)
            return (try? files.contentsOfDirectory(atPath: url.path).isEmpty) == false
        }) else { throw WorkshopError("Steam 返回的场景素材不完整，请重新下载。") }
        guard !files.fileExists(atPath: destination.path) else {
            throw WorkshopError("共用素材目录已存在且不完整，未覆盖现有文件。")
        }
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: source, to: destination)
    }
}

private struct SceneWallpaperView: NSViewRepresentable {
    let item: WEWallpaper
    let playing: Bool
    @Binding var rendered: Bool?
    func makeNSView(context: Context) -> SceneSurface {
        SceneSurface(frame: NSRect(x: 0, y: 0, width: 720, height: 405),
                     directory: item.wallpaperDirectory) { rendered = $0 }
    }
    func updateNSView(_ view: SceneSurface, context: Context) {
        view.update(rate: playing ? 1 : 0, volume: 0)
    }
    static func dismantleNSView(_ view: SceneSurface, coordinator: ()) { view.stop() }
}

/// A separate window lets AppKit present CAMetalLayer directly. macOS 26 can
/// composite an attached SwiftUI sheet as a black rectangle over a live GPU surface.
@MainActor final class WallpaperSampleWindow: NSWindow, NSWindowDelegate {
    private var onClose: (() -> Void)?

    init(preview: WallpaperSample, onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 514),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = preview.wallpaper.isScene ? "场景预览" : "视频预览"
        contentMinSize = NSSize(width: 460, height: 320)
        collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
        isReleasedWhenClosed = false
        isRestorable = false
        delegate = self
        contentView = NSHostingView(rootView: WallpaperSampleContent(preview: preview) { [weak self] in self?.close() })
        center()
    }

    func windowWillClose(_ notification: Notification) {
        contentView = nil
        let completion = onClose
        onClose = nil
        completion?()
    }
}

private struct VideoSample: NSViewRepresentable {
    let url: URL
    let playing: Bool
    @Binding var rendered: Bool?

    func makeNSView(context: Context) -> VideoWallpaperView {
        let view = VideoWallpaperView(frame: CGRect(x: 0, y: 0, width: 720, height: 405), url: url,
                                      onReady: { rendered = true }, onFailure: { rendered = false })
        view.frameVideo(.fit)
        return view
    }
    func updateNSView(_ view: VideoWallpaperView, context: Context) {
        view.video.update(rate: playing ? 1 : 0, volume: 0)
    }
    static func dismantleNSView(_ view: VideoWallpaperView, coordinator: ()) {
        view.video.update(rate: 0, volume: 0)
    }
}

private struct WallpaperSampleContent: View {
    let preview: WallpaperSample
    let dismiss: () -> Void
    @State private var rendered: Bool?
    @State private var playing = true
    @State private var minimized = false

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label(preview.wallpaper.title, systemImage: preview.wallpaper.isScene ? "square.3.layers.3d" : "film")
                    .font(.headline).lineLimit(1)
                Spacer()
                Label("静音预览", systemImage: "speaker.slash.fill").foregroundStyle(.secondary).fixedSize()
            }
            ZStack {
                Color.black
                if preview.wallpaper.isScene {
                    SceneWallpaperView(item: preview.wallpaper, playing: playing && !minimized, rendered: $rendered)
                } else if let url = preview.wallpaper.media {
                    VideoSample(url: url, playing: playing && !minimized, rendered: $rendered)
                }
                if rendered == nil {
                    ProgressView("正在加载…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                } else if rendered == false {
                    ContentUnavailableView("无法预览这张壁纸", systemImage: "exclamationmark.triangle",
                        description: Text("请检查媒体编码、场景依赖和项目文件。")).background(.regularMaterial)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                Button { playing.toggle() } label: {
                    Label(playing ? "暂停" : "继续", systemImage: playing ? "pause.fill" : "play.fill")
                }.keyboardShortcut(.space, modifiers: []).disabled(rendered != true)
                Text(preview.temporary ? "关闭后删除临时项目，保留共用素材" : "来自壁纸库")
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("关闭预览") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) {
            if $0.object is WallpaperSampleWindow { minimized = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) {
            if $0.object is WallpaperSampleWindow { minimized = false }
        }
    }
}
