import Foundation

/// Only searchable, local metadata is indexed. Neither media nor project
/// descriptions are opened on a keystroke. Keep this independent of Steam.
struct LibrarySearch {
    struct Document {
        let text: String
        let tags: [String]
        let kind: String
        let workshopID: String
        init(_ item: WEWallpaper) {
            tags = (item.project.tags ?? []).map(LibrarySearch.fold)
            workshopID = item.steamID ?? ""
            kind = item.isScene ? "scene" : item.isWeb ? "web" : "video"
            text = ([LibrarySearch.fold(item.title), LibrarySearch.fold(item.folder), workshopID] + tags)
                .joined(separator: "\n")
        }
    }

    private enum Field { case text, tag, type, id, favorite, playing }
    private struct Term {
        let field: Field
        let value: String
        let excluded: Bool

        init(_ token: String) {
            let folded = LibrarySearch.fold(token)
            excluded = folded.hasPrefix("-") && folded.count > 1
            let word = excluded ? String(folded.dropFirst()) : folded
            if word.hasPrefix("#") && word.count > 1 {
                field = .tag
                value = String(word.dropFirst())
                return
            }
            let parts = word.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let option = parts.count == 2 ? String(parts[1]) : ""
            if !option.isEmpty {
                switch parts[0] {
                case "tag", "标签": field = .tag; value = option; return
                case "id": field = .id; value = option; return
                case "type", "类型":
                    let types = ["视频": "video", "场景": "scene", "网页": "web"]
                    field = .type; value = types[option] ?? option; return
                case "is", "状态":
                    switch option {
                    case "favorite", "收藏": field = .favorite; value = ""; return
                    case "playing", "使用中": field = .playing; value = ""; return
                    default: break
                    }
                default: break
                }
            }
            field = .text
            value = word
        }

        func matches(_ doc: Document, favorite: Bool, playing: Bool) -> Bool {
            let found: Bool
            switch field {
            // Both strings have already been folded and canonically composed.
            // Avoid another locale-aware comparison for every document.
            case .text: found = doc.text.range(of: value, options: .literal) != nil
            case .tag: found = doc.tags.contains { $0.range(of: value, options: .literal) != nil }
            case .id: found = doc.workshopID == value
            case .type: found = doc.kind == value
            case .favorite: found = favorite
            case .playing: found = playing
            }
            return found != excluded
        }
    }
    private let terms: [Term]
    var empty: Bool { terms.isEmpty }

    init(_ query: String) {
        var result: [Term] = []
        var part = ""
        var quoted = false
        for character in query {
            if character == "\"" || character == "“" || character == "”" {
                quoted.toggle()
            } else if character.isWhitespace && !quoted {
                if !part.isEmpty { result.append(Term(part)); part = "" }
            } else {
                part.append(character)
            }
        }
        if !part.isEmpty { result.append(Term(part)) }
        terms = result
    }

    func matches(_ doc: Document, favorite: Bool, playing: Bool) -> Bool {
        terms.allSatisfy { $0.matches(doc, favorite: favorite, playing: playing) }
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .precomposedStringWithCanonicalMapping
    }
}

struct LibraryGroup: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var folders: Set<String>
    private static let key = "LocalLibraryGroups.v1"

    static func load(from defaults: UserDefaults) -> [Self] {
        var seen = Set<UUID>()
        var names = Set<String>()
        return (defaults.array(forKey: key) as? [Data] ?? []).compactMap { data in
            guard let group = try? JSONDecoder().decode(Self.self, from: data),
                  !group.name.isEmpty, group.name.count <= 40,
                  group.name == DesktopProfile.cleaned(group.name),
                  seen.insert(group.id).inserted, names.insert(group.name.lowercased()).inserted else { return nil }
            return group
        }
    }
    static func save(_ groups: [Self], to defaults: UserDefaults) {
        defaults.set(groups.compactMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

/// The range anchor is a stable folder, not a possibly stale grid offset.
struct LibrarySelection: Equatable {
    private(set) var active = false
    private(set) var folders = Set<String>()
    private(set) var anchor: String?

    mutating func begin() { active = true }
    mutating func end() { self = Self() }
    mutating func selectAll(_ ordered: [String]) {
        active = true
        folders = Set(ordered)
        anchor = ordered.first
    }
    mutating func reconcile(_ visible: [String]) {
        let current = Set(visible)
        folders.formIntersection(current)
        if let anchor, !current.contains(anchor) { self.anchor = nil }
    }
    mutating func toggle(_ folder: String, in ordered: [String], extending: Bool, previous: String? = nil) {
        guard let index = ordered.firstIndex(of: folder) else { return }
        if !active && extending { anchor = previous }
        active = true
        if extending, let anchor, let start = ordered.firstIndex(of: anchor) {
            folders.formUnion(ordered[min(index, start)...max(index, start)])
        } else {
            anchor = folder
            if !folders.insert(folder).inserted { folders.remove(folder) }
        }
    }
}
