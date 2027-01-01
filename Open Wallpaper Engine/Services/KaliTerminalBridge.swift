// macOS 14+ • AppKit • Add this file to a macOS wallpaper application's target.
// try await KaliTerminalBridge.set(localFileURL)
// try await KaliTerminalBridge.setOpacity(65)
// try await KaliTerminalBridge.off()
import AppKit

@MainActor
public enum KaliTerminalBridge {
    private static var receiver: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "local.terminal.KaliBackdrop")
    }
    public static var isInstalled: Bool { receiver != nil }

    public enum BridgeError: LocalizedError {
        case receiverNotFound, localFileRequired, invalidOpacity
        public var errorDescription: String? {
            switch self {
            case .invalidOpacity: return "不透明度必须是 5 到 100 的整数。"
            case .receiverNotFound: return "找不到 KaliBackdrop 接收程序。"
            case .localFileRequired: return "请选择一个可读的本地图片、GIF 或视频文件。"
            }
        }
    }

    /// Pass an existing local media file once per wallpaper change.
    /// For a security-scoped URL, keep access open until the call completes.
    public static func set(_ fileURL: URL) async throws {
        guard fileURL.isFileURL, fileURL.pathExtension.lowercased() != "kalibg",
              FileManager.default.isReadableFile(atPath: fileURL.path),
              try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw BridgeError.localFileRequired }
        try await send(fileURL)
    }

    /// Total background opacity in percent. 5 is most transparent, 100 is opaque.
    /// This preserves the existing selected media and also works without media.
    public static func setOpacity(_ percent: Int) async throws {
        guard (5...100).contains(percent) else { throw BridgeError.invalidOpacity }
        try await command("opacity \(percent)", key: "Opacity\(percent)")
    }

    public static func showOpacityPanel() async throws {
        try await command("slider", key: "Slider")
    }

    private static func command(_ value: String, key: String) async throws {
        // Bounded set of stable filenames prevents a later slider event from
        // rewriting an earlier event before Launch Services has delivered it.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("KaliTerminal\(key).kalibg")
        try Data("kali-background-v1 \(value)".utf8).write(to:url,options:.atomic)
        try await send(url)
    }

    /// Return to the transparent terminal. Never alters the desktop wallpaper.
    public static func off() async throws {
        let message = FileManager.default.temporaryDirectory.appendingPathComponent("KaliTerminalOff.kalibg")
        try Data("kali-background-v1 off".utf8).write(to: message, options: .atomic)
        // Launch Services can deliver the message after open() returns. Leave the
        // small command in our temporary directory for reuse and system cleanup.
        try await send(message)
    }

    private static func send(_ file: URL) async throws {
        let workspace = NSWorkspace.shared
        guard let receiver else { throw BridgeError.receiverNotFound }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.addsToRecentItems = false
        options.createsNewApplicationInstance = false
        _ = try await workspace.open([file], withApplicationAt: receiver, configuration: options)
    }
}
