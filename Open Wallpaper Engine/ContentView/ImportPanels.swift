import AppKit
import AVFoundation
import UniformTypeIdentifiers

extension AppDelegate {
    @objc func openImportFromFolderPanel() {
        guard let window = mainWindowController.window, !contentViewModel.isImporting else { return }
        if !window.isVisible { openMainWindow() }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.movie, .folder]
        panel.allowsMultipleSelection = true
        panel.message = "选择视频文件，或包含 project.json 的壁纸文件夹。"
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { Task { @MainActor in self?.importWallpapers(panel.urls) } }
        }
    }

    @MainActor func importWallpapers(_ urls: [URL]) {
        guard !contentViewModel.isImporting else { return }
        contentViewModel.isImporting = true
        Task {
            var problems = [String]()
            var last: String?
            for url in urls {
                do { last = try await WallpaperImporter.copy(url) }
                catch { problems.append("\(url.lastPathComponent) · \(error.localizedDescription)") }
            }
            wallpaperViewModel.refreshLibrary()
            if let last, let imported = wallpaperViewModel.library.first(where:{ $0.folder == last }) {
                contentViewModel.reveal(imported,in:wallpaperViewModel)
            }
            if !problems.isEmpty { wallpaperViewModel.notice = problems.joined(separator: "\n") }
            contentViewModel.isImporting = false
        }
    }
}

enum WallpaperImporter {
    enum ImportError: LocalizedError {
        case invalid
        var errorDescription: String? { "无法读取视频或壁纸项目，请检查 project.json 和媒体文件。" }
    }

    private static func validateTree(_ directory: URL) throws {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey,.isDirectoryKey,.isRegularFileKey]
        var complete = true
        guard let tree = FileManager.default.enumerator(at:directory, includingPropertiesForKeys:Array(keys),
                                                       errorHandler:{ _,_ in complete = false; return false }) else {
            throw ImportError.invalid
        }
        for case let child as URL in tree {
            let values = try child.resourceValues(forKeys:keys)
            guard values.isSymbolicLink == false, values.isDirectory == true || values.isRegularFile == true else {
                throw ImportError.invalid
            }
        }
        guard complete else { throw ImportError.invalid }
    }

    private static func playableVideo(_ url: URL) async throws -> AVURLAsset {
        let asset = AVURLAsset(url:url)
        guard try await asset.load(.isPlayable), try await !asset.loadTracks(withMediaType:.video).isEmpty else {
            throw ImportError.invalid
        }
        return asset
    }

    static func copy(_ source: URL) async throws -> String {
        let fm = FileManager.default
        let granted = source.startAccessingSecurityScopedResource()
        defer { if granted { source.stopAccessingSecurityScopedResource() } }
        let directory = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        let info = try source.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isRegularFileKey])
        let isFolder = info.isDirectory == true
        guard source.isFileURL, info.isSymbolicLink == false, isFolder || info.isRegularFile == true else {
            throw ImportError.invalid
        }
        let base = isFolder ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        guard !base.isEmpty, !base.hasPrefix("."), base != "/" else { throw ImportError.invalid }
        if isFolder {
            guard let item = WEWallpaper.read(source), item.media != nil else { throw ImportError.invalid }
            try validateTree(source)
            try fm.copyItem(at: source, to: temp)
            try validateTree(temp)
            guard let copy = WEWallpaper.read(temp), let media = copy.media else { throw ImportError.invalid }
            if copy.isScene { try SceneResources.validate(copy) }
            else if !copy.isWeb { _ = try await playableVideo(media) }
        } else {
            let asset = try await playableVideo(source)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 540)
            let (image, _) = try await generator.image(at: .zero)
            guard let preview = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]) else {
                throw ImportError.invalid
            }
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            let video = "wallpaper." + source.pathExtension
            try fm.copyItem(at: source, to: temp.appendingPathComponent(video))
            let item = WEProject(file: video, preview: "preview.jpg", title: base, type: "video")
            try preview.write(to: temp.appendingPathComponent(item.preview))
            try JSONEncoder().encode(item).write(to: temp.appendingPathComponent("project.json"))
        }
        guard let checked = WEWallpaper.read(temp), checked.media != nil else { throw ImportError.invalid }
        var name = base
        var n = 2
        while fm.fileExists(atPath: directory.appendingPathComponent(name).path) {
            name = "\(base) \(n)"
            n += 1
        }
        try fm.moveItem(at: temp, to: directory.appendingPathComponent(name, isDirectory: true))
        return name
    }
}
