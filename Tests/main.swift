import Foundation

var checks = 0
func check(_ truth: @autoclosure () -> Bool, _ reason: String) {
    precondition(truth(), reason)
    checks += 1
    print("PASS", reason)
}

for major in [13, 14, 15, 27] {
    let support = DesktopSupport(version: major, includesProvider: true)
    check(!support.systemPictures && !support.lockScreen, "do not use Tahoe wallpaper SPI on macOS \(major)")
}
check(DesktopSupport(version: 26, includesProvider: true).lockScreen, "Tahoe can use an installed provider")
let noExtension = DesktopSupport(version: 26, includesProvider: false)
check(noExtension.systemPictures && !noExtension.lockScreen, "a missing provider never exposes lock-screen setup")
let a = UUID().uuidString, b = UUID().uuidString, c = UUID().uuidString
let full = UUID().uuidString
func row(_ id: String, _ index: Int, type: Int = 0) -> [String: Any] {
    ["uuid": id, "type": type, "ManagedSpaceID": index]
}
let first = row(a, 23), second = row(b, 27), third = row(c, 42)
let video = row(full, 49, type: 4)
func display(_ key: String, _ rows: [[String: Any]], _ current: [String: Any]) -> [String: Any] {
    ["Display Identifier": key, "Spaces": rows, "Current Space": current]
}
let original = display("Primary", [first, video, second, third], second)
let layout = DesktopLayout.parse([original], screens: ["Primary"], separate: true)
check(layout.spaces.map(\.id) == [a,b,c], "exclude fullscreen Space")
check(layout.spaces.map(\.number) == [1,2,3], "only normal desktops receive ordinals")
check(layout.current == [b], "current Space is independent of ordinal")
let ephemeral = DesktopLayout.parse([display("Main", [first,video], video)], screens: ["Primary"], separate: true)
check(ephemeral.current.isEmpty, "fullscreen has no active background")
let separate = DesktopLayout.parse([original, display("Other", [row(full, 80)], row(full, 80))],
                                   screens: ["Primary","Other"], separate: true)
check(separate.current == [b,full], "active Space tracked on each display")
let shared = DesktopLayout.parse([original], screens: ["Primary","Other"], separate: false)
check(shared.spaces[0].displayIDs == ["Primary","Other"], "shared Spaces span screens")
let invalid = DesktopLayout.parse([display("Main", [first,first,[:],row("", 1)], [:])], screens: ["A"], separate: true)
check(invalid.spaces.count == 1 && invalid.current.isEmpty, "missing or duplicate identifiers never create aliases")
let rowDrop = WallpaperDropTarget.desktop(a)
let screenDrop = WallpaperDropTarget.display("Primary")
check(rowDrop.resolve(in: layout)?.id == a, "row drop targets its inactive desktop")
check(screenDrop.resolve(in: layout)?.id == b, "screen drop uses the active desktop")
check(WallpaperDropTarget.display("Other").resolve(in: separate)?.id == full, "drop on secondary display uses that display")
check(WallpaperDropTarget.display("Other").resolve(in: shared)?.id == b, "shared Space resolves from either display")
check(screenDrop.resolve(in: ephemeral) == nil, "reject desktop drop in fullscreen")
check(WallpaperDropTarget.desktop(c).resolve(in: ephemeral) == nil, "reject a deleted row instead of applying to its replacement")
check(WallpaperDropTarget.display("Detached").resolve(in: layout) == nil, "ignore a disconnected display")
let ambiguous = DesktopLayout(spaces: [layout.spaces[1], layout.spaces[1]])
check(screenDrop.resolve(in: ambiguous) == nil, "ignore ambiguous screen during transition")
let suite = "DesktopTests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var saved = DesktopAssignments(defaults: defaults)
check(saved.folders.isEmpty, "fresh install leaves all desktops untouched")
saved.assign("one", to: [a,b,full], in: layout)
check(saved.folders == [a:"one", b:"one"], "multi-apply ignores non-desktop spaces")
saved.assign("two", to: [b], in: layout)
saved.save(defaults)
var loaded = DesktopAssignments(defaults: defaults)
check(loaded.folders == [a:"one",b:"two"], "different videos survive relaunch")
let reordered = DesktopLayout.parse([display("Main", [third,row(b,103),row(a,109)], row(a,109))],
                                    screens: ["Primary"], separate: true)
check(rowDrop.resolve(in: reordered)?.id == a && rowDrop.resolve(in: reordered)?.number == 3, "row follows UUID across reorder")
check(screenDrop.resolve(in: reordered)?.id == a, "screen target follows a switch during drag")
check(loaded.folders[reordered.spaces[2].id] == "one", "reorder and new numeric IDs preserve assignments")
loaded.assign(nil, to: [a], in: reordered)
check(loaded.folders == [b:"two"], "restore a single desktop")
loaded.assign("two", to: [a,c], in: reordered)
loaded.assign(nil, to: [a,b], in: reordered)
check(loaded.folders == [c:"two"], "restore subset without clearing others")
loaded.forget("two")
check(loaded.folders.isEmpty, "removed wallpaper releases all references")

let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let dir = temp.appendingPathComponent("中文项目")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
let json = dir.appendingPathComponent("project.json")
func mock(_ file: String) throws {
    let item = WEProject(file: file, preview: "preview.jpg", title: "测试壁纸", type: "video")
    try JSONEncoder().encode(item).write(to: json)
}
try mock("视频.mp4")
check(WEWallpaper.read(dir)?.media == nil, "missing media has no playback URL")
try Data().write(to: dir.appendingPathComponent("视频.mp4"))
check(WEWallpaper.read(dir)?.media?.lastPathComponent == "视频.mp4", "Unicode project and video paths")
let customProject = #"{"file":".\\视频.mp4","title":"图","type":"Video","general":{"properties":{"schemecolor":{"value":true}}},"tags":["Nature",null],"workshopid":1234567,"version":5}"#
try Data(customProject.utf8).write(to:json)
let custom = WEWallpaper.read(dir)
check(custom?.media?.lastPathComponent == "视频.mp4" && custom?.project.tags == ["Nature"] &&
      custom?.project.version == 5 && custom?.steamID == "1234567","Windows projects with untyped custom properties")
check(WEWallpaper.relative(#"..\escape.mov"#) == nil && WEWallpaper.relative(#"C:\media\file.mp4"#) == nil &&
      WEWallpaper.relative(#"\\share\video"#) == nil && WEWallpaper.relative("dir/../test") == nil,
      "reject Windows drives and traversal before checking scene packages")
if let custom {
    check(custom.id != WEWallpaper(using:custom.project,where:temp.appendingPathComponent("copy")).id,
          "equal manifests in different folders retain different identities")
}
let outside = temp.appendingPathComponent("outside.mp4")
try Data().write(to: outside)
try mock("../outside.mp4")
check(WEWallpaper.read(dir)?.media == nil, "no project path traversal")
try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("link.mp4"), withDestinationURL: outside)
try mock("link.mp4")
check(WEWallpaper.read(dir)?.media == nil, "no symlink escapes")
let id = "3466701357"
let url = "https://steamcommunity.com/sharedfiles/filedetails/?id=" + id + "&searchtext=water"
check(WorkshopSearch.itemID(url) == id, "canonical Workshop detail link with tracking")
check(WorkshopSearch.itemID(id) == id, "numeric Workshop ID")
check(WorkshopSearch.itemID("2024") == nil, "short numeric query stays a search")
check(WorkshopSearch.itemID("https://steamcommunity.com.other.test/sharedfiles/filedetails/?id=3466701357") == nil, "reject lookalike links")
check(WorkshopAPI.ids(in: "filedetails/?id=1234567 filedetails/?id=1234567 filedetails/?id=6543210") == ["1234567","6543210"], "deduplicate guest page preserving order")
var query = WorkshopSearch(text: "风 + 海&星")
query.filters.types = ["Video"]
query.filters.sizes = ["3840 x 2160"]
check(query.publicURL.absoluteString.contains("%2B") && query.publicURL.absoluteString.contains("%26"), "escape Workshop search")
check(query.parameters["query_type"] as? Int == 12, "client text-search ranking")
check(query.requiredTags == ["Everyone","Video","3840 x 2160"], "combined rating, category and resolution")
var detail: SteamObject = ["title":"海", "consumer_app_id":431960, "publishedfileid":id, "result":1,
                           "file_size":"45000","preview_url":"https://example.invalid/preview",
                           "tags":[["tag":"Video"],["tag":"Everyone"]]]
let entry = WorkshopItem(detail)!
check(entry.supported && entry.size == 45000 && entry.thumbnail == nil, "untrusted thumbnail never loaded")
detail["consumer_app_id"] = 1234
check(WorkshopItem(detail) == nil, "reject another game's Workshop items")
detail["consumer_app_id"] = 431960
detail["tags"] = [["tag":"Scene"]]
let scene = WorkshopItem(detail)!
check(scene.supported && scene.proxy.isScene, "allow scene projects as scenes")
check(!WallpaperFilters().accepts(scene), "restrict missing rating on discovery")
check(FRAgeRating.classification(["Everyone","mature"]) == .mature, "prefer stricter conflicting tag")
check(FRAgeRating.classification(["partial nudity"]) == .partialNudity, "legacy second rating")
check(FRAgeRating.classification(["Questionable"]) == .partialNudity, "current second rating")
check(FRAgeRating.all.accepts(["Unknown"]) && !FRAgeRating.everyone.accepts(["Unknown"]), "unknown ratings")
var multi = WorkshopSearch()
multi.filters.ratings = [.everyone, .partialNudity]
multi.filters.types = ["Scene","Web"]
check(multi.requiredTags.isEmpty && multi.excludedTags == ["Mature","Video","Application"], "unions across types and ratings")
check(multi.parameters["excludedtags"] as? [String] == multi.excludedTags, "client exclusions")
check(multi.publicURL.absoluteString.contains("Mature"), "guest exclusions")
check(multi.filters.matches(tags:["Scene","Everyone"],kind:"Scene",rating:.everyone), "include allowed tagged scene")
check(!multi.filters.matches(tags:["Scene","Mature"],kind:"Scene",rating:.mature), "exclude unselected rating")
check(!multi.filters.matches(tags:["Video","Everyone"],kind:"Video",rating:.everyone), "exclude unselected type")
multi.filters.ratings = .partialNudity
check(multi.requiredTags == ["Questionable"], "single secondary selection")
multi.filters.ratings = .mature
check(multi.requiredTags == ["Mature"], "single third selection")
multi.filters.ratings = []
check(multi.filters.empty && !multi.filters.accepts(entry), "empty filters cannot broaden results")
multi.filters.ratings = .everyone
multi.filters.genres = ["Nature","Anime"]
multi.filters.sizes = ["Dual 5120 x 1440"]
check(multi.filters.matches(tags:["Nature","Dual 5120 x 1440"],kind:"Scene",rating:.everyone), "multiple genre union with resolution")
check(!multi.filters.matches(tags:["Nature","5120 x 1440"],kind:"Scene",rating:.everyone), "keep display group distinct")
let filterData = try JSONEncoder().encode(multi.filters)
let decodedFilters = try JSONDecoder().decode(WallpaperFilters.self, from:filterData)
check(decodedFilters == multi.filters, "preserve checkbox selections")
var mobile = detail
mobile["tags"] = [["tag":"Everyone"],["tag":"Scene"]]
mobile["kvtags"] = [["key":"app_workshop_eula_version","value":"3"]]
var mobileFilter = WallpaperFilters()
mobileFilter.only = ["Mobile"]
check(mobileFilter.accepts(WorkshopItem(mobile)!) && !mobileFilter.accepts(entry), "Steam mobile support")
mobile["tags"] = [["tag":"Scene"],["tag":"Preset"]]
check(WorkshopItem(mobile)?.supported == false, "presets require their base wallpaper")
check(WorkshopItem.parse([detail], matching: ["Everyone"]).isEmpty, "filter public browsing by rating")
let staging = temp.appendingPathComponent("test-download")
try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
let manifest = staging.appendingPathComponent("project.json")
func manifestFile(_ file: String, _ type: String) throws {
    try JSONSerialization.data(withJSONObject: ["file": file, "type": type, "title": "海", "general": ["other":true]]).write(to: manifest)
}
try Data([0x01]).write(to: outside)
try manifestFile("../outside.mp4", "video")
check((try? entry.prepare(staging)) == nil, "reject escaped download")
try manifestFile("index.html", "web")
check((try? entry.prepare(staging)) == nil, "never substitute Web for Video")
try manifestFile("海.mp4", "Video")
try Data([0x01]).write(to: staging.appendingPathComponent("海.mp4"))
let dangerous = staging.appendingPathComponent("tool.exe")
try Data().write(to: dangerous)
check((try? entry.prepare(staging)) == nil, "reject executables")
try FileManager.default.removeItem(at: dangerous)
try FileManager.default.createSymbolicLink(at: dangerous, withDestinationURL: outside)
check((try? entry.prepare(staging)) == nil, "reject linked files in download")
try FileManager.default.removeItem(at: dangerous)
let prepared = try entry.prepare(staging)
check(prepared.project.workshopid == .string(id) && prepared.media != nil, "normalize incomplete project in staging")
let committed = try entry.commit(staging, library: temp)
check(committed.folder == "Steam-" + id && committed.title == "海", "import to separate folder")
check((try? entry.commit(dir, library: temp)) == nil && WEWallpaper.read(dir) != nil, "never overwrite existing library folder")
detail["tags"] = [["tag":"Web"]]
let web = WorkshopItem(detail)!
try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
try manifestFile("index.html", "web")
try Data("<html>test</html>".utf8).write(to: staging.appendingPathComponent("index.html"))
let preparedWeb = try web.prepare(staging)
check(preparedWeb.isWeb && preparedWeb.media != nil, "preserve Web type for user approval")
try FileManager.default.removeItem(at: staging)
try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
try manifestFile("scene.json","scene")
let pkg = staging.appendingPathComponent("scene.pkg")
try Data("not a scene".utf8).write(to: pkg)
check((try? scene.prepare(staging)) == nil, "reject foreign packages")
try Data([8,0,0,0] + Array("PKGV0022".utf8)).write(to: pkg)
let preparedScene = try scene.prepare(staging)
check(preparedScene.isScene && preparedScene.media?.lastPathComponent == "scene.pkg", "package resolves for scene.json")
let sceneManifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? SteamObject
check((sceneManifest?["general"] as? SteamObject)?["other"] as? Bool == true, "preserve author metadata")
try FileManager.default.removeItem(at: pkg)
try Data("{}".utf8).write(to: staging.appendingPathComponent("scene.json"))
check(preparedScene.media?.lastPathComponent == "scene.json", "allow loose scene")
try manifestFile("../outside.json","scene")
try Data("{}".utf8).write(to: temp.appendingPathComponent("outside.json"))
check(WEWallpaper.read(staging)?.media == nil, "reject escaped scene paths")

// Run the menu-bar recovery tests against a delayed, per-display wallpaper
// agent. No test reads or writes the host's desktop configuration.
final class TestPictures: PictureAccess {
    var values: [PictureTarget: PictureSettings] = [:]
    var writes: [(PictureTarget, PictureSettings)] = []
    func read(_ target: PictureTarget) -> PictureSettings? { values[target] }
    func write(_ value: PictureSettings, to target: PictureTarget) -> Bool {
        writes.append((target, value))
        return true
    }
    func deliver() {
        let (target, value) = writes.last!
        values[target] = value
    }
}

do {
    let store = TestPictures()
    let primary = PictureTarget(space: a, display: "Primary")
    let secondary = PictureTarget(space: b, display: "Primary")
    let other = PictureTarget(space: a, display: "Secondary")
    let root = temp.appendingPathComponent("MenuBarPictures")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let frame = root.appendingPathComponent("frame-a.jpg")
    let next = root.appendingPathComponent("frame-b.jpg")
    for url in [frame, next] { try Data([1,2,3]).write(to: url) }
    let original: PictureSettings = ["ImageFilePath": "/旧墙纸.tiff", "Placement": "Fit",
                                     "BackgroundColor": [0.3,0.2,0.1]]
    store.values = [primary: original, secondary: [:]]
    var ledger = try PictureLedger(root: root, access: store)
    check(ledger.synchronize(primary, desired: nil) == .done && store.writes.isEmpty, "opt-out leaves all original pictures alone")
    check(ledger.synchronize(other, desired: frame) == .unavailable && store.writes.isEmpty, "a missing display cannot redirect an update")
    check(ledger.synchronize(primary, desired: dir) == .storageError && ledger.targets.isEmpty, "reject an invalid poster before changing anything")
    check(ledger.synchronize(primary, desired: frame) == .waiting, "submit poster after saving original")
    ledger = try PictureLedger(root: root, access: store)
    check(ledger.targets == [primary], "original survives termination before confirmation")
    check(ledger.synchronize(primary, desired: frame, issueWrite: false) == .waiting && store.writes.count == 1, "poll without submitting a duplicate")
    store.deliver()
    check(ledger.synchronize(primary, desired: frame) == .done && store.writes.count == 1, "repeated assignments reuse the poster")
    check(ledger.synchronize(secondary, desired: next) == .waiting && store.writes.last?.0 == secondary, "separate desktops use separate images")
    store.deliver()
    check(ledger.synchronize(secondary, desired: next) == .done, "confirm second desktop")
    check(ledger.synchronize(primary, desired: next) == .waiting, "changing video replaces the first poster")
    store.deliver()
    ledger = try PictureLedger(root: root, access: store)
    check(ledger.synchronize(primary, desired: nil) == .waiting && store.writes.last?.0 == primary, "restore just one desktop after a restart")
    store.deliver()
    check(ledger.synchronize(primary, desired: nil) == .done && ledger.targets == [secondary] &&
          (store.values[primary]! as NSDictionary).isEqual(to: original), "preserve original placement and color across video changes")
    check(ledger.synchronize(secondary, desired: nil) == .waiting && store.writes.last!.1.isEmpty, "restore an empty system configuration as supplied")
    store.deliver()
    check(ledger.synchronize(secondary, desired: nil) == .done && ledger.targets.isEmpty, "clear the record only on verified recovery")
    _ = ledger.synchronize(secondary, desired: frame)
    store.deliver()
    _ = ledger.synchronize(secondary, desired: frame)
    _ = ledger.synchronize(secondary, desired: nil)
    check(ledger.synchronize(secondary, desired: nil, issueWrite: false) == .waiting &&
          ledger.targets == [secondary], "keep recovery data if the system ignores an empty restore")
    if FileManager.default.isReadableFile(atPath: PictureLedger.systemImage.path) {
        check(ledger.synchronize(secondary, desired: nil, retryEmptyRestore: true) == .waiting &&
              PictureLedger.path(store.writes.last!.1) == PictureLedger.systemImage.path, "use the bundled system image only as a fallback")
        store.deliver()
        ledger = try PictureLedger(root: root, access: store)
        check(ledger.synchronize(secondary, desired: nil) == .defaultImage && ledger.targets.isEmpty, "recognize fallback on read-back after relaunch")
        ledger = try PictureLedger(root:root, access:store)
        check(ledger.synchronize(secondary,desired:next) == .waiting &&
              ledger.synchronize(secondary,desired:next,issueWrite:false) == .waiting,
              "keep empty default during a new poster submission")
        store.deliver()
        check(ledger.synchronize(secondary,desired:next) == .done &&
              ledger.synchronize(secondary,desired:nil) == .waiting && store.writes.last?.1.isEmpty == true,
              "reapply after default fallback still restores the original empty settings first")
        store.deliver()
        _ = ledger.synchronize(secondary,desired:nil)
    }
    _ = ledger.synchronize(primary, desired: frame)
    store.deliver()
    _ = ledger.synchronize(primary, desired: nil)
    let countBeforeRetry = store.writes.count
    check(ledger.synchronize(primary, desired: nil, retryEmptyRestore: true) == .waiting &&
          store.writes.count == countBeforeRetry, "never substitute a default for an original photo")
    store.deliver()
    _ = ledger.synchronize(primary, desired: nil)
    for manual in [original, ["ImageFilePath": "/new/user.jpg"]] {
        _ = ledger.synchronize(primary, desired: frame)
        store.deliver()
        _ = ledger.synchronize(primary, desired: frame)
        store.values[primary] = manual
        let count = store.writes.count
        check(ledger.synchronize(primary, desired: next) == .manualChange && store.writes.count == count && ledger.targets.isEmpty, "manual selection wins, including reselecting the original")
    }
    store.values[primary] = [:]
    ledger.rememberForNative(primary,original:original)
    ledger.rememberForNative(primary,original:["ImageFilePath":frame.path])
    check(ledger.synchronize(primary,desired:nil,nativeSelected:true) == .waiting &&
          PictureLedger.path(store.writes.last!.1) == "/旧墙纸.tiff", "native lock provider restores the recorded original")
    store.deliver()
    check(ledger.synchronize(primary,desired:nil) == .done && ledger.targets.isEmpty,
          "native restore verified before forgetting")
    check(ledger.synchronize(primary,desired:frame,nativeSelected:true) == .unsafeOriginal,
          "never replace a newly selected native wallpaper without a usable original")
    store.values[primary] = ["ImageFilePath": frame.path]
    check(ledger.synchronize(primary, desired: next) == .unsafeOriginal, "never use an orphaned poster as an original")
    store.values[primary] = ["ImageFilePath": "/rotating/folder", "ChangeTime": 60]
    check(ledger.synchronize(primary, desired: frame) == .unsafeOriginal, "leave rotating wallpapers alone")
    store.values[primary] = ["UnknownProvider": true]
    check(ledger.synchronize(primary, desired: frame) == .unsafeOriginal, "leave unknown wallpaper metadata alone")
    try Data([0]).write(to: root.appendingPathComponent("originals.plist"))
    check((try? PictureLedger(root: root, access: store)) == nil, "corrupt recovery data disables system changes")
}
try runPlaybackTests(layout: layout, defaults: defaults, temp: temp)
try runTransferTests(temp: temp)
try runNativeTests(temp:temp,layout:layout)
runScheduleTests(defaults: defaults)
runOrganizationTests(defaults: defaults, temp: temp)
print("\(checks) checks passed")
