import Foundation

/// A named snapshot references the existing local library. A system wallpaper
/// is represented by the absence of an overlay, never a copied system image.
struct DesktopProfile: Codable, Equatable, Identifiable {
    private static let key = "DesktopProfiles.v1"
    let id: UUID
    let name: String
    let selection: [String: DesktopSelection]
    let playback: [String: DesktopPlayback]
    var targets: Set<String> { Set(selection.keys) }

    static func cleaned(_ name: String) -> String {
        name.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var valid: Bool {
        !name.isEmpty && name.count <= 40 && name == Self.cleaned(name)
            && !targets.isEmpty && targets == Set(playback.keys)
            && selection.allSatisfy { id, item in
                guard UUID(uuidString: id) != nil else { return false }
                guard let rotation = item.rotation else { return item.folder != "" }
                return rotation.valid && rotation.folders.contains(item.folder ?? "")
            }
    }

    static func load(from defaults: UserDefaults) -> [Self] {
        var seen = Set<UUID>()
        return (defaults.array(forKey:key) as? [Data] ?? []).compactMap { data in
            guard let item = try? JSONDecoder().decode(Self.self, from:data),
                  item.valid, seen.insert(item.id).inserted else { return nil }
            return item
        }
    }

    static func save(_ items: [Self], to defaults: UserDefaults) {
        defaults.set(items.compactMap { try? JSONEncoder().encode($0) }, forKey:key)
    }

    static func scope(_ ids: Set<String>, in layout: DesktopLayout) -> String {
        if ids.isEmpty { return "未勾选桌面" }
        let numbers = layout.spaces.filter { ids.contains($0.id) }.map { String($0.number) }
        if numbers.count != ids.count { return "有 \(ids.count - numbers.count) 个桌面不可用" }
        return "桌面 " + numbers.joined(separator:"、")
    }

    func summary(in layout: DesktopLayout) -> String {
        var parts = [Self.scope(targets, in:layout)]
        let rotations = selection.values.filter { $0.rotation != nil }.count
        let original = selection.values.filter { $0.folder == nil }.count
        if rotations > 0 { parts.append("\(rotations) 个轮播") }
        if original > 0 { parts.append("\(original) 个系统壁纸") }
        return parts.joined(separator:" · ")
    }
}
