import Foundation

/// A local wall-clock time, independent of the order or names of Spaces.
/// handledThrough is persisted to keep a manual change made after a trigger
/// intact across a relaunch. A new or re-enabled schedule starts *now*.
struct DesktopSchedule: Identifiable, Codable, Equatable {
    enum Action: Codable, Equatable, Hashable {
        case wallpaper(String)
        case profile(UUID)
        case system
    }

    static let everyday = Set(1...7)
    static let workdays = Set(2...6)
    static let weekend: Set<Int> = [1, 7]
    static let dayOrder = [2, 3, 4, 5, 6, 7, 1]
    static let dayNames = ["", "日", "一", "二", "三", "四", "五", "六"]
    private static let key = "DesktopSchedules.v1"

    let id: UUID
    var minute: Int
    var days: Set<Int>
    var targets: Set<String>
    var action: Action
    var enabled: Bool
    var handledThrough: Date

    init(id: UUID = UUID(), minute: Int, days: Set<Int>, targets: Set<String>, action: Action,
         enabled: Bool = true, now: Date = Date()) {
        self.id = id
        self.minute = minute
        self.days = days
        self.targets = targets
        self.action = action
        self.enabled = enabled
        self.handledThrough = now
    }

    var valid: Bool {
        if case .wallpaper(let folder) = action,
           folder.isEmpty || folder.contains("/") || folder == "." || folder == ".." { return false }
        return (0..<1440).contains(minute) && !days.isEmpty && days.isSubset(of: Self.everyday)
            && !targets.isEmpty && targets.allSatisfy { UUID(uuidString: $0) != nil }
            && handledThrough.timeIntervalSinceReferenceDate.isFinite
    }

    var timeLabel: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    var repeatLabel: String {
        if days == Self.everyday { return "每天" }
        if days == Self.workdays { return "周一至周五" }
        if days == Self.weekend { return "周末" }
        return "周" + Self.dayOrder.filter(days.contains).map { Self.dayNames[$0] }.joined(separator: "、")
    }

    func conflicts(with other: Self) -> Bool {
        id != other.id && enabled && other.enabled && minute == other.minute &&
            !days.isDisjoint(with: other.days) && !targets.isDisjoint(with: other.targets)
    }

    private func occurrence(on day: Date, calendar: Calendar) -> Date? {
        guard days.contains(calendar.component(.weekday, from: day)),
              let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day,
                                       matchingPolicy: .nextTime, repeatedTimePolicy: .first),
              calendar.isDate(day, inSameDayAs: date) else { return nil }
        return date
    }

    func next(after now: Date, calendar: Calendar = .current) -> Date? {
        guard enabled, valid else { return nil }
        let anchor = max(now, handledThrough)
        let today = calendar.startOfDay(for: anchor)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let date = occurrence(on: day, calendar: calendar), date > anchor else { continue }
            return date
        }
        return nil
    }

    func latestDue(at now: Date, calendar: Calendar = .current) -> Date? {
        guard enabled, valid, now > handledThrough else { return nil }
        let today = calendar.startOfDay(for: now)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if let date = occurrence(on: day, calendar: calendar), date <= now {
                return date > handledThrough ? date : nil
            }
            if day <= handledThrough { break }
        }
        return nil
    }

    /// Resolve catch-up newest first, per Space, so wake never flashes a
    /// sequence of obsolete wallpapers. A newer missing item also reserves its
    /// scope: a failed switch should leave that desktop alone.
    static func due(_ entries: [Self], at now: Date, calendar: Calendar) -> [(entry: Self, targets: Set<String>)] {
        let occurrences = entries.compactMap { entry -> (Self, Date)? in
            entry.latestDue(at: now, calendar: calendar).map { (entry, $0) }
        }.sorted { lhs, rhs in
            // A spring-forward transition may collapse different times.
            if lhs.1 == rhs.1 { return lhs.0.minute > rhs.0.minute }
            return lhs.1 > rhs.1
        }
        var claimed = Set<String>()
        return occurrences.map { entry, _ in
            let remaining = entry.targets.subtracting(claimed)
            claimed.formUnion(entry.targets)
            return (entry, remaining)
        }
    }

    static func load(from defaults: UserDefaults) -> [Self] {
        var seen = Set<UUID>()
        var entries: [Self] = []
        for data in defaults.array(forKey: key) as? [Data] ?? [] {
            guard let entry = try? JSONDecoder().decode(Self.self, from: data),
                  entry.valid, seen.insert(entry.id).inserted,
                  !entries.contains(where: entry.conflicts) else { continue }
            entries.append(entry)
        }
        return entries
    }

    static func save(_ entries: [Self], to defaults: UserDefaults) {
        defaults.set(entries.compactMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

enum PauseDuration: Int, CaseIterable {
    case quarterHour = 15, halfHour = 30, oneHour = 60, twoHours = 120
    var title: String { rawValue < 60 ? "\(rawValue) 分钟" : "\(rawValue / 60) 小时" }
    func until(_ now: Date) -> Date { now.addingTimeInterval(TimeInterval(rawValue * 60)) }
}
