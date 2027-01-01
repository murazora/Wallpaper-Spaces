import SwiftUI

extension WorkflowTests {
    /// A separate defaults domain and virtual clock allow full restarts without
    /// sleeping, and leave the main workflow fixture and real Mac unchanged.
    @MainActor static func verifyScheduling(layout: DesktopLayout, support: DesktopSupport,
                                           first: WEWallpaper, second: WEWallpaper) throws {
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw Failure(description: label) }
            print("ok", label)
            fflush(stdout)
        }
        let suite = "local.openwallpaperengine.workflowtests.scheduling"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = layout.spaces[0].id, b = layout.spaces[1].id, c = layout.spaces[2].id
        var visible = layout
        var installed = false
        let receiver = TestTerminalReceiver()
        @MainActor func model() -> WallpaperViewModel {
            let value = WallpaperViewModel(defaults: defaults, support: support, terminal: receiver.target,
                                           detectTerminal: { installed }, discover: { visible })
            value.refreshLibrary()
            return value
        }
        let player = model()
        try expect(!player.showTerminal && !player.sendToTerminal(first), "absent receiver hides terminal and rejects delivery")
        installed = true
        player.refreshLibrary()
        try expect(player.showTerminal == support.kaliTerminal, "refresh detects installation on supported systems")
        player.terminalEnabled = false
        try expect(!model().showTerminal && !player.sendToTerminal(second), "hidden terminal stays hidden after launch")
        player.terminalEnabled = true
        player.apply(first, to: [a,c])
        player.configure(c) { $0.muted = true }
        try expect(player.saveProfile(named: "晚间", targets: [a,c]) == nil, "create a scheduled profile")
        let profile = player.profiles[0]
        player.configure(c) { $0.muted = false }
        player.restore([a,c])
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: Date()))!
        func at(_ minute: Int) -> Date {
            calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)!
        }
        func event(_ minute: Int, _ action: DesktopSchedule.Action, _ ids: Set<String>) -> DesktopSchedule {
            DesktopSchedule(minute: minute, days: DesktopSchedule.everyday, targets: ids, action: action, now: at(450))
        }
        let morning = event(480, .profile(profile.id), [a,c])
        let next = event(490, .wallpaper(second.folder), [a])
        let reset = event(495, .system, [a])
        let simultaneous = event(490, .wallpaper(first.folder), [b])
        let overlap = event(490, .system, [a,b])
        try expect(player.saveSchedule(morning, now: at(450)) == nil &&
                   player.saveSchedule(next, now: at(450)) == nil &&
                   player.saveSchedule(reset, now: at(450)) == nil &&
                   player.saveSchedule(simultaneous, now: at(450)) == nil,
                   "create simultaneous and overlapping rules for independent desktops")
        try expect(player.saveSchedule(overlap, now: at(450)) != nil && player.schedules.count == 4,
                   "conflicting minute rejected without modifying existing rules")
        try expect(player.saveSchedule(event(520, .profile(profile.id), [a]), now: at(450)) != nil &&
                   player.saveSchedule(event(520, .wallpaper("Missing"), [a]), now: at(450)) != nil,
                   "missing wallpaper or altered profile scope rejected")
        let preview = player.selectedFolder
        player.playRate = 1.5
        player.pause(for: .halfHour, now: at(460))
        player.synchronize(now: at(489))
        try expect(player.playRate == 0 && player.assignments.folders.isEmpty, "temporary pause holds early triggers")
        let resumed = model()
        try expect(resumed.resumeAt == at(490) && resumed.playRate == 0 && resumed.schedules.count == 4,
                   "resume deadline and rules survive a relaunch")
        resumed.selectedFolder = preview
        let stale = resumed.intent(for: [a,b,c])
        resumed.synchronize(now: at(490))
        try expect(resumed.playRate == 1.5 && resumed.resumeAt == nil && defaults.object(forKey:"TemporaryPauseUntil") == nil,
                   "resume restores custom speed once and clears the deadline")
        try expect(resumed.assignments.folders == [a:second.folder, b:first.folder, c:first.folder] && resumed.playback(for:c).muted,
                   "catch-up merges direct and profile selections per Space")
        try expect(!resumed.undoManager.canUndo && resumed.selectedFolder == preview && resumed.scheduleIssues.isEmpty,
                   "automatic changes leave undo and browsing independent")
        try expect(!resumed.isCurrent(stale) && receiver.messages.isEmpty, "no stale download or terminal delivery after scheduling")
        let beforeReset = resumed.intent(for: [a,b])
        resumed.synchronize(now: at(495))
        try expect(resumed.assignments.folders[a] == nil && resumed.unchangedTargets(in: beforeReset) == [b],
                   "timed system restore affects one desktop and revokes its previous intent")
        resumed.apply(first, to: [a])
        let relaunched = model()
        relaunched.synchronize(now: at(496))
        try expect(relaunched.assignments.folders[a] == first.folder, "manual replacement survives relaunch in the same interval")
        relaunched.pause(for: .oneHour, now: at(500))
        relaunched.playRate = 0
        relaunched.synchronize(now: at(561))
        try expect(relaunched.playRate == 0 && relaunched.resumeAt == nil, "stay paused cancels an earlier deadline")
        relaunched.pause(for: .quarterHour, now: at(570))
        relaunched.playRate = 0.75
        relaunched.synchronize(now: at(586))
        try expect(relaunched.playRate == 0.75 && relaunched.resumeAt == nil, "manual speed cancels temporary pause")
        let retry = event(600, .system, [b])
        try expect(relaunched.saveSchedule(retry, now: at(587)) == nil, "create a rule before removing a Space")
        visible.spaces.removeAll { $0.id == b }
        relaunched.synchronize(now: at(600))
        try expect(relaunched.scheduleIssues[retry.id] != nil && relaunched.notice == nil,
                   "missing Space reports an inline error without a modal")
        visible = layout
        relaunched.synchronize(now: at(601))
        try expect(relaunched.assignments.folders[b] == first.folder, "skipped occurrence never targets a returning Space")
        relaunched.removeProfile(profile.id)
        try expect(!relaunched.schedules.contains { $0.id == morning.id } && relaunched.schedules.count == 4,
                   "deleting a profile removes only linked rules")
        relaunched.removeSchedule(retry.id)
        try expect(relaunched.scheduleIssues.isEmpty && model().schedules.count == 3, "remove failed rule and persist changes")
        let list = [second.folder, first.folder]
        let before = relaunched.assignments
        relaunched.editRotation([b], choosing: list)
        try expect(relaunched.rotationEditor?.initial == list && relaunched.assignments == before,
                   "selection opens an ordered draft without changing any desktop")
        let browser = ContentViewModel()
        browser.filters = .libraryDefaults
        let ids = Set(list)
        relaunched.setFavorite(true, for: ids.union(["not-installed"]))
        browser.query = "is:favorite #Nature -is:playing"
        try expect(browser.filtered(relaunched).map(\.folder) == [second.folder], "cached search respects favorites and desktop use")
        relaunched.setFavorite(false, for: [second.folder])
        try expect(browser.filtered(relaunched).isEmpty, "favorite change invalidates cached search")
        browser.query = "type:视频"
        browser.filters.types = ["Scene"]
        try expect(browser.filtered(relaunched).isEmpty, "typed search cannot override active filters")
        browser.filters = .libraryDefaults
        try expect(relaunched.saveGroup(name: " 旅行 ", including: ids) == nil &&
                   relaunched.saveGroup(name: "旅行") != nil, "group name validation and duplicate protection")
        let group = relaunched.groups[0]
        browser.groupID = group.id
        try expect(Set(browser.filtered(relaunched).map(\.folder)) == ids, "selected group intersects search results")
        relaunched.setMembership(false, group: group.id, folders: [second.folder])
        try expect(browser.filtered(relaunched).map(\.folder) == [first.folder], "changing grouped items invalidates search cache")
        try expect(relaunched.saveGroup(id: group.id, name:"海边") == nil &&
                   model().groups.first?.name == "海边", "renaming and membership persist across restarts")
        relaunched.removeGroup(group.id)
        try expect(model().groups.isEmpty && relaunched.assignments == before && first.media != nil && second.media != nil &&
                   receiver.messages.isEmpty, "removing a group leaves media, desktops and terminal intact")
    }
}
