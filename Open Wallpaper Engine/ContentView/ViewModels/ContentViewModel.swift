import SwiftUI

final class ContentViewModel: ObservableObject {
    @AppStorage("SortingSequence") var sortingSequence: WEWallpaperSortingSequence = .increased
    @AppStorage("ExplorerIconSize") var explorerIconSize: Double = 186
    @Published var filters: WallpaperFilters = {
        let defaults = UserDefaults.standard
        var migrated = WallpaperFilters.libraryDefaults
        if let rating = defaults.object(forKey: "FRAgeRating") as? Int {
            migrated.ratings = FRAgeRating(rawValue: rating).intersection(.all)
        }
        if let type = defaults.object(forKey: "FRType") as? Int, type != 63 {
            migrated.types = Set(WallpaperFilters.types.enumerated().compactMap { type & (1 << $0.offset) != 0 ? $0.element : nil })
        }
        return .saved("LibraryFilters", fallback: migrated)
    }() { didSet { filters.save("LibraryFilters") } }
    @Published var query = ""
    @Published var isFilterReveal = false
    @Published var isImporting = false
    @Published var deletion: WEWallpaper?
    @Published var editing: WEWallpaper?

    @Published var section: LibrarySection = .all
    @Published var groupID: UUID?
    @Published var groupEditor: GroupEditorRequest?
    @Published var selection = LibrarySelection()
    var workshopVisible = false

    @MainActor func selectedFolders(_ player: WallpaperViewModel) -> [String]? {
        guard selection.active else { return nil }
        return filtered(player).compactMap { selection.folders.contains($0.folder) ? $0.folder : nil }
    }

    // Play rate, volume, desktop checkboxes and selection changes can all
    // redraw the grid without changing the result of a search.
    private struct ResultKey: Equatable {
        let version: UUID
        let filters: WallpaperFilters
        let query: String
        let section: LibrarySection
        let group: LibraryGroup?
        let reverse: Bool
        let activity: LibraryActivity
        let used: Set<String>
    }
    private var cached: (ResultKey, [WEWallpaper])?

    @MainActor func filtered(_ player: WallpaperViewModel) -> [WEWallpaper] {
        let used = player.usedFolders
        let group = groupID.flatMap { id in player.groups.first { $0.id == id } }
        let reverse = sortingSequence == .decreased
        let key = ResultKey(version: player.libraryVersion, filters: filters, query: query,
                            section: section, group: group, reverse: reverse, activity: player.activity, used: used)
        if let cached, cached.0 == key { return cached.1 }
        var results = section.items(player.library, activity: player.activity, playing: used, reverse: reverse)
        let search = LibrarySearch(query)
        let unrestricted = filters == .libraryDefaults
        if !unrestricted || !search.empty || group != nil {
            results = results.filter { item in
                let folder = item.folder
                return (group?.folders.contains(folder) ?? true) && (unrestricted || filters.accepts(item))
                    && player.matches(folder, search: search, used: used)
            }
        }
        cached = (key, results)
        return results
    }
    func resetLibrarySearch() {
        section = .all
        groupID = nil
        query = ""
        filters = .libraryDefaults
    }
    @MainActor func reveal(_ wallpaper: WEWallpaper, in player: WallpaperViewModel) {
        guard filters.accepts(wallpaper) else {
            player.notice = "这张壁纸已在库中。要查看它，请先调整左侧筛选条件。"
            return
        }
        section = .all
        groupID = nil
        selection.end()
        query = ""
        player.selectedFolder = wallpaper.folder
    }
}
