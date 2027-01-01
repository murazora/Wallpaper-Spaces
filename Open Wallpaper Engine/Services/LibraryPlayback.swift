import Foundation

/// All paths in this file are library folder identifiers. The player resolves
/// them against the current library before opening a file or a web project.
struct LibraryActivity: Equatable, Codable {
    private static let key = "LibraryActivity.v1"
    private(set) var favorites = Set<String>()
    private(set) var recent: [String] = []

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
    mutating func toggleFavorite(_ folder: String) {
        if !favorites.insert(folder).inserted { favorites.remove(folder) }
    }
    mutating func setFavorite(_ enabled: Bool, for folders: Set<String>) {
        if enabled { favorites.formUnion(folders) } else { favorites.subtract(folders) }
    }
    mutating func record(_ folder: String) {
        guard recent.first != folder else { return }
        recent.removeAll { $0 == folder }
        recent.insert(folder, at: 0)
        recent = Array(recent.prefix(50))
    }
    mutating func forget(_ folder: String) {
        favorites.remove(folder)
        recent.removeAll { $0 == folder }
    }
    mutating func clearRecents() { recent.removeAll() }
}

enum LibrarySection: String, CaseIterable, Identifiable {
    case all = "全部", favorites = "本机收藏", recent = "最近使用", playing = "正在使用"
    var id: Self { self }
    var icon: String {
        switch self {
        case .all: "square.grid.2x2"
        case .favorites: "heart"
        case .recent: "clock"
        case .playing: "desktopcomputer"
        }
    }
    func items(_ library: [WEWallpaper], activity: LibraryActivity, playing: Set<String>,
               reverse: Bool) -> [WEWallpaper] {
        let result: [WEWallpaper]
        switch self {
        case .all: result = library
        case .favorites: result = library.filter { activity.favorites.contains($0.folder) }
        case .playing: result = library.filter { playing.contains($0.folder) }
        case .recent:
            let items = Dictionary(library.map { ($0.folder, $0) }, uniquingKeysWith: { first, _ in first })
            return activity.recent.compactMap { items[$0] }
        }
        return reverse ? Array(result.reversed()) : result
    }
}

struct DesktopRotation: Codable, Equatable {
    static let choices = [0, 60, 300, 900, 1800, 3600, 10800, 21600, 86400]
    static func intervalLabel(_ seconds: Int) -> String {
        if seconds == 0 { return "手动切换" }
        if seconds == 86400 { return "每天" }
        if seconds >= 3600 { return "每 \(seconds / 3600) 小时" }
        return "每 \(seconds / 60) 分钟"
    }
    private(set) var folders: [String]
    let seconds: Int
    let shuffled: Bool
    private(set) var deadline: Date?
    private var bag: [String]
    private var history: [String]

    init?(folders: [String], seconds: Int, shuffled: Bool, now: Date = Date()) {
        var seen = Set<String>()
        let unique = folders.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard unique.count >= 2, Self.choices.contains(seconds) else { return nil }
        self.folders = unique
        self.seconds = seconds
        self.shuffled = shuffled
        bag = []
        history = []
        reschedule(after: now)
    }

    var valid: Bool {
        folders.count >= 2 && !folders.contains("") && Set(folders).count == folders.count
        && Self.choices.contains(seconds) && (seconds == 0) == (deadline == nil)
    }
    func due(at now: Date) -> Bool { deadline.map { $0 <= now } ?? false }

    mutating func reschedule(after now: Date) {
        deadline = seconds > 0 ? now.addingTimeInterval(Double(seconds)) : nil
    }

    mutating func remove(_ folder: String) {
        folders.removeAll { $0 == folder }
        bag.removeAll { $0 == folder }
        history.removeAll { $0 == folder }
    }

    /// Never catch up by playing a burst of missed items after sleep. Empty
    /// or temporarily unavailable lists remain editable and are retried later.
    mutating func advance(from current: String, available: Set<String>, backwards: Bool = false,
                          now: Date = Date()) -> String? {
        reschedule(after: now)
        let choices = folders.filter { $0 != current && available.contains($0) }
        guard !choices.isEmpty else { return nil }
        if shuffled {
            let allowed = Set(choices)
            bag.removeAll { !allowed.contains($0) }
            if backwards {
                while let last = history.popLast() {
                    if allowed.contains(last) {
                        bag.removeAll { $0 == last }
                        bag.append(current)
                        return last
                    }
                }
            }
            if bag.isEmpty { bag = choices.shuffled() }
            if !backwards {
                history.append(current)
                if history.count > 50 { history.removeFirst(history.count - 50) }
            }
            return bag.popLast()
        }
        guard let index = folders.firstIndex(of: current) else { return choices.first }
        for offset in 1..<folders.count {
            let next = (index + (backwards ? -offset : offset) + folders.count) % folders.count
            if available.contains(folders[next]) { return folders[next] }
        }
        return nil
    }
}

struct DesktopSelection: Equatable, Codable {
    let folder: String?
    let rotation: DesktopRotation?
}

/// Compare a deferred request with the exact user intent at the time it was
/// made. A new manual action, including A → B → A, takes precedence.
struct DesktopIntent: Equatable {
    var selections: [String: DesktopSelection]
    var revisions: [String: UInt64]
    var targets: Set<String> { Set(selections.keys) }
}

struct RotationEditorRequest: Identifiable {
    let id = UUID()
    let targets: Set<String>
    let initial: [String]
    let seconds: Int
    let shuffled: Bool
    let replacing: Bool
}

