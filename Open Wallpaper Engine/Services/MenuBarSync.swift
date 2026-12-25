import AppKit
import Combine

/// The same switch is used by the status menu and Settings. Work is issued
/// only on a change of assignments or during recovery, never on video ticks.
final class MenuBarSync: ObservableObject {
    static let preference = "MatchMenuBarSelection"
    @Published private(set) var enabled: Bool
    @Published private(set) var message = ""
    var available: Bool { ledger != nil }
    private let defaults: UserDefaults
    private let ledger: PictureLedger?
    private var wanted: [PictureTarget: MenuPoster] = [:]
    private var connected = Set<PictureTarget>()
    private var skipped: [PictureTarget: URL] = [:]
    private var pending: Task<Void, Never>?
    private var dirty = true
    private var stopping = false
    private var submittedAt: Date?
    private var native = Set<PictureTarget>()
    private var retained = Set<PictureTarget>()
    private var previous: [PictureTarget: PictureSettings] = [:]
    private var layout = DesktopLayout()
    private let selection: NativeWallpaperSelection

    init(defaults: UserDefaults, index: URL?, useSystemPictures: Bool) {
        self.defaults = defaults
        selection = NativeWallpaperSelection(url:index)
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MenuBarPictures", isDirectory: true)
        ledger = useSystemPictures ? SpacePictures().flatMap { try? PictureLedger(root: directory, access: $0) } : nil
        enabled = ledger != nil && defaults.bool(forKey: Self.preference)
        if !available { message = "这台 Mac 无法安全地单独更改各桌面的底图。" }
    }

    func setEnabled(_ enabled: Bool) {
        guard !stopping, available, enabled != self.enabled else { return }
        self.enabled = enabled
        skipped.removeAll()
        dirty = true
        defaults.set(enabled, forKey: Self.preference)
    }

    func reconcile(_ layout: DesktopLayout, assignments: [String: WEWallpaper],
                   selected: Set<PictureTarget> = [], followLock: Bool = false) {
        guard !stopping, let ledger else { return }
        self.layout = layout
        var targets = Set<PictureTarget>()
        var next: [PictureTarget: MenuPoster] = [:]
        var protected = Set<PictureTarget>()
        for space in layout.spaces {
            for display in space.displayIDs {
                let target = PictureTarget(space: space.id, display: display)
                targets.insert(target)
                if selected.contains(target) {
                    if let original = previous[target] { ledger.rememberForNative(target, original:original) }
                    if followLock && assignments[space.id] != nil {
                        protected.insert(target)
                        continue
                    }
                } else if assignments[space.id] != nil && !ledger.targets.contains(target) &&
                          (previous[target] == nil || native.contains(target)) {
                    previous[target] = ledger.access.read(target)
                }
                if enabled, let wallpaper = assignments[space.id],
                   let poster = MenuPoster(wallpaper: wallpaper, in: ledger.root) {
                    next[target] = poster
                }
            }
        }
        // No monitor data during a transition is not a restore request.
        guard !targets.isEmpty, dirty || targets != connected || next != wanted ||
                selected != native || protected != retained else { return }
        native = selected
        retained = protected
        previous = previous.filter { targets.contains($0.key) && assignments[$0.key.space] != nil }
        dirty = false
        connected = targets
        wanted = next
        skipped = skipped.filter { next[$0.key]?.output == $0.value }
        let stale = ledger.targets.intersection(targets).subtracting(next.keys).subtracting(protected)
        pending?.cancel()
        if next.isEmpty && stale.isEmpty && submittedAt == nil {
            message = !protected.isEmpty ? "当前使用系统墙纸扩展提供底图。" : (enabled ? "暂无可同步的壁纸画面。" : "")
            return
        }
        message = enabled ? "正在匹配菜单栏颜色…" : "正在还原系统底图…"
        pending = Task { @MainActor [weak self] in
            guard let self else { return }
            await settlePreviousWrite()
            guard !Task.isCancelled else { return }
            var failed = false
            var usedSystemImage = false
            for target in stale {
                let result = await apply(nil, to: target, ledger: ledger)
                switch result {
                case .done, .manualChange: break
                case .defaultImage: usedSystemImage = true
                default: failed = true
                }
            }
            var completed = 0
            var ready = Set<URL>()
            for (target, poster) in next {
                guard !Task.isCancelled else { return }
                if skipped[target] == poster.output { continue }
                if !ready.contains(poster.output) {
                    do {
                        try await Task.detached(priority: .utility) { try await poster.prepare() }.value
                        ready.insert(poster.output)
                    } catch {
                        guard !Task.isCancelled else { return }
                        failed = true
                        _ = await apply(nil, to: target, ledger: ledger)
                        continue
                    }
                }
                guard !Task.isCancelled else { return }
                switch await apply(poster.output, to: target, ledger: ledger) {
                case .done: completed += 1
                case .manualChange: skipped[target] = poster.output
                default: failed = true
                }
            }
            guard !Task.isCancelled else { return }
            if failed {
                message = enabled ? "有底图未能安全同步，动态播放不受影响。" : "有底图待恢复，将在下次启动时重试。"
            } else if usedSystemImage {
                message = "已恢复系统默认图片。若要使用航拍或动态效果，请在系统设置中重新选择。"
            } else if !skipped.isEmpty {
                message = "已保留手动更改的系统壁纸。重新开启可以再次匹配。"
            } else if enabled {
                message = completed > 0 ? "已匹配 \(completed) 个桌面画面。" : "暂无可同步的壁纸画面。"
            } else {
                message = "原系统底图已还原。"
            }
        }
    }

    @MainActor private func settlePreviousWrite() async {
        guard let submittedAt else { return }
        let remaining = 0.7 + submittedAt.timeIntervalSinceNow
        if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
        if !Task.isCancelled { self.submittedAt = nil }
    }
    @MainActor private func apply(_ url: URL?, to target: PictureTarget, ledger: PictureLedger) async -> PictureLedger.Outcome {
        guard !Task.isCancelled else { return .waiting }
        func applyStep(writing:Bool, retry:Bool = false) -> PictureLedger.Outcome {
            let active = selection.read(layout)?.contains(target)
            // The system picker may have changed while a poster was being
            // decoded. Never race or overwrite a new provider selection.
            if active == true && (retained.contains(target) || !native.contains(target)) { return .done }
            if native.contains(target), active == nil { return .unavailable }
            return ledger.synchronize(target, desired:url, issueWrite:writing,
                                      retryEmptyRestore:retry,nativeSelected:active == true)
        }
        var result = applyStep(writing:true)
        if result != .waiting { return result }
        submittedAt = Date()
        for (index, delay) in [80, 160, 280, 480, 650, 850].enumerated() {
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return .waiting }
            let retry = url == nil && index == 3
            result = applyStep(writing:retry, retry:retry)
            if result != .waiting {
                submittedAt = nil
                break
            }
        }
        return result
    }

    /// Retain disconnected display records for their next appearance. Keep a
    /// pending restore on disk if the agent is unavailable during shutdown.
    func prepareToQuit() -> Bool {
        stopping = true
        pending?.cancel()
        guard let ledger, !ledger.targets.subtracting(retained).isEmpty else { return false }
        pending = Task { @MainActor [weak self] in
            guard let self else { return }
            await settlePreviousWrite()
            // Submit every restore on the main actor before waiting for
            // WallpaperAgent, so one slow display cannot starve another.
            let jobs = ledger.targets.subtracting(self.retained).map { target in
                Task { @MainActor in await self.apply(nil, to: target, ledger: ledger) }
            }
            for job in jobs { _ = await job.value }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return true
    }
}
