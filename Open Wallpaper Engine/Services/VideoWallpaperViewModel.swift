import AVFoundation
import AppKit

/// A looper belongs to exactly one desktop/display pair. No end-of-item
/// broadcast can rewind a player belonging to a different Space.
final class VideoWallpaperViewModel {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var observation: NSKeyValueObservation?
    private var statusObservation: NSKeyValueObservation?

    init(url: URL, onFailure: @escaping () -> Void) {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        let loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        looper = loop
        observation = loop.observe(\.status, options: [.initial, .new]) { loop, _ in
            if loop.status == .failed { DispatchQueue.main.async { onFailure() } }
        }
        statusObservation = player.observe(\.status, options: [.initial, .new]) { player, _ in
            if player.status == .failed { DispatchQueue.main.async { onFailure() } }
        }
    }

    func update(rate: Float, volume: Float) {
        if player.isMuted != (volume <= 0) { player.isMuted = volume <= 0 }
        if player.volume != volume { player.volume = volume }
        if rate == 0 {
            if player.rate != 0 { player.pause() }
        }
        else if player.rate != rate { player.rate = rate }
    }

    deinit {
        observation?.invalidate()
        statusObservation?.invalidate()
        player.pause()
        looper?.disableLooping()
        player.removeAllItems()
    }
}
