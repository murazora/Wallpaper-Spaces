import Foundation

func runScheduleTests(defaults: UserDefaults) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    func local(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    let friday = local(2026, 3, 6, 9)
    let monday = local(2026, 3, 9, 9)
    let a = UUID().uuidString, b = UUID().uuidString
    let entry = DesktopSchedule(minute: 540, days: DesktopSchedule.workdays, targets: [a,b],
                                action: .wallpaper("Dawn"), now: friday)
    check(entry.valid && entry.timeLabel == "09:00", "validated 24-hour time")
    check(entry.next(after: friday, calendar: cal) == monday, "weekdays keep local time across spring DST")
    check(entry.latestDue(at: friday.addingTimeInterval(1), calendar: cal) == nil, "creation at a trigger does not replay it")
    check(entry.latestDue(at: monday.addingTimeInterval(-1), calendar: cal) == nil, "no early schedule on Sunday or Monday")
    check(entry.latestDue(at: monday, calendar: cal) == monday, "trigger on exact minute")
    check(entry.latestDue(at: local(2026, 6, 7, 12), calendar: cal) == local(2026, 6, 5, 9),
          "restart after months chooses only the most recent occurrence")
    var handled = entry
    handled.handledThrough = monday
    check(handled.latestDue(at: monday.addingTimeInterval(200), calendar: cal) == nil, "handled times stay consumed")
    check(handled.latestDue(at: friday, calendar: cal) == nil, "clock rollback does not replay events")
    let weekend = DesktopSchedule(minute: 150, days: DesktopSchedule.weekend, targets: [a],
                                   action: .system, now: friday)
    check(weekend.next(after: local(2026, 3, 8), calendar: cal) == local(2026, 3, 8, 3),
          "spring-forward gap maps to the first available minute")
    let fall = DesktopSchedule(minute: 90, days: [1], targets: [a], action: .system, now: local(2026, 10, 30))
    let first = local(2026, 11, 1).addingTimeInterval(90 * 60)
    check(fall.next(after: local(2026, 11, 1), calendar: cal) == first, "fall-back chooses the first 01:30")
    check(fall.latestDue(at: first.addingTimeInterval(3600), calendar: cal) == first, "second 01:30 is not a new occurrence")
    check(fall.next(after: first, calendar: cal) == local(2026, 11, 8, 1, 30), "weekly wrap around on a repeated hour")
    let midnight = DesktopSchedule(minute: 0, days: [1], targets: [a], action: .system, now: friday)
    check(midnight.next(after: friday, calendar: cal) == local(2026, 3, 8), "midnight belongs to the new day")
    var other = DesktopSchedule(minute: 540, days: DesktopSchedule.everyday, targets: [a], action: .system, now: friday)
    check(other.conflicts(with: entry) && !entry.conflicts(with: entry), "conflicts require a second rule and overlapping scope")
    other.targets = [UUID().uuidString]
    check(!other.conflicts(with: entry), "the same minute is legal on different Spaces")
    other.targets = [a]
    other.days = DesktopSchedule.weekend
    check(!other.conflicts(with: entry), "the same time works on disjoint weekdays")
    other.days = DesktopSchedule.everyday
    other.enabled = false
    check(other.next(after: friday, calendar: cal) == nil && !other.conflicts(with: entry)
          && other.latestDue(at: monday, calendar: cal) == nil, "disabled schedule has no work")
    other.enabled = true
    other.minute = 600
    let due = DesktopSchedule.due([entry, other, weekend], at: local(2026, 3, 9, 11), calendar: cal)
    check(due.count == 3 && due[0].targets == [a] && due[1].targets == [b] && due[2].targets.isEmpty,
          "latest entry wins per desktop including a superseded weekend event")
    var invalid = entry
    invalid.days = []
    check(!invalid.valid, "disallow empty weekdays")
    invalid.days = [0, 8]
    check(!invalid.valid, "disallow unknown weekdays")
    invalid = entry
    invalid.minute = 1440
    check(!invalid.valid && invalid.next(after: friday, calendar: cal) == nil, "disallow 24:00")
    invalid = entry
    invalid.targets = ["desktop 1"]
    check(!invalid.valid, "an ordinal is never a stable desktop identifier")
    invalid = entry
    invalid.action = .wallpaper("../Dawn")
    check(!invalid.valid, "schedule uses a local library key")
    DesktopSchedule.save([invalid, entry, entry, other, weekend], to: defaults)
    check(DesktopSchedule.load(from: defaults) == [entry, other, weekend], "schedule store tolerates damaged or duplicate entries")
    DesktopSchedule.save([], to: defaults)
    check(PauseDuration.allCases.map { $0.until(monday).timeIntervalSince(monday) } == [900,1800,3600,7200],
          "temporary pause uses elapsed minutes")
}

func runOrganizationTests(defaults: UserDefaults, temp: URL) {
    let items = ["A", "B", "C", "D", "E"]
    var selection = LibrarySelection()
    selection.toggle("D", in: items, extending: true, previous: "B")
    check(selection.active && selection.folders == ["B","C","D"], "Shift starts from the current preview")
    selection.toggle("C", in: items, extending: false)
    check(selection.folders == ["B","D"], "toggle one item out of a range")
    selection.toggle("A", in: items, extending: true)
    check(selection.folders == ["A","B","C","D"], "backwards range extends existing selection")
    selection.reconcile(["D","E"])
    check(selection.folders == ["D"] && selection.anchor == nil, "filtering drops both hidden selections and range anchor")
    selection.toggle("B", in: ["D","E"], extending: true)
    check(selection.folders == ["D"], "stale grid tap ignored")
    selection.selectAll(["D","E"])
    check(selection.folders == ["D","E"], "select all is restricted to visible folders")
    selection.end()
    check(!selection.active && selection.folders.isEmpty, "leaving selection clears the batch")
    var activity = LibraryActivity()
    activity.setFavorite(true, for: ["A","C"])
    activity.setFavorite(true, for: ["B","C"])
    activity.setFavorite(false, for: ["B"])
    check(activity.favorites == ["A","C"] && activity.recent.isEmpty, "bulk favorites are idempotent and independent of recents")
    let group = LibraryGroup(id: UUID(), name: "Night", folders: ["A","C"])
    LibraryGroup.save([group,group,LibraryGroup(id: UUID(),name:"",folders:[])], to: defaults)
    check(LibraryGroup.load(from: defaults) == [group], "local group store ignores duplicate or empty records")
    LibraryGroup.save([], to: defaults)
    let record = WEProject(file: "movie.mp4", preview: "cover.jpg", tags: ["Nature", "Pixel art"],
                           title: "Café — 夜空 Blue Moon", workshopid: .int(123456), type: "Video")
    let wallpaper = WEWallpaper(using: record, where: temp.appendingPathComponent("Aurora"))
    let doc = LibrarySearch.Document(wallpaper)
    func match(_ query: String) -> Bool { LibrarySearch(query).matches(doc, favorite: true, playing: false) }
    check(match("  CAFE 夜空  Aurora   #nature "), "case and accent insensitive multi-field search")
    check(match("type:Video tag:\"Pixel art\" id:123456 is:favorite -is:playing"), "combine exact ID, type, tags and local status")
    check(match("类型：视频 标签：nature 状态：收藏 -状态：使用中"), "Chinese aliases and full-width colon")
    check(match("“blue moon” -cloud") && !match("\"moon blue\""), "quoted phrase order and excluded tokens")
    check(match("1234") && !match("id:1234"), "bare IDs are partial while explicit IDs match exactly")
    check(!match("-#nature") && !match("is:playing") && !match("type:场景") && !match("#Aurora"), "negative field checks")
    check(match("   ") && match("“blue moon") && !match("other:blue"), "empty query, unfinished phrase and unknown prefix")
    check(!match("\"aurora 123456\""), "quoted phrases cannot cross metadata fields")
    check(LibrarySearch("is:playing -is:favorite").matches(doc, favorite: false, playing: true), "live status can change without rebuilding the index")
}
