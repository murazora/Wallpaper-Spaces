import SwiftUI
import AVFoundation

@main
struct WorkflowTests {
    struct Failure: LocalizedError {
        let description: String
        var errorDescription: String? { description }
    }

    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let id = "local.openwallpaperengine.workflowtests"
        guard Bundle.main.bundleIdentifier == id, NSHomeDirectory().contains("/\(id)/"),
              Bundle.main.object(forInfoDictionaryKey: "SyntheticWorkflowFixture") as? Bool == true else { exit(20) }
        do {
            try await run(id)
            print("ALL WORKFLOWS PASSED")
        } catch {
            print("FAILED", error.localizedDescription)
            exit(1)
        }
    }

    @MainActor static func run(_ suite: String) async throws {
        func check(_ value: Bool, _ name: String) throws {
            guard value else { throw Failure(description: name) }
            print("ok", name)
            fflush(stdout)
        }
        func wait(_ name: String, _ predicate: () -> Bool) async throws {
            for _ in 0..<150 {
                if predicate() { try check(true, name); return }
                try await Task.sleep(for: .milliseconds(75))
            }
            throw Failure(description: name)
        }
        let defaults = UserDefaults.standard
        defaults.removePersistentDomain(forName: suite)
        let fm = FileManager.default
        let library = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        let names = ["海边的灯塔", "白夜 · Aurora", "春山", "深蓝时刻", "傍晚的公园", "月亮湾", "清晨的湖面", "落日余晖"]
        let generated = names.indices.map { "Sample-\($0)" } + (1...7).map { "Steam-900000\($0)" }
        func clean() {
            for name in generated {
                let directory = library.appendingPathComponent(name)
                if fm.fileExists(atPath: directory.path) { try? fm.removeItem(at: directory) }
            }
        }
        clean()
        defer { clean(); defaults.removePersistentDomain(forName: suite) }
        let movie = library.appendingPathComponent("Sample-0/test.mp4")
        for i in names.indices {
            let dir = library.appendingPathComponent("Sample-\(i)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if i == 0 { try await TestPattern.write(movie) }
            else { try fm.copyItem(at: movie, to: dir.appendingPathComponent("test.mp4")) }
            try TestPattern.poster(dir.appendingPathComponent("preview.jpg"), variant: i)
            let record = WEProject(contentrating:"Everyone", file:"test.mp4", preview:"preview.jpg",
                                   tags:["Everyone","Nature"], title:names[i], type:"Video")
            try JSONEncoder().encode(record).write(to: dir.appendingPathComponent("project.json"))
        }
        let testIDs = (0..<3).map { _ in UUID().uuidString }
        let layout = DesktopLayout(spaces:testIDs.enumerated().map { index, id in
            DesktopSpace(id:id, number:index + 1, displayIDs:["offline-test-display"], isCurrent:index == 0)
        })
        let a = testIDs[0], b = testIDs[1], c = testIDs[2]
        let support = DesktopSupport(version: CommandLine.arguments.contains("--legacy") ? 13 : 26,
                                     includesProvider: true)
        let receiver = TestTerminalReceiver()
        let player = WallpaperViewModel(support: support, terminal: receiver.target, discover: { layout })
        AppDelegate.shared.wallpaperViewModel = player
        player.start()
        let workshop = WorkshopModel(displayPreview: { _ in })
        defer { workshop.stop(); player.stop() }
        try check(player.library.count == names.count && player.layout == layout &&
                  player.assignments.folders.isEmpty && !player.menuBarSync.enabled, "isolated fresh library")
        let first = player.library.first { $0.folder == "Sample-0" }!
        let second = player.library.first { $0.folder == "Sample-1" }!
        try verifyScheduling(layout: layout, support: support, first: first, second: second)
        // Exercise the actual pre-Tahoe provider and Transferable decoder.
        // The display and targets are synthetic. No system window is created.
        var dropLayout = layout
        let drag = WallpaperDrag(discover: { dropLayout }, showDropPanels: false)
        var destinations = [String]()
        func legacyTicket() async throws -> WallpaperTicket {
            let provider = drag.legacyProvider(item: first, player: player) { destinations.append($0) }
            guard !provider.hasItemConformingToTypeIdentifier("public.file-url"),
                  !provider.hasItemConformingToTypeIdentifier("public.utf8-plain-text") else {
                throw Failure(description: "legacy provider exposed file or title")
            }
            return try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadTransferable(type: WallpaperTicket.self) { result in
                    continuation.resume(with: result)
                }
            }
        }
        let stale = try await legacyTicket()
        let ticket = try await legacyTicket()
        try check(stale != ticket && !drag.receive([stale], target: .desktop(b), player: player),
                  "a second drag revokes the first process-private ticket")
        try check(drag.receive([ticket], target: .desktop(b), player: player) &&
                  destinations == [b] && drag.candidate == nil, "legacy drop onto a desktop preview")
        try check(!drag.receive([ticket], target: .desktop(c), player: player),
                  "legacy drop tickets cannot be replayed")
        let direct = try await legacyTicket()
        drag.finish()
        try check(drag.receive([direct], target: .display("offline-test-display"), player: player) &&
                  destinations == [b, a], "legacy display drop accepts delayed transfer after release")
        let changed = try await legacyTicket()
        dropLayout = DesktopLayout()
        try check(!drag.receive([changed], target: .desktop(c), player: player) && destinations == [b, a] &&
                  player.assignments.folders.isEmpty, "removed desktop never receives a legacy drop")
        player.notice = nil
        let thumb = first.previewURL!
        let small = await LibraryThumbnails.shared.decode(thumb)
        let cached = await LibraryThumbnails.shared.decode(thumb)
        try check(small != nil && cached === small, "thumbnails are reused across views")
        let browser = AppDelegate.shared.contentViewModel
        browser.section = .favorites
        browser.query = "unmatched"
        browser.filters.ratings = .everyone
        browser.reveal(second,in:player)
        try check(browser.section == .all && browser.query.isEmpty && player.selectedFolder == second.folder &&
                  browser.filters.ratings == .everyone, "show in library preserves the age filter")
        browser.filters.ratings = []
        browser.reveal(first,in:player)
        try check(player.selectedFolder == second.folder && player.notice != nil, "a filtered project stays hidden")
        player.notice = nil
        browser.filters = .libraryDefaults
        try await verifyImport(movie:movie,library:library)
        player.apply(first, to: [a,b])
        player.apply(second, to: [b])
        let intent = player.intent(for: [b])
        player.restore([b])
        player.undoManager.undo()
        try check(player.assignments.folders == [a:first.folder,b:second.folder] &&
                  !player.isCurrent(intent), "undo and stale A-B-A requests")
        player.undoManager.redo()
        try check(player.assignments.folders == [a:first.folder], "redo restore")
        player.undoManager.undo()
        player.toggleFavorite(first.folder)
        player.toggleFavorite(second.folder)
        player.configure(a) { $0.muted = true; $0.framing = .fit }
        player.playRate = 1.5
        player.playVolume = 0.24
        player.playVolume = 0
        player.playRate = 0
        try check(player.startRotation([first.folder,second.folder,"Sample-2"], seconds: 60, shuffled: false,
                                       on: [a,b]), "attach two independent rotations")
        let later = Date().addingTimeInterval(120)
        let beforeTimer = player.assignments
        player.synchronize(now:later)
        try check(player.assignments == beforeTimer, "global pause holds rotations")
        player.configure(a) { $0.paused = true }
        player.playRate = player.lastRate
        player.synchronize(now:later)
        try check(player.assignments.folders == [a:first.folder,b:"Sample-2"], "individual pause leaves other timers active")
        player.configure(a) { $0.paused = false }
        player.synchronize(now:later)
        player.synchronize(now:later)
        try check(player.assignments.folders == [a:second.folder,b:"Sample-2"], "one transition upon resuming")
        player.advance([a,b], backwards:true)
        player.playRate = 0
        player.advance([a])
        player.apply(first,to:[b])
        try check(player.assignments.folders == [a:second.folder,b:first.folder] && player.assignments.rotations.count == 1, "scope switch and direct assignment")
        player.undoManager.undo()
        let relaunched = WallpaperViewModel(discover: { layout })
        try check(relaunched.assignments.rotations.count == 2 && relaunched.activity == player.activity &&
                  relaunched.playback(for:a).muted && relaunched.lastRate == 1.5 && relaunched.lastVolume == 0.24,
                  "favorites, rotations, playback and last nonzero settings survive restart")
        player.playRate = 1
        player.stopRotation([b])
        player.configure(a) { $0.muted = false }
        player.selectedFolder = first.folder
        try check(player.saveProfile(named:" 工作 ", targets:[a,c]) == nil &&
                  player.saveProfile(named:"工作", targets:[b]) != nil &&
                  player.saveProfile(named:"新配置", targets:[]) != nil, "save only named desktop selections")
        let profile = player.profiles[0]
        try check(DesktopProfile.load(from:defaults) == [profile] && profile.name == "工作" &&
                  profile.selection[c]?.folder == nil, "profile with system wallpaper persists")
        player.configure(a) { $0.muted = true; $0.framing = .stretch }
        player.apply(first,to:[a,c])
        let untouched = player.assignments.folders[b]
        try check(player.applyProfile(profile.id) == nil && player.assignments.folders[c] == nil &&
                  player.assignments.rotations[a] != nil && player.assignments.folders[b] == untouched &&
                  player.playback(for:a).framing == .fit && !player.playback(for:a).muted, "profile restores only its targets and controls")
        player.undoManager.undo()
        try check(player.assignments.folders[c] == first.folder && player.playback(for:a).muted &&
                  player.playback(for:a).framing == .stretch && player.assignments.rotations[a] == nil,
                  "single undo restores previous desktop profile")
        player.undoManager.redo()
        let noMedia = library.appendingPathComponent("Sample-2/test.mp4")
        let hidden = noMedia.deletingLastPathComponent().appendingPathComponent("absent.mp4")
        try fm.moveItem(at:noMedia, to:hidden)
        let beforeFailure = player.assignments
        try check(player.applyProfile(profile.id) != nil && player.assignments == beforeFailure, "unavailable profile is never partially applied")
        try fm.moveItem(at:hidden, to:noMedia)
        let delegate = AppDelegate.shared
        delegate.setMainMenu()
        let statusImage = StatusArtwork.image()
        try check(statusImage.isTemplate && statusImage.size == NSSize(width: 18, height: 18)
                  && statusImage.tiffRepresentation?.isEmpty == false,
                  "menu icon renders at status-bar size and follows system appearance")
        let dock = delegate.applicationDockMenu(NSApp)!
        try check(dock.item(withTitle: "暂停一段时间")?.submenu?.items.map(\.tag) == [15, 30, 60, 120],
                  "Dock exposes all temporary pause durations")
        try check(dock.item(withTitle:"桌面方案")?.submenu?.items.first?.title == "工作 · 桌面 1、3",
                  "quick switch in Dock menu")
        try check(dock.items.contains { $0.title == "菜单栏选中颜色跟随壁纸" } == player.menuBarSync.available &&
                  dock.items.compactMap(\.submenu).first?.items.contains { $0.title == "下一张" } == true, "Dock menu mirrors available user actions")
        try check(dock.items.contains { $0.title == "锁屏跟随桌面…" } == support.lockScreen,
                  "the Dock advertises lock screens only with a supported provider")
        try await checkPresentation(player: player, first: first, layout: layout)
        try await verifyTerminal(player: player, receiver: receiver, first: first, second: second)
        player.removeProfile(profile.id)
        try check(DesktopProfile.load(from:defaults).isEmpty && player.assignments.folders[c] == nil &&
                  player.assignments.rotations[a] != nil, "removing a profile keeps playback")
        let posterRoot = fm.temporaryDirectory.appendingPathComponent("Poster-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: posterRoot) }
        let poster = MenuPoster(wallpaper:first, in:posterRoot)!
        try await poster.prepare()
        let stamp = try poster.output.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        try await poster.prepare()
        let newStamp = try poster.output.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        try check(stamp == newStamp && MenuPoster.isImage(poster.output), "poster generation and cache reuse")
        var ready: Bool?
        var view: VideoWallpaperView? = VideoWallpaperView(frame: CGRect(x:0,y:0,width:320,height:180), url: movie,
                                                           onReady: { ready = true }, onFailure: { ready = false })
        let released = { [weak video = view?.video] in video == nil }
        view?.video.update(rate: 1, volume: 0)
        view?.frameVideo(.fit)
        try await wait("AVFoundation produces video frames") { ready == true }
        try check((view?.layer as? AVPlayerLayer)?.videoGravity == .resizeAspect &&
                  view?.video.player.isMuted == true, "silent preview and fit")
        view?.frameVideo(.stretch)
        view?.video.update(rate: 0, volume: 0)
        try check((view?.layer as? AVPlayerLayer)?.videoGravity == .resize && view?.video.player.rate == 0, "stretch and pause")
        view = nil
        try await wait("release video looper", released)
        workshop.presentLocal(first, player: player)
        try check(workshop.preview?.title == "视频预览" && player.assignments.folders[c] == nil, "local preview leaves desktops untouched")
        workshop.preview?.close()
        try check(workshop.preview == nil, "close preview releases window")
        // The fake pipe is the only helper in this network-disabled test app.
        workshop.signIn(SteamLogin(accountName:"fixture", refreshToken:"OFFLINE_TEST"))
        try await wait("offline pipe responds") {
            workshop.loginProblem != nil || (workshop.connected && !workshop.loading)
        }
        try check(workshop.connected && workshop.items.count == 7,
                  "offline Workshop query (\(workshop.items.count) projects, \(workshop.loginProblem ?? workshop.problem ?? "ok"))")
        workshop.choose(.subscriptions)
        try await wait("offline subscriptions") { !workshop.loading && workshop.items.count == 7 }
        workshop.personalQuery = "Fixture 1"
        try check(workshop.filteredItems.count == 1, "personal-list search")
        workshop.choose(.favorites)
        try await wait("offline favorites") { !workshop.loading && workshop.filteredItems.count == 7 }
        if CommandLine.arguments.contains("--snapshots") {
            let panel = NSWindow(contentRect: .init(x:0,y:0,width:559,height:604),
                                 styleMask:[.titled], backing:.buffered, defer:false)
            panel.isReleasedWhenClosed = false
            workshop.showFilters = true
            panel.contentView = NSHostingView(rootView: WorkshopView(model:workshop, player:player)
                .environmentObject(WallpaperDrag()).environmentObject(workshop))
            try await render(panel, "workshop", .init(width:559,height:604))
            panel.close()
            workshop.showFilters = false
        }
        let files = workshop.items
        workshop.acquire(files[0], targets:[a,b], player: player)
        workshop.acquire(files[1], targets:[b], player: player)
        workshop.acquire(files[1], player: player)
        workshop.acquire(files[2], player: player)
        try check(workshop.transfers.count == 3, "queue duplicate and separate downloads")
        workshop.removeWaiting(files[2].id)
        try await wait("serial import") { !workshop.busy && workshop.transfers.count == 0 }
        try check(player.assignments.folders == [a:files[0].folder,b:files[1].folder] &&
                  workshop.local(files[2],player) == nil, "last drag wins and removed job never published")
        workshop.acquire(files[2], targets:[a,b], player: player)
        player.apply(second,to:[b])
        player.apply(workshop.local(files[1], player)!, to:[b])
        try await wait("queued A-B-A download") { !workshop.busy }
        try check(player.assignments.folders == [a:files[2].folder,b:files[1].folder] &&
                  workshop.local(files[2], player) != nil, "only unmodified desktops receive an in-flight download")
        workshop.acquire(files[3], player: player, previewOnly:true)
        workshop.presentLocal(first, player:player)
        try check(workshop.preview == nil && player.notice != nil, "local preview cannot claim incoming temporary files")
        player.notice = nil
        try await wait("temporary remote video") { workshop.preview != nil }
        let previewRoot = fm.temporaryDirectory
        func temporaryCount() -> Int {
            ((try? fm.contentsOfDirectory(atPath: previewRoot.path)) ?? []).filter { $0.hasPrefix("SpacesTransfer-") }.count
        }
        try check(temporaryCount() == 1 && workshop.local(files[3], player) == nil, "preview stays out of library")
        workshop.preview?.close()
        try await wait("temporary file cleanup") { temporaryCount() == 0 }
        workshop.acquire(files[4], player: player)
        workshop.acquire(files[5], player: player)
        try await wait("continue after one failure") { !workshop.busy && workshop.transfers.failures.count == 1 }
        try check(workshop.local(files[5], player) != nil, "successful job following failed import")
        workshop.acquire(files[6], player: player)
        try await wait("transfer progress") { workshop.fraction > 0 }
        workshop.cancelDownload()
        try await wait("cancel and clean staging") { !workshop.busy && temporaryCount() == 0 }
        try check(workshop.local(files[6],player) == nil && player.assignments.folders[c] == nil,
                  "cancellation leaves desktop and library unchanged")
    }
}

extension WorkflowTests {
    static var snapshot: Bool { CommandLine.arguments.contains("--snapshots") }

    @MainActor static func checkPresentation(player: WallpaperViewModel, first: WEWallpaper,
                                             layout: DesktopLayout) async throws {
        let delegate = AppDelegate.shared
        delegate.mainWindowController = MainWindowController()
        delegate.setSettingsWindow()
        let library = delegate.mainWindowController.window!
        let settings = delegate.settingsWindow!
        let pages = delegate.toolbarDefaultItemIdentifiers(settings.toolbar!).map(\.rawValue)
        guard pages == (player.support.lockScreen
            ? ["performance","general","lock","storage","about"]
            : ["performance","general","storage","about"]) else { throw Failure(description: "settings page availability") }
        print("ok settings keep storage and about tabs when lock screen is hidden")
        guard library.delegate === delegate.mainWindowController,
              delegate.mainWindowController.windowWillReturnUndoManager(library) === player.undoManager else {
            throw Failure(description:"undo routing")
        }
        guard library.undoManager === player.undoManager, player.undoManager.canUndo,
              library.tryToPerform(Selector(("undo:")), with:nil), player.undoManager.canRedo,
              library.tryToPerform(Selector(("redo:")), with:nil) else {
            throw Failure(description:"AppKit undo and redo actions")
        }
        print("ok AppKit responder chain undo and redo")
        let browser = delegate.contentViewModel
        browser.query = "aurora"
        delegate.mainWindowController.selectAll(nil)
        guard browser.selection.active && browser.selection.folders == ["Sample-1"] else {
            throw Failure(description: "select filtered wallpapers")
        }
        browser.selection.end()
        browser.query = ""
        browser.workshopVisible = true
        delegate.mainWindowController.selectAll(nil)
        guard !browser.selection.active else { throw Failure(description: "Workshop Select All") }
        browser.workshopVisible = false
        print("ok Select All uses filtered results and leaves the Workshop untouched")
        try await render(library, "library", .init(width:1060,height:686))
        if snapshot {
            library.appearance = NSAppearance(named:.darkAqua)
            try await render(library, "dark", .init(width:1060,height:686))
            library.appearance = NSAppearance(named:.aqua)
            browser.isFilterReveal = true
            try await render(library, "compact", .init(width:900,height:604))
            browser.isFilterReveal = false
            let oldRate = player.playRate
            player.terminalEnabled = false
            try await render(library, "standard", .init(width:1060,height:686))
            browser.selection.selectAll(["Sample-0","Sample-1","Sample-3"])
            browser.query = "type:视频"
            try await render(library, "batch", .init(width:1060,height:686))
            player.pause(for: .halfHour)
            _ = player.saveGroup(name:"深夜和清晨的城市风景", including: Set(player.library.map(\.folder)))
            browser.groupID = player.groups.last?.id
            library.appearance = NSAppearance(named:.darkAqua)
            try await render(library, "batch-small", .init(width:900,height:604))
            library.appearance = NSAppearance(named:.aqua)
            browser.selection.end()
            browser.query = ""
            browser.groupID = nil
            if let group = player.groups.last { player.removeGroup(group.id) }
            player.playRate = oldRate
            player.terminalEnabled = true
            let editor = RotationEditorRequest(targets:layout.current, initial:["Sample-0","Sample-1","Sample-2"],
                                               seconds:900, shuffled:false, replacing:false)
            let window = NSWindow(contentRect: .init(x:0,y:0,width:758,height:502),
                                  styleMask:[.titled], backing:.buffered, defer:false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: RotationEditor(request:editor,player:player,browser:delegate.contentViewModel))
            try await render(window, "rotation", .init(width:758,height:502))
            window.contentView = NSHostingView(rootView: ProfileEditor(request:.init(targets:layout.ids), player:player))
            try await render(window, "profiles", .init(width:520,height:426))
            if let work = player.profiles.first {
                let day = Date()
                let examples = [
                    DesktopSchedule(minute: 9 * 60, days: DesktopSchedule.workdays, targets: work.targets, action: .profile(work.id)),
                    DesktopSchedule(minute: 18 * 60, days: DesktopSchedule.everyday, targets: layout.current, action: .wallpaper("Sample-7")),
                    DesktopSchedule(minute: 23 * 60, days: DesktopSchedule.everyday, targets: layout.current, action: .system)
                ]
                for entry in examples {
                    if let error = player.saveSchedule(entry, now: day) { throw Failure(description: error) }
                }
                let morning = Calendar.current.date(bySettingHour: 6, minute: 45, second: 0, of: day)!
                window.contentView = NSHostingView(rootView: ScheduleEditor(player:player, candidate:first.folder, now:morning)
                    .environment(\.controlActiveState, .key))
                try await render(window, "schedule", .init(width:596,height:510))
                window.appearance = NSAppearance(named:.darkAqua)
                try await render(window, "schedule-dark", .init(width:596,height:510))
                for entry in examples { player.removeSchedule(entry.id) }
            }
            window.close()
        }
        for i in 0...4 where i != 2 || player.support.lockScreen {
            delegate.globalSettingsViewModel.selection = i
            try await render(settings, "settings-\(i)", .init(width:540,height:530))
        }
        library.close()
        settings.close()
        print("ok", "main and settings view layouts")
    }

    static func verifyImport(movie: URL, library: URL) async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:folder) }
        let item = WEProject(file:"film.mp4",preview:"",title:"Fixture",type:"video")
        try JSONEncoder().encode(item).write(to:folder.appendingPathComponent("project.json"))
        let media = folder.appendingPathComponent("film.mp4")
        let destination = library.appendingPathComponent(folder.lastPathComponent)
        guard !fm.fileExists(atPath:destination.path) else { throw Failure(description:"import destination collision") }
        defer { try? fm.removeItem(at:destination) }
        try Data([0,1,2]).write(to:media)
        guard (try? await WallpaperImporter.copy(folder)) == nil, !fm.fileExists(atPath:destination.path) else {
            throw Failure(description:"corrupt project committed")
        }
        try fm.removeItem(at:media)
        try fm.copyItem(at:movie,to:media)
        let link = folder.appendingPathComponent("art")
        try fm.createSymbolicLink(at:link,withDestinationURL:movie)
        guard (try? await WallpaperImporter.copy(folder)) == nil, !fm.fileExists(atPath:destination.path) else {
            throw Failure(description:"linked project committed")
        }
        try fm.removeItem(at:link)
        let name = try await WallpaperImporter.copy(folder)
        guard name == folder.lastPathComponent, WEWallpaper.read(destination)?.media != nil else {
            throw Failure(description:"playable import was lost")
        }
        print("ok staged imports reject invalid video and links, accept playable media")
    }

    @MainActor static func render(_ window: NSWindow, _ name: String, _ size: NSSize) async throws {
        window.setContentSize(size)
        guard let content = window.contentView else { throw Failure(description: "hosting \(name)") }
        content.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(snapshot ? 380 : 60))
        content.layoutSubtreeIfNeeded()
        guard content.bounds.width >= size.width-1 && content.bounds.height >= size.height-1 else {
            throw Failure(description:"window size \(name)")
        }
        if snapshot {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("UI-Samples")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories:true)
            let scale = CommandLine.arguments.contains("--retina") ? 2 : 1
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,
                pixelsWide:Int(content.bounds.width) * scale, pixelsHigh:Int(content.bounds.height) * scale,
                bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
                colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0) else {
                throw Failure(description:"bitmap \(name)")
            }
            bitmap.size = content.bounds.size
            content.cacheDisplay(in:content.bounds, to:bitmap)
            let url = dir.appendingPathComponent(name + ".png")
            guard let flat = NSBitmapImageRep(bitmapDataPlanes:nil,
                pixelsWide:Int(content.bounds.width) * scale, pixelsHigh:Int(content.bounds.height) * scale,
                bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
                colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0),
                  let context = NSGraphicsContext(bitmapImageRep:flat) else {
                throw Failure(description:"composite \(name)")
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                content.bounds.fill()
                _ = bitmap.draw(in:content.bounds, from:.zero, operation:.sourceOver,
                                fraction:1, respectFlipped:false, hints:nil)
            }
            NSGraphicsContext.restoreGraphicsState()
            try flat.representation(using:.png, properties:[:])?.write(to:url)
            print("SNAPSHOT",url.path)
        }
    }
}
