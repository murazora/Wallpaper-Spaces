// Adapted from Glimmer and Phosphene under MIT. See ../Licenses/ and ../README.md.
import Foundation

// Codable/XPC remapping follows Phosphene's MIT-licensed implementation. The archive
// is produced and consumed only in this process; untrusted archives never reach this helper.
func GWSettingsResponse() -> AnyObject? {
    guard let realClass = objc_getClass("WallpaperSettingsViewModelsXPC") as? AnyClass else { return nil }
    guard let thumbnail = Bundle.main.url(forResource:"LockWallpaper",withExtension:"png") else { return nil }
    let provider = ChoiceProviderID(rawValue: GWBundleID)
    let descriptor = ChoiceIDDescriptor(provider: provider, identifier: GWChoiceID, files: [], configuration: Data(GWChoiceID.utf8))
    let choice = ChoiceID(id: GWChoiceID, descriptor: descriptor)
    let item = SettingsItem(id: choice, localizedName: "Wallpaper Spaces", thumbnail: .image(url: thumbnail),
        choice: ChoiceDescriptor(id: choice, provider: provider, identifier: GWChoiceID, name: "Wallpaper Spaces",
                                 localizedDescription: "锁定时跟随 Wallpaper Spaces 当前桌面", thumbnail: .image(url: thumbnail), isDownloaded: true, options: []),
        contentBadge: .video, showInTopLevel: true, sortOrder: 0, disposability: .none, contextMenu: nil)
    let group = SettingsGroup(id: GroupID(id: "spaces-lock-screen"), items: [item], localizedName: "Wallpaper Spaces",
        disposability: .none, sortOrder: 0, sortID: GroupSortID(id: "spaces-lock-screen"), allChoiceID: nil, shouldHideItemLabels: false, contextMenu: nil, thumbnail: nil)
    let view = SettingsViewModel(groups: [group], refreshPolicy: .default, isModificationDisabled: false)
    let shim = ShimViewModelsXPC(value: SettingsViewModels(desktop: view, screenSaver: nil))
    guard let data = try? NSKeyedArchiver.archivedData(withRootObject: shim, requiringSecureCoding: false) else { return nil }
    return GWDecodeAsClass(data, realClass, "ShimViewModelsXPC") as AnyObject?
}
