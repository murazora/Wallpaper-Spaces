import Foundation

/// Only Tahoe's wallpaper provider interface and picture-store layout have
/// been validated. Ordinary desktop windows and playback don't depend on them.
struct DesktopSupport: Equatable {
    let version: Int
    let includesProvider: Bool

    var systemPictures: Bool { version == 26 }
    var kaliTerminal: Bool { version >= 14 }
    var lockScreen: Bool { systemPictures && includesProvider }

    static var current: Self {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let path = Bundle.main.bundleURL.appendingPathComponent(
            "Contents/Extensions/LockWallpaper.appex/Contents/MacOS/LockWallpaper")
        return Self(version: major, includesProvider: major == 26 &&
                    FileManager.default.isExecutableFile(atPath: path.path))
    }
}
