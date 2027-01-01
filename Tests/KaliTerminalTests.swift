import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// This spy replaces the real user-wide receiver in every workflow test.
@MainActor final class TestTerminalReceiver {
    var messages = [URL?]()
    var failNext = false
    lazy var target = KaliTerminalTarget(debounce: .milliseconds(30)) { [weak self] url in
        guard let self else { return }
        if failNext {
            failNext = false
            throw KaliTerminalBridge.BridgeError.receiverNotFound
        }
        messages.append(url)
    }
}

extension WorkflowTests {
    @MainActor static func verifyTerminal(player: WallpaperViewModel, receiver: TestTerminalReceiver,
                                         first: WEWallpaper, second: WEWallpaper) async throws {
        func verify(_ condition: Bool, _ label: String) throws {
            guard condition else { throw Failure(description: "terminal: " + label) }
            print("ok terminal", label)
            fflush(stdout)
        }
        let target = receiver.target
        func settled() async throws {
            for _ in 0..<250 {
                if target.feedback != .sending { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw Failure(description: "terminal did not settle")
        }
        func decode(_ provider: NSItemProvider) async throws -> KaliDrop {
            try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadTransferable(type: KaliDrop.self) { continuation.resume(with: $0) }
            }
        }
        try verify(receiver.messages.isEmpty && target.feedback == .idle,
                   "launch, profiles, restore, rotation, selection and undo do not send")
        if !player.support.kaliTerminal {
            try verify(!player.sendToTerminal(first) && receiver.messages.isEmpty,
                       "macOS 13 does not enable the macOS 14 receiver")
            return
        }
        let before = player.assignments
        for invalid in [4, 101] {
            do {
                try await KaliTerminalBridge.setOpacity(invalid)
                throw Failure(description: "out of range opacity")
            } catch KaliTerminalBridge.BridgeError.invalidOpacity {}
        }
        try verify(receiver.messages.isEmpty, "rejects out-of-range opacity without sending any media")
        let chosen = player.selectedFolder
        let activity = player.activity
        let targets = player.targets
        let previousUndo = player.undoManager.undoActionName
        let firstURL = first.media!, secondURL = second.media!
        try verify(player.sendToTerminal(first), "context command accepts the clicked library item")
        try await settled()
        try verify(receiver.messages == [firstURL] && target.feedback == .sent(first.title),
                   "passes the original movie, not the library thumbnail")
        player.sendToTerminal(first)
        player.sendToTerminal(second)
        player.sendToTerminal(first)
        try await settled()
        try verify(receiver.messages == [firstURL,firstURL], "coalesces rapid choices and permits same-path refresh")

        let drag = WallpaperDrag(discover: { DesktopLayout() }, showDropPanels: false)
        var desktopCalls = 0
        let provider = drag.legacyProvider(item: second, player: player) { _ in desktopCalls += 1 }
        guard case .library(let ticket) = try await decode(provider) else {
            throw Failure(description: "internal terminal transfer")
        }
        drag.finish()
        try verify(!drag.receiveForTerminal([ticket,ticket], player: player) &&
                   drag.receiveForTerminal([ticket], player: player) &&
                   !drag.receive([ticket], target: .desktop("stale"), player: player) &&
                   !drag.receiveForTerminal([ticket], player: player), "one-use private drop with no available desktop")
        try await settled()
        try verify(receiver.messages.last == secondURL && receiver.messages.count == 3 && desktopCalls == 0,
                   "installed Workshop drag does not invoke its desktop callback")
        let proxy = WEWallpaper(using: WEProject(file:"", preview:"proxy.jpg", title:"Remote", type:"video"),
                                where: WorkshopItem.cache)
        let remote = drag.legacyProvider(item: proxy, player: player) { _ in desktopCalls += 1 }
        guard case .library(let remoteTicket) = try await decode(remote) else {
            throw Failure(description: "remote ticket")
        }
        try verify(!drag.receiveForTerminal([remoteTicket], player:player) && desktopCalls == 0 &&
                   receiver.messages.count == 3 && player.notice != nil, "uninstalled Workshop item never downloads")
        player.notice = nil

        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Terminal-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at:folder) }
        let jpg = folder.appendingPathComponent("月亮 ' 蜂蜜 $(echo) \".jpg")
        try TestPattern.poster(jpg, variant: 2)
        let fileProvider = NSItemProvider()
        fileProvider.register(jpg)
        guard case .file(let url) = try await decode(fileProvider) else { throw Failure(description: "file drop") }
        target.send(file: url)
        try await settled()
        try verify(receiver.messages.last == jpg, "a file URL with spaces, quotes and Unicode stays one URL")
        try verify(player.assignments == before && player.activity == activity && player.targets == targets &&
                   player.selectedFolder == chosen && previousUndo == player.undoManager.undoActionName,
                   "no desktop, selection, favorite, undo or history changes")

        let unsafe = folder.appendingPathComponent("off.kalibg")
        try Data("kali-background-v1 off".utf8).write(to: unsafe)
        let brokenMovie = folder.appendingPathComponent("invalid.mp4")
        try Data("broken".utf8).write(to: brokenMovie)
        let link = folder.appendingPathComponent("linked.jpg")
        try fm.createSymbolicLink(at: link, withDestinationURL: jpg)
        for bad in [unsafe, folder, link, brokenMovie, folder.appendingPathComponent("missing.png"),
                    URL(string:"https://example.invalid/test.mp4")!] {
            target.send(file: bad)
            try await settled()
            guard case .failure = target.feedback else { throw Failure(description: "unsafe input") }
        }
        try verify(receiver.messages.count == 4, "bad movies, links, folders, command files and remote URLs are rejected")
        guard let source = CGImageSourceCreateWithURL(jpg as CFURL, nil),
              let frame = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure(description: "poster") }
        let animated = folder.appendingPathComponent("preview.GIF")
        guard let encoder = CGImageDestinationCreateWithURL(animated as CFURL, UTType.gif.identifier as CFString, 2, nil)
        else { throw Failure(description: "GIF encoder") }
        CGImageDestinationAddImage(encoder, frame, nil)
        CGImageDestinationAddImage(encoder, frame, nil)
        try verify(CGImageDestinationFinalize(encoder), "creates animated media fixture")
        let gif = try await KaliMedia.prepare(.file(animated))
        try verify(gif?.url == animated, "preserves the original GIF rather than handing off its first frame")
        let poster = folder.appendingPathComponent("preview.data")
        try fm.copyItem(at: jpg, to: poster)
        let preview = WEProject(file:"scene.json", preview:poster.lastPathComponent, title:"Scene", type:"scene")
        try JSONEncoder().encode(preview).write(to: folder.appendingPathComponent("project.json"))
        let exported = try await KaliMedia.prepare(.wallpaper(WEWallpaper(using:preview, where:folder)))
        guard let still = exported?.url, still.pathExtension == "jpg",
              still.deletingLastPathComponent().lastPathComponent == "KaliTerminalFrames"
        else { throw Failure(description:"static conversion") }
        try verify(MenuPoster.isImage(still), "exports an unsupported preview name as a readable still")
        try fm.removeItem(at:still)
        for kind in ["scene","web"] {
            let project = WEProject(file: kind == "scene" ? "scene.json" : "index.html",
                                    preview: jpg.lastPathComponent, title:"Fixture", type:kind)
            let manifest = folder.appendingPathComponent("project.json")
            try JSONEncoder().encode(project).write(to: manifest)
            let local = WEWallpaper(using: project, where: folder)
            let prepared = try await KaliMedia.prepare(.wallpaper(local))
            try verify(prepared?.url == jpg, kind + " hands off a local image without running or sending the project")
            var invalid = project
            invalid.preview = "../preview.jpg"
            try JSONEncoder().encode(invalid).write(to:manifest)
            do {
                _ = try await KaliMedia.prepare(.wallpaper(local))
                throw Failure(description:"stale project")
            } catch KaliMedia.Problem.changed {}
            do {
                _ = try await KaliMedia.prepare(.wallpaper(WEWallpaper(using:invalid, where:folder)))
                throw Failure(description:"preview path escapes")
            } catch KaliMedia.Problem.preview {}
        }

        receiver.failNext = true
        target.send(file: jpg)
        try await settled()
        try verify(target.feedback == .failure("找不到 KaliBackdrop 接收程序。") && receiver.messages.count == 4,
                   "unavailable receiver is reported without changing the last request")
        player.sendToTerminal(second)
        target.clear()
        try await settled()
        try verify(receiver.messages == [firstURL,firstURL,secondURL,jpg,nil] && target.feedback == .cleared &&
                   player.assignments == before && player.targets == targets, "off supersedes pending work and leaves desktops alone")
        player.synchronize()
        try await Task.sleep(for: .milliseconds(70))
        try verify(receiver.messages.count == 5, "desktop polling does not reapply a cleared background")
    }
}
