import Foundation

func runPlaybackTests(layout: DesktopLayout, defaults: UserDefaults, temp: URL) throws {
    let ids = layout.spaces.map(\.id)
    let a = ids[0], b = ids[1], c = ids[2]
    let now = Date(timeIntervalSince1970: 10_000)
    let names = ["spring", "summer", "autumn"]
    let available = Set(names)
    var list = DesktopRotation(folders: names + ["spring", ""], seconds: 60, shuffled: false, now: now)!
    check(list.folders == names, "deduplicate rotation and reject empty names")
    check(DesktopRotation(folders: ["x","x"], seconds: 60, shuffled: false) == nil, "need two distinct projects")
    check(DesktopRotation(folders: names, seconds: -1, shuffled: false) == nil, "reject invalid timers")
    check(!list.due(at: now.addingTimeInterval(59)) && list.due(at: now.addingTimeInterval(60)), "rotation interval boundary")
    check(list.advance(from: names[2], available: available, now: now) == names[0], "wrap ordered playlist")
    check(list.advance(from: names[0], available: available, backwards: true, now: now) == names[2], "go backwards across wrap")
    check(list.advance(from: names[0], available: ["spring","autumn"], now: now) == names[2], "skip unavailable files")
    check(list.advance(from: names[0], available: ["spring"], now: now) == nil, "avoid playback churn if only one remains")
    let wake = now.addingTimeInterval(3 * 86400)
    _ = list.advance(from: names[0], available: available, now: wake)
    check(!list.due(at: wake) && list.deadline == wake.addingTimeInterval(60), "resume once after sleep without a catch-up loop")
    var random = DesktopRotation(folders: names, seconds: 0, shuffled: true)!
    let second = random.advance(from: names[0], available: available)!
    let third = random.advance(from: second, available: available)!
    check(Set([names[0], second, third]) == available, "shuffle visits other entries before repeating")
    check(random.advance(from: third, available: available, backwards: true) == second, "shuffle has an actual previous item")
    check(random.advance(from: second, available: available) == third, "returning forward after stepping back in shuffle")
    check(!random.due(at: Date.distantFuture), "manual playlists never advance on a timer")
    var state = DesktopAssignments(defaults: defaults)
    state.assign(nil, to: layout.ids, in: layout)
    state.assign("autumn", to: [a], in: layout)
    state.start(list, on: [a, b, "fullscreen"], in: layout)
    check(state.folders == [a: "autumn", b: "spring"] && state.rotations.count == 2, "preserve the current member of each desktop on multi-apply")
    let snapshot = state.snapshot([a])
    let preset = DesktopProfile(id:UUID(), name:"示例", selection:state.snapshot([a,c]),
                                playback:[a:DesktopPlayback(), c:DesktopPlayback()])
    check(preset.valid && preset.targets == [a,c], "profile target set includes original desktop")
    var changedLayout = layout
    changedLayout.spaces.removeFirst()
    check(DesktopProfile.scope(preset.targets, in:changedLayout).contains("不可用"), "never reuse the number of a missing Space")
    DesktopProfile.save([preset, preset], to:defaults)
    check(DesktopProfile.load(from:defaults) == [preset], "deduplicate profiles by UUID on load")
    check(!DesktopProfile(id:UUID(), name:"", selection:snapshot, playback:[a:DesktopPlayback()]).valid,
          "reject damaged profile")
    state.advance(b, available: available, now: now)
    check(state.folders[b] == "summer" && state.folders[a] == "autumn", "independent cursors per desktop")
    state.save(defaults)
    check(DesktopAssignments(defaults: defaults) == state, "order, cursor and timers survive relaunch")
    state.assign("single", to: [a], in: layout)
    check(state.rotations[a] == nil && state.rotations[b] != nil, "direct assignment stops only the targeted rotation")
    state.restore(snapshot, now: now)
    check(state.folders[a] == "autumn" && state.folders[b] == "summer" && state.rotations[a]?.deadline == now.addingTimeInterval(60), "scoped undo also restores rotation")
    state.stop([b])
    check(state.rotations[b] == nil && state.folders[b] == "summer", "stop keeps the displayed member")
    state.forget("autumn")
    check(state.folders[a] == "spring" && state.rotations[a]?.folders == ["spring", "summer"], "deleting current playlist item picks a remaining item")
    state.forget("summer")
    check(state.rotations.isEmpty && state.folders == [a: "spring"], "shrink to one and release standalone references")
    state.assign(nil, to: [a], in: layout)
    check(state.folders.isEmpty && state.rotations.isEmpty, "restore releases the playlist")
    state.save(defaults)

    var activity = LibraryActivity()
    for i in 0..<65 { activity.record("x\(i)") }
    activity.record("x24")
    check(activity.recent.count == 50 && activity.recent.first == "x24" && Set(activity.recent).count == 50, "recent list is unique and bounded")
    activity.toggleFavorite("spring")
    activity.save(to: defaults)
    check(LibraryActivity.load(from: defaults) == activity, "favorites and recents survive relaunch")
    let samples = names.map { name in
        WEWallpaper(using: WEProject(file: "a.mov", preview: "", tags: ["城市", "Field"], title: name,
                                     workshopid: .string("123456789"), type: "Video"), where: temp.appendingPathComponent(name))
    }
    let first = samples[0]
    check(first.matches(search: "  SPRIng  城市 ") && first.matches(search: "123456789") && !first.matches(search: "spring night"), "search across title, ID and tags")
    check(LibrarySection.favorites.items(samples, activity: activity, playing: [], reverse: false).map(\.folder) == ["spring"], "local favorites stay separate from Steam")
    check(LibrarySection.playing.items(samples, activity: activity, playing: ["autumn","missing"], reverse: false).map(\.folder) == ["autumn"], "show assigned local items only")
    activity.record("autumn")
    activity.record("spring")
    check(LibrarySection.recent.items(samples, activity: activity, playing: [], reverse: true).map(\.folder) == ["spring","autumn"], "recent order ignores alphabetical sorting")
    activity.forget("spring")
    check(!activity.favorites.contains("spring") && !activity.recent.contains("spring"), "removed project leaves no stale history")

    let rules = PlaybackRules(focus: .mute, covered: .pause, battery: .mute, lowPower: .pause)
    var env = PlaybackEnvironment()
    var desktop = DesktopPlayback()
    func output() -> (Float, Float) { rules.output(in: env, desktop: desktop, rate: 1.5, volume: 0.5) }
    check(output() == (1.5, 0.5), "manual playback state passes through")
    env.otherApp = true
    check(output() == (1.5, 0), "mute while focusing another app")
    env.covered = true
    check(output() == (0, 0), "fully covered desktop pause outranks mute")
    env = PlaybackEnvironment(battery: true)
    check(output() == (1.5, 0), "battery rule")
    env.lowPower = true
    check(output() == (0, 0), "low power rule wins over battery mute")
    env = PlaybackEnvironment(primary: false)
    check(output() == (1.5, 0), "never duplicate audio on another display")
    env = PlaybackEnvironment(active: false)
    check(output() == (0, 0), "sleep and inactive desktop pause")
    env = PlaybackEnvironment()
    desktop.paused = true
    check(output() == (0, 0), "per-desktop pause")
    desktop = DesktopPlayback(muted: true, framing: .fit)
    check(output() == (1.5, 0), "per-desktop mute")
    DesktopPlayback.save([a:desktop], to: defaults)
    check(DesktopPlayback.load(from: defaults) == [a: desktop], "per-desktop framing and mute persist")
    check(DesktopPlayback.load(from: defaults)[c] == nil, "unrelated desktop has no overrides")
}

func runTransferTests(temp: URL) throws {
    func job(_ id: String) -> WorkshopItem {
        WorkshopItem(["publishedfileid":id, "consumer_app_id":431960, "title":"Test",
                      "tags":[["tag":"Video"],["tag":"Everyone"]]])!
    }
    let one = job("1000111"), two = job("1000222"), three = job("1000333")
    func intent(_ ids: [String]) -> DesktopIntent {
        DesktopIntent(selections: Dictionary(uniqueKeysWithValues: ids.map { ($0, DesktopSelection(folder: nil, rotation: nil)) }),
                      revisions: [:])
    }
    var queue = WorkshopTransfers()
    queue.enqueue(one, intent: intent(["a","b"]))
    queue.enqueue(one, intent: intent([]))
    check(queue.count == 1 && queue.takeNext()?.id == one.id && queue.takeNext() == nil, "coalesce duplicates and allow only one active transfer")
    queue.enqueue(two, intent: intent(["a"]))
    check(queue.active?.intent.targets == ["b"] && queue.waiting.first?.intent.targets == ["a"], "later drop wins on the same desktop")
    queue.enqueue(two, intent: intent(["c"]))
    check(queue.waiting.first?.intent.targets == ["a","c"], "retarget queued item without a second download")
    queue.enqueue(three, intent: intent([]))
    queue.removeWaiting(three.id)
    check(queue.count == 2 && queue.active?.id == one.id, "remove waiting item without canceling active job")
    queue.finish(error:"Fixture")
    check(queue.failures.count == 1 && queue.takeNext()?.id == two.id, "failure does not block next download")
    queue.enqueue(one, intent: intent([]))
    check(queue.failures.isEmpty && queue.waiting.first?.intent.targets.isEmpty == true, "retry does not silently replace a desktop")
    queue.clearWaiting()
    queue.finish()
    check(queue.count == 0 && queue.takeNext() == nil, "empty queue")
    let cache = temp.appendingPathComponent("WorkshopArtwork")
    let fm = FileManager.default
    try fm.createDirectory(at: cache, withIntermediateDirectories: true)
    for name in ["1000111-982.jpg","keep.jpg","project.json","frame-123.jpg"] {
        try Data([1,2,3]).write(to: cache.appendingPathComponent(name))
    }
    let link = cache.appendingPathComponent("1000111-337.jpg")
    try fm.createSymbolicLink(at: link, withDestinationURL: cache.appendingPathComponent("keep.jpg"))
    let none = temp.appendingPathComponent("empty")
    check(LibraryStorage.read(library: none, sceneAssets: none, cache: cache, posters: none).artwork == 3, "count only matching regular thumbnails")
    try LibraryStorage.clearArtwork(in: cache)
    let retained = try fm.contentsOfDirectory(atPath: cache.path)
    check(Set(retained) == ["keep.jpg","project.json","frame-123.jpg",link.lastPathComponent], "cache clearing preserves user files, symlinks, and system posters")

}

func runNativeTests(temp: URL, layout: DesktopLayout) throws {
    let ids = layout.spaces.map(\.id)
    let a = ids[0], b = ids[1], c = ids[2]
    let fm = FileManager.default
    let first = WEWallpaper(using:WEProject(file:"a.mov",preview:"",title:"Mock",type:"Video"),
                            where:temp.appendingPathComponent("native-video-case"))
    let slot = ["Content":["Choices":[["Provider":NativeWallpaperSelection.identifier]]]]
    let system = ["Content":["Choices":[["Provider":"default"]]]]
    let index: [String:Any] = ["Spaces":[a.lowercased():["Default":["Desktop":slot]],
                                          b:["Default":["Desktop":system,"Idle":slot]],
                                          c:["Default":["Desktop":slot],"Displays":["Primary":["Desktop":system]]]]]
    check(NativeWallpaperSelection.selected(in:index,layout:layout) == [PictureTarget(space:a,display:"Primary")],
          "lock selection respects explicit system desktop and ignores the screen saver")
    let testIndex = temp.appendingPathComponent("settings.plist")
    let store = NativeWallpaperSelection(url:testIndex)
    check(store.read(layout) == nil, "missing store does not imply consent")
    try PropertyListSerialization.data(fromPropertyList:index,format:.binary,options:0).write(to:testIndex)
    check(store.read(layout)?.count == 1, "native per-space selection available")
    let primary = PictureTarget(space:a,display:"Primary")
    let other = PictureTarget(space:c,display:"Second")
    let previous = ["Primary":a,"Second":c]
    let full = DesktopLayout(spaces:[
        DesktopSpace(id:a,number:1,displayIDs:["Primary"],isCurrent:false),
        DesktopSpace(id:c,number:2,displayIDs:["Second"],isCurrent:false)
    ])
    let active: Set<PictureTarget> = [primary,other]
    check(LockScreenSources.resolve(previous:previous,layout:full,selected:active,assigned:[a,c]) == previous,
          "an app in full screen retains each monitor's last ordinary desktop")
    check(LockScreenSources.resolve(previous:previous,layout:layout,selected:active,assigned:[a,c]).isEmpty,
          "current unassigned desktop clears the old source and a missing monitor")
    check(LockScreenSources.resolve(previous:previous,layout:full,selected:active,assigned:[c]) == ["Second":c],
          "dropping a desktop assignment revokes the full-screen source")
    check(LockScreenSources.resolve(previous:previous,layout:full,selected:[primary],assigned:[a,c]) == ["Primary":a],
          "a selection change in System Settings revokes the stored source")
    check(LockScreenSources.resolve(previous:[:],layout:full,selected:active,assigned:[a,c]).isEmpty,
          "never choose an arbitrary wallpaper in full screen")
    let handoff = temp.appendingPathComponent("private-request")
    try fm.createDirectory(at:first.wallpaperDirectory,withIntermediateDirectories:true)
    try Data([5,6,7]).write(to:first.wallpaperDirectory.appendingPathComponent("a.mov"))
    let sample = LockScreenAsset(wallpaper:first,framing:.fit)!
    let sharedCount = try LockScreenFeed.publish(["Primary":sample,"Second":sample],in:handoff)
    check(sharedCount == 2 && LockScreenFeed.read(handoff)?.resolve("Primary",in:handoff)?.0.framing == "fit",
          "private movie handoff keeps target framing")
    let published = try fm.contentsOfDirectory(atPath:handoff.path)
    check(published.count == 2, "duplicate video across monitors only needs one clone")
    let keep = handoff.appendingPathComponent("keep.jpg")
    try Data([8]).write(to:keep)
    LockScreenFeed.clear(handoff)
    check(fm.fileExists(atPath:keep.path) && !fm.fileExists(atPath:handoff.appendingPathComponent(sample.name).path),
          "clearing the active handoff retains unrelated files")
    let escaped = temp.appendingPathComponent("escaped-request")
    try fm.createSymbolicLink(at:escaped,withDestinationURL:handoff)
    check((try? LockScreenFeed.publish(["Primary":sample],in:escaped)) == nil, "refuse substituted handoff root")
    check(!LockScreenFeed.isAsset("../"+sample.name) && !LockScreenFeed.isAsset("asset-1.mp4"),
          "private handoff identifiers never accept arbitrary paths")
}
