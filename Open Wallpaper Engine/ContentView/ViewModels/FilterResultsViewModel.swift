import Foundation

/// Steam uses English tag names in both the public feed and SteamKit.
/// Each checkbox group is a union, and different groups intersect.
struct WallpaperFilters: Codable, Equatable {
    static let types = ["Scene","Video","Web","Application"]
    static let typeLabels = ["场景","视频","网页","应用程序"]
    static let resolutions: [(String, [String])] = [
        ("宽屏", ["Standard Definition", "1280 x 720", "1366 x 768", "1920 x 1080", "2560 x 1440", "3840 x 2160"]),
        ("超宽屏", ["Ultrawide Standard Definition", "Ultrawide 2560 x 1080", "Ultrawide 3440 x 1440"]),
        ("双显示器", ["Dual Standard Definition", "Dual 3840 x 1080", "Dual 5120 x 1440", "Dual 7680 x 2160"]),
        ("三显示器", ["Triple Standard Definition", "Triple 4096 x 768", "Triple 5760 x 1080", "Triple 7680 x 1440", "Triple 11520 x 2160"]),
        ("竖屏 / 手机", ["Portrait Standard Definition", "Portrait 720 x 1280", "Portrait 1080 x 1920", "Portrait 1440 x 2560", "Portrait 2160 x 3840"]),
        ("", ["Other resolution", "Dynamic resolution"])
    ]
    static let sizes = resolutions.flatMap { $0.1 }
    static let genres = ["Abstract","Animal","Anime","Cartoon","CGI","Cyberpunk","Fantasy","Game",
                         "Girls","Guys","Landscape","Medieval","Memes","MMD","Music","Nature","Pixel art",
                         "Relaxing","Retro","Sci-Fi","Sports","Technology","Television","Vehicle","Unspecified"]
    static let genreLabels = ["抽象","动物","动漫","卡通","CGI","赛博朋克","奇幻","游戏","女孩","男孩","风景",
                              "中世纪","表情包","MMD","音乐","自然","像素艺术","放松","复古","科幻","运动","科技","电视","车辆","未指定"]
    static let sources = ["官方","创意工坊","我的壁纸"]

    var types = Set(Self.types)
    var categories: Set<String> = ["Wallpaper","Preset"]
    var ratings: FRAgeRating = .everyone
    var sizes = Set(Self.sizes)
    var genres = Set(Self.genres)
    var only: Set<String> = []
    var sources = Set(Self.sources)

    static var libraryDefaults: Self {
        var value = Self()
        value.ratings = .all
        return value
    }

    static func saved(_ key: String, fallback: Self = Self()) -> Self {
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONDecoder().decode(Self.self, from: data) else { return fallback }
        return stored
    }

    func save(_ key: String) {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: key) }
    }

    var empty: Bool { types.isEmpty || categories.isEmpty || ratings.isEmpty || sizes.isEmpty || genres.isEmpty || sources.isEmpty }

    var requiredTags: [String] {
        var result: [String] = []
        if ratings.selected.count == 1 { result.append(ratings.selected[0].tag) }
        for group in [types, categories, sizes, genres] where group.count == 1 { result.append(contentsOf: group) }
        if only.count == 1 && !only.contains("Mobile") { result += only.sorted() }
        return result
    }

    var excludedTags: [String] {
        var result = ratings.selected.count > 1 ? ratings.excluded : []
        // Type and resolution tags are exclusive. Genre tags can co-exist.
        if types.count > 1 { result += Self.types.filter { !types.contains($0) } }
        if sizes.count > 1 { result += Self.sizes.filter { !sizes.contains($0) } }
        if only == ["Mobile"] { result = Array(Set(result + ["Application", "Web"])).sorted() }
        return result
    }

    func matches(tags: [String], kind: String, rating: FRAgeRating?, source: String = "创意工坊") -> Bool {
        guard !empty, sources.contains(source),
              types.contains(kind) || (types == Set(Self.types) && kind == "Other"),
              (ratings == .all || rating.map({ ratings.contains($0) }) == true) else { return false }
        let keys = Set(tags.map { $0.lowercased() })
        guard categories.contains(keys.contains("preset") ? "Preset" : "Wallpaper"),
              only.isEmpty || only.contains(where: { keys.contains($0.lowercased()) }) else { return false }
        if sizes.count != Self.sizes.count {
            let key = Self.sizes.first { keys.contains($0.lowercased()) } ?? "Other resolution"
            guard sizes.contains(key) else { return false }
        }
        if genres.count != Self.genres.count {
            let present = Self.genres.filter { keys.contains($0.lowercased()) }
            guard present.isEmpty ? genres.contains("Unspecified") : !genres.isDisjoint(with: present) else { return false }
        }
        return true
    }

    func accepts(_ item: WorkshopItem) -> Bool {
        matches(tags: item.tags, kind: item.kind, rating: FRAgeRating.classification(item.tags))
    }
    func accepts(_ item: WEWallpaper) -> Bool {
        let tags = item.project.tags ?? []
        let source = tags.contains("Official") ? "官方" : item.project.workshopid == nil ? "我的壁纸" : "创意工坊"
        return matches(tags: tags, kind: item.isScene ? "Scene" : item.isWeb ? "Web" : "Video",
                       rating: item.rating, source: source)
    }
}
