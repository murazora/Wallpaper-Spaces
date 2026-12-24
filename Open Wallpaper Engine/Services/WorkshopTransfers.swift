import Foundation

/// Keep transfers serial and never write account data to a queue on disk.
/// A download can be retargeted by a later drag before it completes. Only the
/// last request for a specific desktop is allowed to change that desktop.
struct WorkshopTransfers {
    struct Job: Identifiable {
        let item: WorkshopItem
        var intent: DesktopIntent
        var id: String { item.id }
    }

    struct Failure: Identifiable {
        let item: WorkshopItem
        let message: String
        var id: String { item.id }
    }

    private(set) var active: Job?
    private(set) var waiting: [Job] = []
    private(set) var failures: [Failure] = []
    var count: Int { waiting.count + (active == nil ? 0 : 1) }

    func contains(_ id: String) -> Bool {
        active?.id == id || waiting.contains { $0.id == id }
    }

    mutating func enqueue(_ item: WorkshopItem, intent: DesktopIntent) {
        guard item.supported else { return }
        dismissFailure(item.id)
        active?.intent.remove(intent.targets)
        for index in waiting.indices { waiting[index].intent.remove(intent.targets) }
        if active?.id == item.id {
            active?.intent.merge(intent)
        } else if let index = waiting.firstIndex(where: { $0.id == item.id }) {
            waiting[index].intent.merge(intent)
        } else {
            waiting.append(Job(item: item, intent: intent))
        }
    }

    mutating func takeNext() -> Job? {
        guard active == nil, !waiting.isEmpty else { return nil }
        active = waiting.removeFirst()
        return active
    }

    mutating func finish(error: String? = nil) {
        if let error, let item = active?.item {
            failures.insert(Failure(item: item, message: error), at: 0)
            if failures.count > 30 { failures.removeLast() }
        }
        active = nil
    }

    mutating func removeWaiting(_ id: String) { waiting.removeAll { $0.id == id } }
    mutating func clearWaiting() { waiting.removeAll() }
    mutating func dismissFailure(_ id: String) { failures.removeAll { $0.id == id } }
}

private extension DesktopIntent {
    mutating func remove(_ ids: Set<String>) {
        for id in ids {
            selections[id] = nil
            revisions[id] = nil
        }
    }

    mutating func merge(_ newer: Self) {
        selections.merge(newer.selections, uniquingKeysWith: { _, new in new })
        revisions.merge(newer.revisions, uniquingKeysWith: { _, new in new })
    }
}
