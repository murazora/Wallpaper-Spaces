import AppKit
import CoreImage
import Security

struct SteamLogin: Codable {
    let accountName: String
    let refreshToken: String
    var params: SteamObject { ["accountName": accountName, "refreshToken": refreshToken] }

    private static var key: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.openwallpaperengine.desktops.Steam",
         kSecAttrAccount as String: "Wallpaper Spaces"]
    }
    static var remembered: Bool { UserDefaults.standard.bool(forKey: "SteamRemembered") }
    static func read() -> SteamLogin? {
        guard remembered else { return nil }
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        let value = [kSecValueData as String: data]
        var query = Self.key
        query[kSecValueData as String] = data
        query[kSecAttrLabel as String] = "Wallpaper Spaces · Steam"
        var result = SecItemAdd(query as CFDictionary, nil)
        if result == errSecDuplicateItem {
            result = SecItemUpdate(Self.key as CFDictionary, value as CFDictionary)
        }
        if result == errSecSuccess { UserDefaults.standard.set(true, forKey: "SteamRemembered") }
        return result == errSecSuccess
    }
    @discardableResult static func clear() -> Bool {
        guard remembered else { return true }
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { return false }
        UserDefaults.standard.removeObject(forKey: "SteamRemembered")
        return true
    }
}

/// One line-delimited pipe, shared by the interactive Steam connection and
/// short-lived downloads. Never log either stream or put login data in argv.
@MainActor final class SteamPipe {
    private let child = Process()
    private let input = Pipe()
    private let output = Pipe()
    var onLine: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?

    func launch(_ args: [String], in directory: URL = FileManager.default.temporaryDirectory) throws {
        let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/owe-steam-helper")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw WorkshopError("此版本缺少 Steam 组件，请使用完整构建。")
        }
        child.executableURL = executable
        child.arguments = args
        child.currentDirectoryURL = directory
        child.environment = ["HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(),
                             "PATH": "/usr/bin:/bin", "DOTNET_EnableDiagnostics": "0",
                             "DOTNET_CLI_TELEMETRY_OPTOUT": "1"]
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let reader = output.fileHandleForReading
        DispatchQueue.global(qos: .utility).async { [weak self, child] in
            var buffer = Data()
            while true {
                let bytes = reader.availableData
                if bytes.isEmpty { break }
                buffer.append(bytes)
                while let end = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<end])
                    buffer.removeSubrange(...end)
                    DispatchQueue.main.async { [weak self] in self?.onLine?(line) }
                }
                if buffer.count > 12_000_000 { if child.isRunning { child.terminate() }; break }
            }
            child.waitUntilExit()
            let status = child.terminationStatus
            DispatchQueue.main.async { [weak self] in self?.onExit?(status) }
        }
    }

    func send(_ message: SteamObject, close: Bool = false) throws {
        guard child.isRunning else { throw WorkshopError.unavailable }
        var line = try JSONSerialization.data(withJSONObject: message)
        line.append(10)
        try input.fileHandleForWriting.write(contentsOf: line)
        if close { try? input.fileHandleForWriting.close() }
    }

    func stop() {
        onLine = nil
        onExit = nil
        try? input.fileHandleForWriting.close()
        if child.isRunning { child.terminate() }
    }
}

@MainActor final class SteamClient {
    private struct Request {
        let result: CheckedContinuation<SteamObject, Error>
        let timeout: Task<Void, Never>
    }
    private var pipe: SteamPipe?
    private var nextID = 0
    private var requests: [Int: Request] = [:]
    var onQR: ((NSImage) -> Void)?
    var onExpired: (() -> Void)?
    var onSubscriptionsChanged: (() -> Void)?

    private func connection() throws -> SteamPipe {
        if let pipe { return pipe }
        let new = SteamPipe()
        new.onLine = { [weak self] in self?.receive($0) }
        new.onExit = { [weak self] _ in
            self?.stop(WorkshopError("Steam 连接已关闭，请重新连接。"))
            self?.onExpired?()
        }
        try new.launch(["serve"])
        pipe = new
        return new
    }

    func stop(_ error: Error = CancellationError()) {
        pipe?.stop()
        pipe = nil
        let all = requests
        requests.removeAll()
        for request in all.values {
            request.timeout.cancel()
            request.result.resume(throwing: error)
        }
    }

    func rpc(_ method: String, _ params: SteamObject, timeout: Int = 45) async throws -> SteamObject {
        try Task.checkCancellation()
        let pipe = try connection()
        nextID += 1
        let id = nextID
        try pipe.send(["id": id, "method": method, "params": params])
        return try await withCheckedThrowingContinuation { continuation in
            let timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled, let request = self?.requests.removeValue(forKey: id) else { return }
                request.result.resume(throwing: WorkshopError("Steam 请求超时，请重新连接或刷新。"))
            }
            requests[id] = Request(result: continuation, timeout: timer)
        }
    }

    func call(_ method: String, body: SteamObject) async throws -> SteamObject {
        try await rpc("call", ["method": "PublishedFile." + method, "body": body])
    }

    private func receive(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? SteamObject else { return }
        if let event = json["event"] as? String {
            if event == "qrChallenge", let id = json["id"] as? Int, requests[id] != nil,
               let link = json["url"] as? String, let image = Self.qrCode(link) { onQR?(image) }
            if ["workshopItemSubscribed","workshopItemUnsubscribed"].contains(event),
               json["appid"] as? Int == 431960 { onSubscriptionsChanged?() }
            return
        }
        guard let id = json["id"] as? Int, let request = requests.removeValue(forKey: id) else { return }
        request.timeout.cancel()
        if let result = json["result"] as? SteamObject {
            request.result.resume(returning: result)
            return
        }
        let failure = json["error"] as? SteamObject
        let code = failure?["code"] as? String
        let reason = (failure?["eresult"] as? Int).map { "（Steam \($0)）" } ?? ""
        let text: String
        switch code {
        case "tokenRejected", "notLoggedOn":
            text = "Steam 登录已失效，请重新扫码。"
            onExpired?()
        case "network": text = "无法连接 Steam，请检查网络后重试。"
        case "cancelled": text = "已取消登录。"
        case "internal": text = "Steam 连接中断，请重新连接。"
        default: text = "Steam 暂时无法完成这次请求" + reason + "，请重试。"
        }
        request.result.resume(throwing: WorkshopError(text))
    }

    static func qrCode(_ link: String) -> NSImage? {
        guard link.hasPrefix("https://s.team/q/"), link.utf8.count < 1024,
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(link.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let image = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
}

@MainActor final class SteamDownload {
    private let pipe = SteamPipe()
    private var completion: CheckedContinuation<Void, Error>?
    private var timer: Task<Void, Never>?
    func run(_ item: WorkshopItem?, login: SteamLogin, into staging: URL,
             progress: @escaping (Double) -> Void) async throws {
        pipe.onLine = { data in
            let line = String(decoding: data.prefix(24), as: UTF8.self)
            if let end = line.firstIndex(of: "%"),
               let percent = Double(line[..<end].trimmingCharacters(in: .whitespaces)), (0...100).contains(percent) {
                progress(percent / 100)
            }
        }
        pipe.onExit = { [weak self] status in
            self?.finish(status == 0 ? nil : WorkshopError("Steam 下载未完成（状态 \(status)），请检查连接和可用空间后重试。"))
        }
        do {
            var arguments = ["download", "-app", "431960"]
            if let item {
                arguments += ["-pubfile", item.id]
            } else {
                // Only runtime assets from the licensed installation. No Windows binaries or default projects.
                let list = staging.appendingPathComponent(".scene-files.txt")
                let patterns = [
                    "regex:^assets/(fonts|materials|models|particles|scripts|zcompat)/",
                    "regex:^assets/(effects|presets)/(?!([^/]+/)*preview[^/]*/)",
                    "regex:^assets/shaders/(?!([^/]+/)*(hlsl|editor)/)"
                ]
                try (patterns.joined(separator: "\n") + "\n").write(to: list, atomically: true, encoding: .utf8)
                arguments += ["-depot", "431961", "-depot", "431966", "-filelist", list.path]
            }
            try pipe.launch(arguments + ["-dir", staging.path, "-validate"], in: staging)
            try pipe.send(login.params, close: true)
        } catch { pipe.stop(); throw error }
        try await withCheckedThrowingContinuation { continuation in
            completion = continuation
            timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3600))
                if !Task.isCancelled { self?.finish(WorkshopError("下载超时，请重试。")) }
            }
        }
    }
    func cancel() { finish(CancellationError()) }
    private func finish(_ error: Error?) {
        pipe.stop()
        timer?.cancel()
        if let error { completion?.resume(throwing: error) } else { completion?.resume() }
        completion = nil
    }
}
