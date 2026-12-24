import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

/// A single poster per source revision. A steady image gives WindowServer the
/// palette for its own menu-bar highlights without turning every frame into a
/// new system wallpaper (or filling WallpaperAgent's disk cache).
struct MenuPoster: Equatable {
    let source: URL
    let video: Bool
    let output: URL

    init?(wallpaper: WEWallpaper, in root: URL) {
        let video = !wallpaper.isWeb && !wallpaper.isScene
        guard let source = video ? wallpaper.media : wallpaper.previewURL,
              let attrs = try? source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = attrs.fileSize, size > 0 else { return nil }
        let description = "v1|\(video)|\(source.path)|\(size)|\(attrs.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        let key = SHA256.hash(data: Data(description.utf8)).map { String(format: "%02x", $0) }.joined()
        self.source = source
        self.video = video
        output = root.appendingPathComponent("frame-\(key).jpg")
    }

    func prepare() async throws {
        try Task.checkCancellation()
        if Self.isImage(output) { return }
        let image: CGImage
        if video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 3840, height: 3840)
            // The first frame can be a black lead-in. Prefer an early frame
            // and still support clips shorter than a second.
            if let pair = try? await generator.image(at: CMTime(seconds: 0.75, preferredTimescale: 600)) {
                image = pair.image
            } else {
                image = try await generator.image(at: .zero).image
            }
        } else {
            let settings: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3840
            ]
            guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let poster = CGImageSourceCreateThumbnailAtIndex(input, 0, settings as CFDictionary)
            else { throw CocoaError(.fileReadCorruptFile) }
            image = poster
        }
        try Task.checkCancellation()
        let data = NSMutableData()
        guard image.width > 1, image.height > 1,
              let encoder = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { throw CocoaError(.fileWriteUnknown) }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (data as Data).write(to: output, options: .atomic)
    }

    static func isImage(_ url: URL) -> Bool {
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let s = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return false }
        return (info[kCGImagePropertyPixelWidth] as? Int ?? 0) > 1 && (info[kCGImagePropertyPixelHeight] as? Int ?? 0) > 1
    }
}
