// Adapted for Wallpaper Spaces from Glimmer (MIT). See Licenses/ and README.md.
import AppKit
import AVFoundation
import CoreImage
import CoreMedia
import QuartzCore

/// The desktop already has its own high quality, independent engine. This
/// decoder only exists while the system requests the locked presentation.
@MainActor
final class LockVideo {
    let root = CALayer()
    let layer = AVSampleBufferDisplayLayer()
    private let backing = CALayer()
    private let imageContext = CIContext(options: [.cacheIntermediates: false])
    private let video: URL
    private(set) var player: AVQueuePlayer
    private var template: AVPlayerItem
    private var looper: AVPlayerLooper?
    private var output: AVPlayerItemVideoOutput?
    private weak var outputItem: AVPlayerItem?
    private var timer: Timer?
    private var startup: ((Bool) -> Void)?
    private var deadline = Date.distantPast
    private(set) var frameCount = 0
    private(set) var lastBuffer: CVPixelBuffer?
    private var stopped = false
    private var lastFrameTime = CACurrentMediaTime()
    private var recoveryAttempts = 0
    private var orientation = CGAffineTransform.identity

    init(video: URL, framing: String, parent: CALayer) throws {
        self.video = video
        template = AVPlayerItem(url: video)
        player = AVQueuePlayer()
        silence()
        guard GWUseRemoteVideoComposition(layer) else { throw GWError(22, "Unsupported video composition") }
        root.frame = parent.bounds
        root.contentsScale = parent.contentsScale
        layer.frame = root.bounds
        layer.videoGravity = framing == "stretch" ? .resize : framing == "fit" ? .resizeAspect : .resizeAspectFill
        backing.contentsGravity = framing == "stretch" ? .resize : framing == "fit" ? .resizeAspect : .resizeAspectFill
        root.addSublayer(backing)
        root.addSublayer(layer)
        parent.addSublayer(root)
        looper = AVPlayerLooper(player: player, templateItem: template)
        applyGeometry()
    }

    private func silence() {
        player.isMuted = true
        player.volume = 0
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
    }

    func resize(_ size: CGSize) {
        root.frame = CGRect(origin:.zero, size:size)
        applyGeometry()
    }

    func start(completion: @escaping (Bool) -> Void) {
        guard !stopped, startup == nil, timer == nil else { completion(false); return }
        startup = completion
        deadline = Date().addingTimeInterval(5)
        lastFrameTime = CACurrentMediaTime()
        player.play()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        Task { [weak self] in
            guard let self, let track = try? await self.template.asset.loadTracks(withMediaType: .video).first,
                  let transform = try? await track.load(.preferredTransform), !self.stopped else { return }
            self.orientation = transform
            self.applyGeometry()
        }
    }

    private func tick() {
        guard !stopped else { return }
        if let item = player.currentItem {
            if outputItem !== item {
                if let old = outputItem, let output { old.remove(output) }
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Int]()])
                item.add(output)
                self.output = output
                outputItem = item
            }
            if let output {
                let time = output.itemTime(forHostTime: CACurrentMediaTime())
                if output.hasNewPixelBuffer(forItemTime: time), let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
                    present(buffer)
                }
            }
        }
        if startup != nil && Date() > deadline {
            let callback = startup; startup = nil
            callback?(false)
            stop()
            return
        }
        // AVPlayer/VideoOutput can remain nominally ready after the media
        // services lose their decoder during a long sleep. Recover even when
        // no failure notification arrives, with bounded retries while visible.
        if startup == nil, CACurrentMediaTime() - lastFrameTime > 3, recoveryAttempts < 3 {
            recoveryAttempts += 1
            lastFrameTime = CACurrentMediaTime()
            holdLastFrame()
            restorePresentation()
            rebuildPlayer()
            player.play()
            GWLog("Restarting stalled lock decoder")
        }
    }

    @discardableResult
    private func enqueue(_ buffer: CVPixelBuffer) -> Bool {
        var description: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &description) == noErr,
              let description else { return false }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { return false }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
            let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dictionary, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if layer.sampleBufferRenderer.requiresFlushToResumeDecoding { layer.sampleBufferRenderer.flush() }
        guard layer.sampleBufferRenderer.isReadyForMoreMediaData else { return false }
        layer.sampleBufferRenderer.enqueue(sample)
        return true
    }

    private func present(_ buffer: CVPixelBuffer) {
        guard enqueue(buffer) else { return }
        lastBuffer = buffer
        lastFrameTime = CACurrentMediaTime()
        recoveryAttempts = 0
        frameCount += 1
        CATransaction.flush()
        if let callback = startup {
            startup = nil
            callback(true)
        }
    }

    private func holdLastFrame() {
        guard let lastBuffer, let image = imageContext.createCGImage(CIImage(cvPixelBuffer: lastBuffer),
            from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(lastBuffer), height: CVPixelBufferGetHeight(lastBuffer))) else { return }
        // A normal image backing survives a video-renderer flush. Capture only
        // at lifecycle transitions/recovery, never on the per-frame path.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        backing.contents = image
        CATransaction.commit(); CATransaction.flush()
    }

    private func restorePresentation() {
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        if let lastBuffer { enqueue(lastBuffer) }
        CATransaction.flush()
    }

    private func detachOutput() {
        if let output, let outputItem { outputItem.remove(output) }
        output = nil; outputItem = nil
    }

    private func rebuildPlayer() {
        player.pause()
        detachOutput()
        looper?.disableLooping()
        player.removeAllItems()
        template = AVPlayerItem(url: video)
        player = AVQueuePlayer()
        silence()
        looper = AVPlayerLooper(player: player, templateItem: template)
    }

    private func applyGeometry() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // AVPlayerItemVideoOutput pixels carry natural track orientation. Rotate the display
        // layer for quarter-turn tracks without stretching its aspect-fill content.
        let quarterTurn = abs(orientation.b) > 0.5 && abs(orientation.c) > 0.5
        for output in [backing, layer] {
            output.setAffineTransform(.identity)
            output.bounds = CGRect(origin: .zero, size: quarterTurn ? CGSize(width: root.bounds.height, height: root.bounds.width) : root.bounds.size)
            output.position = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
            output.setAffineTransform(CGAffineTransform(a: orientation.a, b: orientation.b, c: orientation.c, d: orientation.d, tx: 0, ty: 0))
        }
        CATransaction.commit()
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        timer?.invalidate(); timer = nil
        player.pause()
        detachOutput()
        looper?.disableLooping(); looper = nil
        player.removeAllItems()
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        layer.removeFromSuperlayer()
        root.removeFromSuperlayer()
        backing.contents = nil
        lastBuffer = nil
        let callback = startup; startup = nil
        callback?(false)
        CATransaction.flush()
    }

}
