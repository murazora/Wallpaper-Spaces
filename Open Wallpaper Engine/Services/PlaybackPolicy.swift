import Foundation
import IOKit.ps

enum GSPlayback: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case keepRunning, mute, pause, stop
    var label: String {
        switch self {
        case .keepRunning: "继续播放"
        case .mute: "静音"
        case .pause: "暂停"
        case .stop: "暂停"
        }
    }
}

enum VideoFraming: String, Codable, CaseIterable, Identifiable {
    case fill, fit, stretch
    var id: Self { self }
    var label: String {
        switch self {
        case .fill: "填充屏幕"
        case .fit: "完整显示"
        case .stretch: "拉伸铺满"
        }
    }
}

struct DesktopPlayback: Codable, Equatable {
    var paused = false
    var muted = false
    var framing = VideoFraming.fill

    private static let key = "DesktopPlayback.v1"
    static func load(from defaults: UserDefaults) -> [String: Self] {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode([String: Self].self, from: data) else { return [:] }
        return stored
    }
    static func save(_ values: [String: Self], to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(values) { defaults.set(data, forKey: key) }
    }
}

struct PlaybackEnvironment: Equatable {
    var active = true
    var otherApp = false
    var covered = false
    var battery = false
    var lowPower = false
    var primary = true
}

struct PlaybackRules: Equatable {
    var focus = GSPlayback.keepRunning
    var covered = GSPlayback.keepRunning
    var battery = GSPlayback.keepRunning
    var lowPower = GSPlayback.keepRunning
    var releaseInactive = false
    var sceneFPS = 30

    func output(in env: PlaybackEnvironment, desktop: DesktopPlayback, rate: Float,
                volume: Float) -> (rate: Float, volume: Float) {
        guard env.active, rate > 0, !desktop.paused else { return (0, 0) }
        var mute = !env.primary || desktop.muted
        for (applies, rule) in [(env.otherApp, focus), (env.covered, covered),
                                (env.battery, battery), (env.lowPower, lowPower)] where applies {
            switch rule {
            case .stop, .pause: return (0, 0)
            case .mute: mute = true
            case .keepRunning: break
            }
        }
        return (rate, mute ? 0 : volume)
    }
}

/// IOKit callbacks are delivered on the main loop. Never poll power sources on
/// every volume or screen change, and don't retain the playback controller.
final class PowerSourceMonitor {
    private var source: CFRunLoopSource?
    private let changed: (Bool) -> Void
    static var onBattery: Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return false }
        return source as String == kIOPSBatteryPowerValue
    }

    init(changed: @escaping (Bool) -> Void) {
        self.changed = changed
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let observer = Unmanaged<PowerSourceMonitor>.fromOpaque(context).takeUnretainedValue()
            observer.changed(PowerSourceMonitor.onBattery)
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }
    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }
}
