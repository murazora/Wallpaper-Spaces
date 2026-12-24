import AppKit
import class SpacesRenderer.SceneSurface

final class WallpaperWindow: NSWindow {
    let folder: String
    let source: URL
    let token = UUID()
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Never allow AppKit to constrain the top edge to visibleFrame.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    init(screen: NSScreen, wallpaper: WEWallpaper, url: URL, failure: @escaping (UUID) -> Void) {
        folder = wallpaper.folder
        source = url
        let rect = screen.frame
        super.init(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        // One window only on the Space where it was created. Other desktops
        // must reveal their own wallpaper throughout Mission Control swipes.
        level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        collectionBehavior = [.stationary, .ignoresCycle]
        animationBehavior = .none
        hasShadow = false
        canHide = false
        isMovable = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        isRestorable = false
        backgroundColor = .clear
        isOpaque = false
        let bounds = NSRect(origin: .zero, size: rect.size)
        let failed = { [token] in failure(token) }
        if wallpaper.isWeb {
            contentView = WebWallpaperView(frame: bounds, url: url, directory: wallpaper.wallpaperDirectory, onFailure: failed)
        } else if wallpaper.isScene {
            alphaValue = 0.01
            contentView = SceneSurface(frame: bounds, directory: wallpaper.wallpaperDirectory) { [weak self] ok in
                if ok { self?.alphaValue = 1 } else { failed() }
            }
        } else {
            alphaValue = 0
            contentView = VideoWallpaperView(frame: bounds, url: url, onFailure: failed)
        }
        setFrame(rect, display: true)
        orderFrontRegardless()
    }

    func play(rate: Float, volume: Float, framing: VideoFraming = .fill, fps: Int = 30) {
        if let scene = contentView as? SceneSurface {
            scene.setFrameRate(fps)
            scene.update(rate: rate, volume: volume)
        } else if let view = contentView as? VideoWallpaperView {
            view.frameVideo(framing)
            view.video.update(rate: rate, volume: volume)
        }
    }

    func dispose() {
        play(rate: 0, volume: 0)
        (contentView as? SceneSurface)?.stop()
        (contentView as? WebWallpaperView)?.stopLoading()
        orderOut(nil)
        contentView = nil
        close()
    }
}
