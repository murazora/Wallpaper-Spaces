import AppKit
import Combine

/// Owns both the user's assignments and the selected *candidate* in the
/// library. Browsing the library alone must never replace a desktop.
@preconcurrency @MainActor final class WallpaperViewModel: ObservableObject {
    @Published private(set) var layout = DesktopLayout()
    @Published private(set) var assignments: DesktopAssignments
    @Published private(set) var library: [WEWallpaper] = []
    @Published private(set) var groups: [LibraryGroup]
    private(set) var libraryVersion = UUID()
    private var searchIndex = [String: LibrarySearch.Document]()
    @Published private(set) var failures: Set<String> = []
    @Published private(set) var activity: LibraryActivity
    @Published private(set) var desktopPlayback: [String: DesktopPlayback]
    @Published private(set) var profiles: [DesktopProfile]
    @Published private(set) var schedules: [DesktopSchedule]
    @Published private(set) var scheduleIssues: [UUID: String] = [:]
    @Published private(set) var resumeAt: Date?
    private var nextScheduleCheck: Date?
    private var scheduleZone: TimeZone?
    @Published var rotationEditor: RotationEditorRequest?
    @Published var selectedFolder: String?
    let undoManager = UndoManager()
    private var revisions: [String: UInt64] = [:]
    private var power: PowerSourceMonitor?
    private var usingBattery = false
    private var rules = PlaybackRules()
    private var previousFailures: [String: Set<String>] = [:]
    @Published var targets: Set<String> = []
    @Published var notice: String?
    @Published var pendingWeb: WebRequest?
    @Published var playRate: Float {
        didSet {
            if resumeAt != nil {
                resumeAt = nil
                defaults.removeObject(forKey: "TemporaryPauseUntil")
            }
            if playRate > 0 { lastRate = playRate; defaults.set(playRate, forKey: "LastVideoRate") }
            defaults.set(playRate, forKey: "VideoRate")
            updatePlayers()
        }
    }
    @Published var playVolume: Float {
        didSet {
            if playVolume > 0 { lastVolume = playVolume; defaults.set(playVolume, forKey: "LastVideoVolume") }
            defaults.set(playVolume, forKey: "VideoVolume")
            updatePlayers()
        }
    }
    var selected: WEWallpaper? { selectedFolder.flatMap { mediaByFolder[$0] } }
    var lastRate: Float = 1
    var lastVolume: Float = 0.5
    let support: DesktopSupport
    let menuBarSync: MenuBarSync
    let lockScreen: LockScreenMirror
    let terminal: KaliTerminalTarget
    private let detectTerminal: () -> Bool
    @Published private(set) var terminalInstalled: Bool
    @Published var terminalEnabled: Bool {
        didSet { defaults.set(terminalEnabled, forKey: "ShowTerminalTarget") }
    }
    var showTerminal: Bool { terminalInstalled && terminalEnabled }
    private let defaults: UserDefaults
    private let discover: () -> DesktopLayout
    private var windows: [WindowID: WallpaperWindow] = [:]
    private var tokens = Set<AnyCancellable>()
    private var delayed: DispatchWorkItem?
    private var sleepReasons = Set<String>()
    private var isAsleep: Bool { !sleepReasons.isEmpty }
    private var started = false
    private var permittedWeb: Set<String>
    private var mediaByFolder: [String: WEWallpaper] = [:]
    private(set) var installedWorkshopItems: [String: WEWallpaper] = [:]

    struct WebRequest: Identifiable {
        let id = UUID()
        let wallpaper: WEWallpaper
        let intent: DesktopIntent
        var targets: Set<String> { intent.targets }
    }
    private struct WindowID: Hashable {
        let space: String
        let display: String
    }

    init(defaults: UserDefaults = .standard, support: DesktopSupport = .current,
         terminal: KaliTerminalTarget? = nil,
         detectTerminal: (() -> Bool)? = nil,
         discover: @escaping () -> DesktopLayout = DesktopDiscovery.read) {
        self.support = support
        self.terminal = terminal ?? KaliTerminalTarget()
        let detect = detectTerminal ?? { terminal != nil || KaliTerminalBridge.isInstalled }
        self.detectTerminal = detect
        terminalInstalled = support.kaliTerminal && detect()
        terminalEnabled = defaults.object(forKey: "ShowTerminalTarget") as? Bool ?? true
        self.defaults = defaults
        self.discover = discover
        let production = Bundle.main.bundleIdentifier == "local.openwallpaperengine.desktops"
        let canUsePictures = production && support.systemPictures
        let index = canUsePictures ? NativeWallpaperSelection.systemIndex : nil
        menuBarSync = MenuBarSync(defaults: defaults, index: index, useSystemPictures: canUsePictures)
        lockScreen = LockScreenMirror(defaults: defaults,
                                      directory: production && support.lockScreen ? LockScreenFeed.directory : nil,
                                      index: support.lockScreen ? index : nil)
        assignments = DesktopAssignments(defaults: defaults)
        activity = LibraryActivity.load(from: defaults)
        groups = LibraryGroup.load(from: defaults)
        desktopPlayback = DesktopPlayback.load(from: defaults)
        profiles = DesktopProfile.load(from: defaults)
        schedules = DesktopSchedule.load(from: defaults)
        undoManager.levelsOfUndo = 30
        undoManager.groupsByEvent = false
        permittedWeb = Set(defaults.stringArray(forKey: "ApprovedWebProjects") ?? [])
        playRate = min(2, max(0, defaults.object(forKey: "VideoRate") as? Float ?? 1))
        playVolume = min(1, max(0, defaults.float(forKey: "VideoVolume")))
        let rememberedRate = defaults.float(forKey: "LastVideoRate")
        let rememberedVolume = defaults.float(forKey: "LastVideoVolume")
        if rememberedRate > 0 { lastRate = min(2, rememberedRate) }
        if rememberedVolume > 0 { lastVolume = min(1, rememberedVolume) }
        if playRate > 0 { lastRate = playRate }
        if playRate == 0 { resumeAt = defaults.object(forKey: "TemporaryPauseUntil") as? Date }
        if playVolume > 0 { lastVolume = playVolume }
    }

    func start() {
        guard !started else { return }
        started = true
        usingBattery = PowerSourceMonitor.onBattery
        power = PowerSourceMonitor { [weak self] value in
            guard let self, usingBattery != value else { return }
            usingBattery = value
            updatePlayers()
        }
        refreshLibrary()
        selectCurrent()
        let workspace = NSWorkspace.shared.notificationCenter
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.refreshTerminal() }.store(in: &tokens)
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.changed() }.store(in: &tokens)
        let sleepEvents = [
            ("display", NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
            ("mac", NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
            ("session", NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)
        ]
        for (reason, sleep, wake) in sleepEvents {
            workspace.publisher(for: sleep).receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self else { return }
                sleepReasons.insert(reason)
                reconcile()
            }.store(in: &tokens)
            workspace.publisher(for: wake).receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self else { return }
                sleepReasons.remove(reason)
                changed()
            }.store(in: &tokens)
        }
        workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updatePlayers() }.store(in: &tokens)
        NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updatePlayers() }.store(in: &tokens)
        NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)
            .filter { $0.object is WallpaperWindow }
            .receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self, rules.covered != .keepRunning else { return }
                updatePlayers()
            }.store(in: &tokens)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.changed() }.store(in: &tokens)
        for (name, locked) in [("com.apple.screenIsLocked",true), ("com.apple.screenIsUnlocked",false)] {
            DistributedNotificationCenter.default().publisher(for:Notification.Name(name))
                .receive(on:RunLoop.main).sink { [weak self] _ in
                    guard let self else { return }
                    if locked { sleepReasons.insert("locked"); reconcile() }
                    else { sleepReasons.remove("locked"); changed() }
                }.store(in:&tokens)
        }
        // Adding, reordering or deleting an inactive Space may emit no switch.
        Timer.publish(every: 4, tolerance: 0.8, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in
                guard let self, !self.isAsleep else { return }
                self.synchronize()
            }.store(in: &tokens)
    }

    private func changed() {
        synchronize()
        delayed?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.synchronize() }
        delayed = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: work)
    }

    func selectCurrent() {
        targets = layout.current
        if let folder = layout.spaces.filter(\.isCurrent).compactMap({ assignments.folders[$0.id] }).first,
           mediaByFolder[folder] != nil { selectedFolder = folder }
    }

    func refreshLibrary() {
        refreshTerminal()
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                                     options: [.skipsHiddenFiles])
            library = urls.compactMap(WEWallpaper.read).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            mediaByFolder = Dictionary(library.map { ($0.folder, $0) }, uniquingKeysWith: { first, _ in first })
            searchIndex = mediaByFolder.mapValues(LibrarySearch.Document.init)
            libraryVersion = UUID()
            installedWorkshopItems = Dictionary(library.compactMap { item in
                guard let id = item.steamID, item.media != nil else { return nil }
                return (id, item)
            }, uniquingKeysWith: { first, _ in first })
            if selected == nil { selectedFolder = library.first?.folder }
            failures.removeAll()
            previousFailures.removeAll()
            synchronize()
        } catch {
            notice = "无法读取壁纸库。\(error.localizedDescription)"
        }
    }

    func wallpaper(for space: DesktopSpace) -> WEWallpaper? {
        assignments.folders[space.id].flatMap { mediaByFolder[$0] }
    }

    private func refreshTerminal() {
        let installed = support.kaliTerminal && detectTerminal()
        if installed != terminalInstalled { terminalInstalled = installed }
    }

    /// A terminal request must come from an installed item, never an
    /// untrusted proxy, a pending download or the desktop selection.
    @discardableResult
    func sendToTerminal(_ item: WEWallpaper) -> Bool {
        guard showTerminal else { return false }
        guard let local = mediaByFolder[item.folder], local.id == item.id,
              local.project.file == item.project.file, local.project.type == item.project.type,
              local.project.preview == item.project.preview else {
            notice = item.project.file.isEmpty ? "请先将这张壁纸下载到壁纸库。" : "壁纸已更改，请刷新壁纸库。"
            return false
        }
        terminal.send(local)
        return true
    }

    func label(for space: DesktopSpace) -> String {
        guard assignments.folders[space.id] != nil else { return "系统壁纸" }
        guard let wallpaper = wallpaper(for: space), wallpaper.media != nil else { return "文件缺失 · 已显示系统壁纸" }
        if failures.contains(space.id) { return "播放失败 · 已显示系统壁纸" }
        if wallpaper.isWeb && !permittedWeb.contains(wallpaper.folder) { return "网页待确认 · 请重新应用" }
        return wallpaper.title
    }

    @MainActor func apply(_ wallpaper: WEWallpaper, to ids: Set<String>) {
        guard let fresh = WEWallpaper.read(wallpaper.wallpaperDirectory), fresh.media != nil,
              fresh.project.file == wallpaper.project.file, fresh.isWeb == wallpaper.isWeb,
              fresh.isScene == wallpaper.isScene else {
            notice = "壁纸文件缺失或已更改。请刷新壁纸库再试。"
            return
        }
        if fresh.isScene && !SceneResources.available {
            notice = "请打开创意工坊，登录后在「已连接 Steam」中选择「下载场景共用素材」，再应用场景。"
            return
        }
        if fresh.isWeb && !permittedWeb.contains(fresh.folder) {
            pendingWeb = WebRequest(wallpaper: fresh, intent: intent(for: ids))
            AppDelegate.shared.openMainWindow()
            return
        }
        set(fresh.folder, for: ids)
    }

    @MainActor func approve(_ request: WebRequest, remember: Bool) {
        guard pendingWeb?.id == request.id, isCurrent(request.intent) else {
            pendingWeb = nil
            notice = "桌面已变化，请重新选择要应用的网页。"
            return
        }
        permittedWeb.insert(request.wallpaper.folder)
        if remember {
            var saved = Set(defaults.stringArray(forKey: "ApprovedWebProjects") ?? [])
            saved.insert(request.wallpaper.folder)
            defaults.set(Array(saved), forKey: "ApprovedWebProjects")
        }
        pendingWeb = nil
        apply(request.wallpaper, to: request.targets)
    }

    func restore(_ ids: Set<String>) { set(nil, for: ids) }

    private func set(_ folder: String?, for ids: Set<String>) {
        synchronize()
        guard !ids.isEmpty, ids.isSubset(of: layout.ids) else {
            notice = "桌面列表已变化，请重新选择。"
            return
        }
        var next = assignments
        next.assign(folder, to: ids, in: layout)
        if let folder { selectedFolder = folder }
        commit(next, on: ids, named: folder == nil ? "恢复系统壁纸" : "应用壁纸")
    }

    func forget(_ wallpaper: WEWallpaper) {
        undoManager.removeAllActions()
        activity.forget(wallpaper.folder)
        activity.save(to: defaults)
        for entry in schedules where entry.action == .wallpaper(wallpaper.folder) {
            removeSchedule(entry.id)
        }
        var updated = groups
        for index in updated.indices { updated[index].folders.remove(wallpaper.folder) }
        if updated != groups { groups = updated; LibraryGroup.save(updated, to: defaults) }
        assignments.forget(wallpaper.folder)
        assignments.save(defaults)
        permittedWeb.remove(wallpaper.folder)
        let saved = defaults.stringArray(forKey: "ApprovedWebProjects") ?? []
        defaults.set(saved.filter { $0 != wallpaper.folder }, forKey: "ApprovedWebProjects")
        refreshLibrary()
    }

    func synchronize(now: Date = Date()) {
        let next = discover()
        if next != layout {
            let followCurrent = targets == layout.current
            layout = next
            targets = followCurrent ? next.current : targets.intersection(next.ids)
        }
        if !isAsleep {
            if let resumeAt, resumeAt <= now { playRate = lastRate }
            if playRate > 0 { runSchedules(at: now) }
        }
        if !isAsleep, playRate > 0, !assignments.rotations.isEmpty {
            let foreground = otherAppIsActive
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            let due = Set(assignments.rotations.compactMap { id, list -> String? in
                guard list.due(at: now), next.ids.contains(id) else { return nil }
                // The timers on other Spaces are independent. Being off-screen
                // is different from the user pausing an individual desktop.
                let displayed = windows.filter { $0.key.space == id && $0.value.isOnActiveSpace }
                let covered = !displayed.isEmpty && displayed.allSatisfy { Self.covered($0.value) }
                let env = PlaybackEnvironment(otherApp:foreground, covered:covered, battery:usingBattery, lowPower:lowPower)
                return rules.output(in:env, desktop:playback(for:id), rate:playRate, volume:0).rate > 0 ? id : nil
            })
            if !due.isEmpty { advance(due, now: now, automatic: true) }
        }
        reconcile()
    }

    func setMenuBarSync(_ enabled: Bool) {
        menuBarSync.setEnabled(enabled)
        synchronize()
    }

    func setLockScreen(_ enabled: Bool) {
        guard support.lockScreen else { return }
        lockScreen.setEnabled(enabled)
        synchronize()
    }

    private func reconcile() {
        let screens = NSScreen.screens
        var wanted = [WindowID: (DesktopSpace, NSScreen, WEWallpaper, URL)]()
        for space in layout.spaces {
            guard !failures.contains(space.id), let item = wallpaper(for: space), let url = item.media,
                  !item.isWeb || permittedWeb.contains(item.folder) else { continue }
            for screen in screens {
                guard let display = screen.wallpaperDisplayID, space.displayIDs.contains(display) else { continue }
                wanted[WindowID(space: space.id, display: display)] = (space, screen, item, url)
            }
        }
        var playing: [String: WEWallpaper] = [:]
        for (key, value) in wanted { playing[key.space] = value.2 }
        if !isAsleep && support.systemPictures {
            if support.lockScreen {
                lockScreen.refreshSelection(layout)
                lockScreen.reconcile(layout:layout,playing:playing,settings:desktopPlayback)
            }
            menuBarSync.reconcile(layout, assignments:playing, selected:lockScreen.selected,
                                  followLock:support.lockScreen && lockScreen.enabled)
        }
        for (key, window) in windows {
            // Paused video windows retain their last frame during a swipe.
            // Hidden web content must be unloaded to stop scripts and sound.
            guard let (space, _, item, url) = wanted[key], window.source == url,
                  (!item.isWeb || (space.isCurrent && !isAsleep)),
                  (!rules.releaseInactive || (space.isCurrent && !isAsleep)),
                  window.isOnActiveSpace == space.isCurrent else {
                windows.removeValue(forKey: key)?.dispose()
                continue
            }
        }
        for (key, (space, screen, item, url)) in wanted where space.isCurrent && !isAsleep {
            if let window = windows[key] {
                if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
                continue
            }
            windows[key] = WallpaperWindow(screen: screen, wallpaper: item, url: url) { [weak self] token in
                guard let self, self.windows[key]?.token == token else { return }
                self.playbackFailed(key.space, folder: item.folder)
            }
        }
        updatePlayers()
    }

    func setPlaybackRules(_ value: PlaybackRules) {
        guard value != rules else { return }
        rules = value
        if started { reconcile() }
    }

    private var otherAppIsActive: Bool {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return front != nil && front != "com.apple.finder" && front != Bundle.main.bundleIdentifier
    }

    private static func covered(_ window: WallpaperWindow) -> Bool {
        window.alphaValue > 0.5 && !window.occlusionState.contains(.visible)
    }

    private func updatePlayers() {
        let visible = layout.current
        let primary = NSScreen.screens.first?.wallpaperDisplayID
        let otherApp = otherAppIsActive
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        for (key, window) in windows {
            let desktop = playback(for: key.space)
            let environment = PlaybackEnvironment(
                active: !isAsleep && visible.contains(key.space) && window.isOnActiveSpace,
                otherApp: otherApp, covered: Self.covered(window),
                battery: usingBattery, lowPower: lowPower, primary: key.display == primary
            )
            let output = rules.output(in: environment, desktop: desktop, rate: playRate, volume: playVolume)
            window.play(rate: output.rate, volume: output.volume, framing: desktop.framing, fps: rules.sceneFPS)
        }
    }

    func stop() {
        started = false
        if support.lockScreen { lockScreen.clear() }
        power = nil
        delayed?.cancel()
        tokens.removeAll()
        for window in windows.values { window.dispose() }
        windows.removeAll()
    }
}

// MARK: - Local organization and desktop controls

extension WallpaperViewModel {
    var usedFolders: Set<String> { Set(layout.spaces.compactMap { assignments.folders[$0.id] }) }

    func toggleFavorite(_ folder: String) {
        guard mediaByFolder[folder] != nil else { return }
        activity.toggleFavorite(folder)
        activity.save(to: defaults)
    }

    func setFavorite(_ on: Bool, for folders: Set<String>) {
        let valid = folders.filter { mediaByFolder[$0] != nil }
        guard !valid.isEmpty else { return }
        var updated = activity
        updated.setFavorite(on, for: valid)
        if updated != activity {
            activity = updated
            activity.save(to: defaults)
        }
    }

    func matches(_ folder: String, search: LibrarySearch, used: Set<String>) -> Bool {
        guard !search.empty else { return true }
        guard let document = searchIndex[folder] else { return false }
        return search.matches(document, favorite: activity.favorites.contains(folder), playing: used.contains(folder))
    }

    func saveGroup(id: UUID? = nil, name raw: String, including folders: Set<String> = []) -> String? {
        let name = DesktopProfile.cleaned(raw)
        guard !name.isEmpty, name.count <= 40 else { return "请使用 1 至 40 个字的分组名称。" }
        guard !groups.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
        else { return "已有同名分组，请换一个名称。" }
        if let id {
            guard let index = groups.firstIndex(where: { $0.id == id }) else { return "这个分组已被删除。" }
            groups[index].name = name
        } else {
            let local = folders.filter { mediaByFolder[$0] != nil }
            groups.append(LibraryGroup(id: UUID(), name: name, folders: local))
        }
        LibraryGroup.save(groups, to: defaults)
        return nil
    }

    func setMembership(_ on: Bool, group: UUID, folders: Set<String>) {
        guard let index = groups.firstIndex(where: { $0.id == group }) else { return }
        let local = folders.filter { mediaByFolder[$0] != nil }
        if on { groups[index].folders.formUnion(local) } else { groups[index].folders.subtract(local) }
        LibraryGroup.save(groups, to: defaults)
    }

    func removeGroup(_ id: UUID) {
        groups.removeAll { $0.id == id }
        LibraryGroup.save(groups, to: defaults)
    }

    func clearRecents() {
        activity.clearRecents()
        activity.save(to: defaults)
    }

    func playback(for id: String) -> DesktopPlayback { desktopPlayback[id] ?? DesktopPlayback() }
    func configure(_ id: String, _ change: (inout DesktopPlayback) -> Void) {
        guard layout.ids.contains(id) else { return }
        var updated = playback(for: id)
        change(&updated)
        desktopPlayback[id] = updated == DesktopPlayback() ? nil : updated
        DesktopPlayback.save(desktopPlayback, to: defaults)
        reconcile()
    }

    func intent(for ids: Set<String>) -> DesktopIntent {
        DesktopIntent(selections: assignments.snapshot(ids), revisions: revisions.filter { ids.contains($0.key) })
    }

    func isCurrent(_ intent: DesktopIntent) -> Bool {
        unchangedTargets(in: intent) == intent.targets
    }

    func unchangedTargets(in intent: DesktopIntent) -> Set<String> {
        let remaining = intent.targets.intersection(layout.ids)
        let current = assignments.snapshot(remaining)
        return remaining.filter { id in
            intent.revisions[id] == revisions[id] && intent.selections[id] == current[id]
        }
    }

    private func commit(_ next: DesktopAssignments, on ids: Set<String>, named name: String,
                        automatic: Bool = false, playbackChanges: [String: DesktopPlayback] = [:]) {
        let previous = assignments.snapshot(ids)
        let changed = previous != next.snapshot(ids)
        var oldPlayback = [String: DesktopPlayback]()
        var nextPlayback = desktopPlayback
        for (id, value) in playbackChanges where ids.contains(id) && playback(for:id) != value {
            oldPlayback[id] = playback(for:id)
            nextPlayback[id] = value == DesktopPlayback() ? nil : value
        }
        if !automatic {
            for id in ids {
                revisions[id, default: 0] &+= 1
                previousFailures[id] = nil
            }
            if changed || !oldPlayback.isEmpty {
                let manual = !undoManager.isUndoing && !undoManager.isRedoing
                if manual { undoManager.beginUndoGrouping() }
                undoManager.registerUndo(withTarget: self) { [oldPlayback] player in
                    let remaining = ids.intersection(player.layout.ids)
                    guard !remaining.isEmpty else { return }
                    var restored = player.assignments
                    restored.restore(previous.filter { remaining.contains($0.key) }, now: Date())
                    player.commit(restored, on: remaining, named: name, playbackChanges:oldPlayback)
                }
                undoManager.setActionName(name)
                if manual { undoManager.endUndoGrouping() }
            }
        }
        if changed {
            assignments = next
            assignments.save(defaults)
        }
        if !oldPlayback.isEmpty {
            desktopPlayback = nextPlayback
            DesktopPlayback.save(nextPlayback, to:defaults)
        }
        failures.subtract(ids)
        let recent = layout.spaces.compactMap { space -> String? in
            guard ids.contains(space.id), let folder = next.folders[space.id],
                  !automatic || previous[space.id]?.folder != folder else { return nil }
            return folder
        }
        if !recent.isEmpty {
            var updated = activity
            for folder in recent.reversed() { updated.record(folder) }
            if updated != activity {
                activity = updated
                activity.save(to: defaults)
            }
        }
        if !automatic { reconcile() }
    }
}

// MARK: - Rotations

extension WallpaperViewModel {
    @MainActor func editRotation(_ ids: Set<String>, choosing folders: [String]? = nil) {
        synchronize()
        guard !ids.isEmpty, ids.isSubset(of: layout.ids) else {
            notice = "请先勾选要设置轮播的桌面。"
            return
        }
        let lists = layout.spaces.filter { ids.contains($0.id) }.compactMap { assignments.rotations[$0.id] }
        let first = lists.first
        let common = first != nil && lists.count == ids.count && lists.allSatisfy {
            $0.folders == first?.folders && $0.seconds == first?.seconds && $0.shuffled == first?.shuffled
        }
        let existing = common ? first : nil
        if let folders {
            guard Set(folders).count >= 2 else { notice = "请选择至少两张壁纸。"; return }
            guard folders.allSatisfy({ folder in
                guard let item = mediaByFolder[folder] else { return false }
                return canRotate(item)
            }) else {
                notice = "轮播需要可播放的视频或场景。请取消选择网页、缺失的文件或尚未准备好的场景。"
                return
            }
        }
        let suggested = selected.flatMap { canRotate($0) ? [$0.folder] : nil } ?? []
        rotationEditor = RotationEditorRequest(targets: ids, initial: folders ?? existing?.folders ?? suggested,
                                               seconds: existing?.seconds ?? 900,
                                               shuffled: existing?.shuffled ?? false,
                                               replacing: (folders != nil || !common) && !lists.isEmpty)
    }

    func canRotate(_ item: WEWallpaper) -> Bool {
        !item.isWeb && item.media != nil && (!item.isScene || SceneResources.available)
    }

    @discardableResult
    func startRotation(_ folders: [String], seconds: Int, shuffled: Bool, on ids: Set<String>) -> Bool {
        synchronize()
        guard !ids.isEmpty, ids.isSubset(of: layout.ids),
              let rotation = DesktopRotation(folders: folders, seconds: seconds, shuffled: shuffled),
              rotation.folders.allSatisfy({ folder in
                  guard let item = mediaByFolder[folder],
                        let fresh = WEWallpaper.read(item.wallpaperDirectory),
                        item.project.file == fresh.project.file, fresh.isScene == item.isScene,
                        !fresh.isWeb else { return false }
                  return canRotate(fresh)
              }) else { return false }
        var next = assignments
        next.start(rotation, on: ids, in: layout)
        commit(next, on: ids, named: "设置轮播")
        return true
    }

    func stopRotation(_ ids: Set<String>) {
        let selected = layout.ids.intersection(ids)
        var next = assignments
        next.stop(selected)
        commit(next, on: selected, named: "停止轮播")
    }

    func advance(_ ids: Set<String>, backwards: Bool = false, now: Date = Date(), automatic: Bool = false) {
        var next = assignments
        var changed = Set<String>()
        for id in ids.intersection(layout.ids) {
            guard let list = next.rotations[id] else { continue }
            if !automatic { previousFailures[id] = nil }
            let available = Set(list.folders.filter {
                guard let item = mediaByFolder[$0], previousFailures[id]?.contains($0) != true else { return false }
                return canRotate(item)
            })
            if next.advance(id, available: available, backwards: backwards, now: now) || automatic {
                changed.insert(id)
            }
        }
        guard !changed.isEmpty else {
            if !automatic { notice = "轮播中没有其他可播放的壁纸。请检查文件或重新编辑列表。" }
            return
        }
        commit(next, on: changed, named: backwards ? "上一张" : "下一张", automatic: automatic)
    }

    /// A decoder error can arrive after a later assignment. The window token
    /// check in reconcile() and this set prevent a failure/retry loop.
    private func playbackFailed(_ id: String, folder: String) {
        previousFailures[id, default: []].insert(folder)
        if assignments.rotations[id] != nil { advance([id], automatic: true) }
        if assignments.folders[id] == folder { failures.insert(id) }
        reconcile()
    }
}

// MARK: - Named desktop profiles

extension WallpaperViewModel {
    /// Return an explanation suitable for the sheet, without changing the
    /// current desktops on a validation failure.
    private func problem(in profile: DesktopProfile) -> String? {
        guard profile.valid, profile.targets.isSubset(of:layout.ids) else {
            return "有桌面已关闭或未连接，已保留现有设置。"
        }
        var folders = Set<String>()
        var rotating = Set<String>()
        for selection in profile.selection.values {
            if let folder = selection.folder { folders.insert(folder) }
            if let list = selection.rotation { rotating.formUnion(list.folders) }
        }
        for folder in folders.union(rotating) {
            guard let saved = mediaByFolder[folder],
                  let item = WEWallpaper.read(saved.wallpaperDirectory),
                  item.project.file == saved.project.file, item.project.type == saved.project.type,
                  item.media != nil else { return "「\(folder)」缺失或已更改。请刷新壁纸库并检查文件。" }
            if item.isScene && !SceneResources.available { return "请先在创意工坊下载场景共用素材。" }
            if item.isWeb && (rotating.contains(folder) || !permittedWeb.contains(folder)) {
                return "请先在壁纸库单独确认网页「\(item.title)」的来源。"
            }
        }
        return nil
    }

    func saveProfile(named raw: String, targets ids: Set<String>) -> String? {
        synchronize()
        let name = DesktopProfile.cleaned(raw)
        guard !ids.isEmpty else { return "请先勾选要保存的桌面。" }
        guard !name.isEmpty && name.count <= 40 else { return "请使用 1 至 40 个字的名称。" }
        guard !profiles.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            return "已有同名方案，请换一个名称。"
        }
        let profile = DesktopProfile(id:UUID(), name:name, selection:assignments.snapshot(ids),
            playback:Dictionary(uniqueKeysWithValues:ids.map { ($0, playback(for:$0)) }))
        if let issue = problem(in:profile) { return issue }
        profiles.insert(profile, at:0)
        DesktopProfile.save(profiles, to:defaults)
        return nil
    }

    func removeProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        DesktopProfile.save(profiles, to:defaults)
        for entry in schedules where entry.action == .profile(id) {
            removeSchedule(entry.id)
        }
    }

    func applyProfile(_ id: UUID) -> String? {
        synchronize()
        guard let profile = profiles.first(where: { $0.id == id }) else { return "这个方案已被删除。" }
        if let issue = problem(in:profile) { return issue }
        var updated = assignments
        updated.restore(profile.selection, now:Date())
        commit(updated, on:profile.targets, named:"切换桌面方案", playbackChanges:profile.playback)
        return nil
    }
}

// MARK: - Timed playback and desktop changes

extension WallpaperViewModel {
    func pause(for duration: PauseDuration, now: Date = Date()) {
        playRate = 0
        let deadline = duration.until(now)
        resumeAt = deadline
        defaults.set(deadline, forKey: "TemporaryPauseUntil")
    }

    var resumeLabel: String? {
        resumeAt.map { $0.formatted(date: .omitted, time: .shortened) }
    }

    func nextScheduleLabel(at now: Date = Date()) -> String? {
        if playRate == 0 && schedules.contains(where: \.enabled) {
            return resumeLabel.map { "暂停至 " + $0 } ?? "已暂停"
        }
        let calendar = Calendar.current
        guard let date = schedules.compactMap({ $0.next(after: now, calendar: calendar) }).min() else { return nil }
        let weekday = DesktopSchedule.dayNames[calendar.component(.weekday, from: date)]
        let day = calendar.isDate(date, inSameDayAs: now) ? "今天" : "周" + weekday
        return "下次切换 · " + day + " " + date.formatted(date: .omitted, time: .shortened)
    }

    func scheduleTitle(_ action: DesktopSchedule.Action) -> String {
        switch action {
        case .system: return "恢复系统壁纸"
        case .profile(let id): return profiles.first { $0.id == id }.map { "方案 · " + $0.name } ?? "方案已删除"
        case .wallpaper(let folder): return mediaByFolder[folder]?.title ?? "壁纸已移除"
        }
    }

    /// Use exactly the same file and web-approval checks as manual profiles.
    /// Direct wallpaper switches leave each desktop's playback options intact.
    private func configuration(for entry: DesktopSchedule) -> DesktopProfile? {
        let folder: String?
        switch entry.action {
        case .profile(let id):
            return profiles.first { $0.id == id && $0.targets == entry.targets }
        case .system: folder = nil
        case .wallpaper(let value): folder = value
        }
        return DesktopProfile(id: entry.id, name: "定时切换",
            selection: Dictionary(uniqueKeysWithValues: entry.targets.map { ($0, DesktopSelection(folder: folder, rotation: nil)) }),
            playback: Dictionary(uniqueKeysWithValues: entry.targets.map { ($0, playback(for: $0)) }))
    }

    @discardableResult
    func saveSchedule(_ value: DesktopSchedule, now: Date = Date()) -> String? {
        var entry = value
        entry.handledThrough = now
        guard entry.valid else { return "请选择时间、重复日期和目标桌面。" }
        if entry.enabled {
            guard let config = configuration(for: entry) else { return "请重新选择桌面方案。" }
            if let issue = problem(in: config) { return issue }
            if let overlap = schedules.first(where: entry.conflicts) {
                return "和「\(scheduleTitle(overlap.action))」的桌面及时间重复。请调整时间或星期。"
            }
        }
        var entries = schedules.filter { $0.id != entry.id }
        entries.append(entry)
        schedules = entries.sorted { $0.minute < $1.minute }
        DesktopSchedule.save(schedules, to: defaults)
        scheduleIssues[entry.id] = nil
        nextScheduleCheck = nil
        return nil
    }

    func removeSchedule(_ id: UUID) {
        schedules.removeAll { $0.id == id }
        DesktopSchedule.save(schedules, to: defaults)
        scheduleIssues[id] = nil
        nextScheduleCheck = nil
    }

    private func runSchedules(at now: Date) {
        guard !schedules.isEmpty else { return }
        let zone = TimeZone.current
        if scheduleZone == zone, let nextScheduleCheck, now < nextScheduleCheck { return }
        scheduleZone = zone
        let calendar = Calendar.current
        let due = DesktopSchedule.due(schedules, at: now, calendar: calendar)
        defer {
            nextScheduleCheck = schedules.compactMap { $0.next(after: now, calendar: calendar) }.min() ?? .distantFuture
        }
        guard !due.isEmpty else { return }
        var issues = scheduleIssues
        var selections = [String: DesktopSelection]()
        var playback = [String: DesktopPlayback]()
        for (entry, targets) in due {
            issues[entry.id] = nil
            guard !targets.isEmpty else { continue }
            guard let profile = configuration(for: entry) else {
                issues[entry.id] = "请重新选择桌面方案。"
                continue
            }
            if let issue = problem(in: profile) {
                issues[entry.id] = issue
                continue
            }
            for id in targets {
                selections[id] = profile.selection[id]
                playback[id] = profile.playback[id]
                // A queued Workshop download must never overwrite a later switch.
                revisions[id, default: 0] &+= 1
                previousFailures[id] = nil
            }
        }
        if !selections.isEmpty {
            var updated = assignments
            updated.restore(selections, now: now)
            commit(updated, on: Set(selections.keys), named: "定时切换", automatic: true, playbackChanges: playback)
        }
        let handled = Set(due.map { $0.entry.id })
        var entries = schedules
        for index in entries.indices where handled.contains(entries[index].id) {
            entries[index].handledThrough = now
        }
        schedules = entries
        DesktopSchedule.save(entries, to: defaults)
        if issues != scheduleIssues { scheduleIssues = issues }
    }
}
