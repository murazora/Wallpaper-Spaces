import AppKit
import Combine
import ServiceManagement

enum GSAppearance: String, Codable {
    case light, dark, followSystem
}

/// Only expose controls that the installed playback engines actually honor.
/// Leave the legacy payload intact so an older build can still read it.
struct GlobalSettings: Codable, Equatable {
    static let key = "PlaybackSettings.v2"
    var otherApplicationFocused = GSPlayback.keepRunning
    var whenCovered = GSPlayback.keepRunning
    var laptopOnBattery = GSPlayback.keepRunning
    var lowPower = GSPlayback.keepRunning
    var releaseInactive = false
    var fps = 30
    var appearance = GSAppearance.followSystem

    var rules: PlaybackRules {
        PlaybackRules(focus: otherApplicationFocused, covered: whenCovered, battery: laptopOnBattery,
                      lowPower: lowPower, releaseInactive: releaseInactive, sceneFPS: fps)
    }

    static func load(_ defaults: UserDefaults) -> Self {
        if let data = defaults.data(forKey: key), var saved = try? JSONDecoder().decode(Self.self, from: data) {
            if ![15, 24, 30, 60].contains(saved.fps) { saved.fps = 30 }
            return saved
        }
        var result = Self()
        if let data = defaults.data(forKey: "GlobalSettings"),
           let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            result.appearance = GSAppearance(rawValue: old["appearance"] as? String ?? "") ?? .followSystem
            let focus = GSPlayback(rawValue: old["otherApplicationFocused"] as? String ?? "") ?? .keepRunning
            result.otherApplicationFocused = focus == .stop ? .pause : focus
        }
        return result
    }
}

final class GlobalSettingsViewModel: ObservableObject {
    @Published var settings = GlobalSettings.load(.standard) {
        didSet {
            guard oldValue != settings else { return }
            if let data = try? JSONEncoder().encode(settings) {
                UserDefaults.standard.set(data, forKey: GlobalSettings.key)
            }
            apply()
        }
    }
    @Published var selection = 0
    @Published private(set) var autoStart = false
    @Published private(set) var needsApproval = false
    @Published private(set) var loginError: String?

    func apply() {
        switch settings.appearance {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .followSystem: NSApp.appearance = nil
        }
        AppDelegate.shared.wallpaperViewModel.setPlaybackRules(settings.rules)
    }

    func refreshLoginItem() {
        let state = SMAppService.mainApp.status
        autoStart = state == .enabled || state == .requiresApproval
        needsApproval = state == .requiresApproval
    }

    func changeLoginItem(_ value: Bool) {
        loginError = nil
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "无法更改登录项，请在系统设置中检查 Wallpaper Spaces。"
        }
        refreshLoginItem()
    }
}
