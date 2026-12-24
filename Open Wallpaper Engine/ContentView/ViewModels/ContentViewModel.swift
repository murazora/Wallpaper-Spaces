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
    @MainActor func filtered(_ player: WallpaperViewModel) -> [WEWallpaper] {
        section.items(player.library, activity: player.activity, playing: player.usedFolders,
                      reverse: sortingSequence == .decreased)
            .filter { $0.matches(search: query) && filters.accepts($0) }
    }
    func resetLibrarySearch() {
        section = .all
        query = ""
        filters = .libraryDefaults
    }
    @MainActor func reveal(_ wallpaper: WEWallpaper, in player: WallpaperViewModel) {
        guard filters.accepts(wallpaper) else {
            player.notice = "这张壁纸已在库中。要查看它，请先调整左侧筛选条件。"
            return
        }
        section = .all
        query = ""
        player.selectedFolder = wallpaper.folder
    }
}
