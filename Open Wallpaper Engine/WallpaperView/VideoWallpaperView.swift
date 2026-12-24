import AppKit
import AVFoundation

/// The entire content layer is the video, including the camera safe area.
/// There is no second player or separately cropped menu bar strip.
final class VideoWallpaperView: NSView {
    let video: VideoWallpaperViewModel
    private var readyObservation: NSKeyValueObservation?

    init(frame: NSRect, url: URL, onReady: (() -> Void)? = nil, onFailure: @escaping () -> Void) {
        video = VideoWallpaperViewModel(url: url, onFailure: onFailure)
        super.init(frame: frame)
        let videoLayer = AVPlayerLayer(player: video.player)
        videoLayer.backgroundColor = NSColor.black.cgColor
        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.frame = bounds
        videoLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer = videoLayer
        wantsLayer = true
        autoresizingMask = [.width, .height]
        readyObservation = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                if let onReady { onReady() } else { self.window?.alphaValue = 1 }
            }
        }
    }
    func frameVideo(_ framing: VideoFraming) {
        guard let videoLayer = layer as? AVPlayerLayer else { return }
        let value: AVLayerVideoGravity = switch framing {
        case .fill: .resizeAspectFill
        case .fit: .resizeAspect
        case .stretch: .resize
        }
        if videoLayer.videoGravity != value { videoLayer.videoGravity = value }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
