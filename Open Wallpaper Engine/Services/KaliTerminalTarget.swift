import AppKit
import AVFoundation
import Combine
import ImageIO
import UniformTypeIdentifiers

/// One explicit destination for all Kali Live windows. There is deliberately
/// no desktop ID, reconciliation callback, saved assignment or launch action.
@MainActor final class KaliTerminalTarget: ObservableObject {
    enum Feedback: Equatable {
        case idle, sending, sent(String), cleared, failure(String)
    }

    typealias Delivery = @MainActor (URL?) async throws -> Void
    @Published private(set) var feedback: Feedback = .idle
    private let deliver: Delivery
    private var pending: Task<Void, Never>?
    private let debounce: Duration

    init(debounce: Duration = .milliseconds(240), deliver: @escaping Delivery = { url in
        if let url { try await KaliTerminalBridge.set(url) }
        else { try await KaliTerminalBridge.off() }
    }) {
        self.debounce = debounce
        self.deliver = deliver
    }

    func send(_ item: WEWallpaper) { submit(.wallpaper(item)) }
    func send(file: URL) { submit(.file(file)) }
    func clear() { submit(.off) }

    private func submit(_ request: KaliMedia.Request) {
        let previous = pending
        previous?.cancel()
        feedback = .sending
        // Supersede work that has not reached Launch Services. If a previous
        // open is already in flight, serialize the next one behind it.
        pending = Task { [weak self, deliver, debounce] in
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                try await Task.sleep(for: debounce)
                let scoped = request.externalFile
                let granted = scoped?.startAccessingSecurityScopedResource() == true
                defer { if granted { scoped?.stopAccessingSecurityScopedResource() } }
                let media = try await KaliMedia.prepare(request)
                try Task.checkCancellation()
                try await deliver(media?.url)
                guard !Task.isCancelled else { return }
                self?.feedback = media.map { .sent($0.label) } ?? .cleared
            } catch {
                guard !Task.isCancelled else { return }
                let description = (error as? LocalizedError)?.errorDescription
                self?.feedback = .failure(description ?? "无法交给 Kali Live。请检查接收程序后重试。")
            }
            self?.pending = nil
        }
    }
}

/// Resolve a fresh project manifest on the worker executor. Never give a
/// browser, a project package, or a Workshop proxy to the file receiver.
struct KaliMedia {
    enum Request {
        case wallpaper(WEWallpaper), file(URL), off

        var externalFile: URL? {
            if case .file(let url) = self { return url }
            return nil
        }
    }

    enum Problem: LocalizedError {
        case changed, unreadable, preview, format, movie
        var errorDescription: String? {
            switch self {
            case .changed: return "壁纸已更改，请刷新壁纸库。"
            case .unreadable: return "无法读取本地文件，请重新选择。"
            case .preview: return "缺少可用的本地预览图。"
            case .format: return "请选择 PNG、JPEG、HEIC、GIF 或兼容的视频。"
            case .movie: return "请选择可播放的 MP4、MOV 或 M4V 视频。"
            }
        }
    }

    let url: URL
    let label: String
    static let movieExtensions: Set<String> = ["mp4", "mov", "m4v"]
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif"]
    static let contentTypes = imageExtensions.union(movieExtensions).sorted().compactMap {
        UTType(filenameExtension: $0)
    }

    private static func readable(_ url: URL) -> Bool {
        guard url.isFileURL, !url.hasDirectoryPath,
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              (values.fileSize ?? 0) > 0 else { return false }
        return FileManager.default.isReadableFile(atPath: url.path)
    }

    static func prepare(_ input: Request) async throws -> Self? {
        try Task.checkCancellation()
        let file: URL
        let title: String
        switch input {
        case .off: return nil
        case .file(let url):
            file = url
            title = url.lastPathComponent
        case .wallpaper(let item):
            guard item.wallpaperDirectory.isFileURL, !item.project.file.isEmpty,
                  let current = WEWallpaper.read(item.wallpaperDirectory),
                  current.project.file == item.project.file, current.project.type == item.project.type,
                  current.project.preview == item.project.preview else { throw Problem.changed }
            if current.isScene || current.isWeb {
                guard let preview = current.previewURL, readable(preview) else { throw Problem.preview }
                // Keep real animated GIFs. For other preview formats, including
                // WebP and mislabeled thumbnails, export a single local still.
                if isImage(preview) { return Self(url: preview, label: current.title + "（预览图）") }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KaliTerminalFrames", isDirectory: true)
                guard let poster = MenuPoster(wallpaper: current, in: folder) else { throw Problem.preview }
                do { try await poster.prepare() } catch { throw Problem.preview }
                // open() may return before the receiver has read the file.
                // Only prune older exports from this dedicated temporary folder.
                pruneExports(in: folder, except: poster.output)
                return Self(url: poster.output, label: current.title + "（静帧）")
            }
            guard let source = current.media else { throw Problem.unreadable }
            file = source
            title = current.title
        }
        guard readable(file) else { throw Problem.unreadable }
        if movieExtensions.contains(file.pathExtension.lowercased()) {
            let asset = AVURLAsset(url: file)
            guard (try? await asset.load(.isPlayable)) == true,
                  let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty
            else { throw Problem.movie }
        } else if !isImage(file) {
            throw Problem.format
        }
        return Self(url: file, label: title)
    }

    private static func isImage(_ file: URL) -> Bool {
        let ext = file.pathExtension.lowercased()
        guard imageExtensions.contains(ext),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let actual = CGImageSourceGetType(source) as String?,
              let expected = UTType(filenameExtension: ext),
              actual == expected.identifier, CGImageSourceGetCount(source) > 0 else { return false }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 48]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) != nil
    }

    private static func pruneExports(in folder: URL, except current: URL) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for file in files where file != current && file.lastPathComponent.hasPrefix("frame-") && file.pathExtension == "jpg" {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date.timeIntervalSinceNow < -3600, readable(file) else { continue }
            try? fm.removeItem(at: file)
        }
    }
}
