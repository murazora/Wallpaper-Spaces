import Foundation
import ImageIO
import UniformTypeIdentifiers

typealias SteamObject = [String: Any]

struct WorkshopError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
    static let unavailable = WorkshopError("无法读取 Steam 创意工坊，请检查网络后重试。")
    static let invalidProject = WorkshopError("项目文件缺失、格式不兼容或含有不安全的路径，未加入壁纸库。")
}

enum WorkshopSection: String, CaseIterable, Identifiable {
    case discover = "发现", subscriptions = "我的订阅", favorites = "我的收藏"
    var id: Self { self }
}

enum WorkshopSort: String, CaseIterable, Identifiable {
    case trending = "本周热门", recent = "最新发布", rated = "最高评价"
    var id: Self { self }
    var web: String {
        switch self { case .trending: "trend"; case .recent: "mostrecent"; case .rated: "toprated" }
    }
    var rank: Int {
        switch self { case .trending: 3; case .recent: 1; case .rated: 0 }
    }
}

struct WorkshopSearch {
    var text = ""
    var sort = WorkshopSort.trending
    var page = 1
    var filters = WallpaperFilters()
    var requiredTags: [String] { filters.requiredTags }
    var excludedTags: [String] { filters.excludedTags }
    var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func itemID(_ value: String) -> String? {
        var id = value
        if let parts = URLComponents(string: value), parts.scheme == "https",
           parts.host?.lowercased() == "steamcommunity.com",
           ["/sharedfiles/filedetails", "/workshop/filedetails"].contains(parts.path.trimmingSuffixSlash) {
            id = parts.queryItems?.first(where: { $0.name == "id" })?.value ?? ""
        }
        guard id.count >= 6, let number = UInt64(id), String(number) == id else { return nil }
        return id
    }

    var parameters: SteamObject {
        var body: SteamObject = ["appid": 431960, "page": page, "numperpage": 30,
            "requiredtags": requiredTags, "match_all_tags": true, "return_tags": true, "return_kv_tags": true,
            "return_details": true, "query_type": query.isEmpty ? sort.rank : 12]
        if !excludedTags.isEmpty { body["excludedtags"] = excludedTags }
        if !query.isEmpty { body["search_text"] = query }
        if sort == .trending && query.isEmpty { body["days"] = 7 }
        return body
    }

    var publicURL: URL {
        var parts = URLComponents(string: "https://steamcommunity.com/workshop/browse/")!
        var items = [URLQueryItem(name: "appid", value: "431960")]
        items += requiredTags.map { URLQueryItem(name: "requiredtags[]", value: $0) }
        items += excludedTags.map { URLQueryItem(name: "excludedtags[]", value: $0) }
        items.append(.init(name: "browsesort", value: query.isEmpty ? sort.web : "textsearch"))
        if !query.isEmpty { items.append(.init(name: "searchtext", value: query)) }
        if sort == .trending && query.isEmpty { items.append(.init(name: "days", value: "7")) }
        items.append(.init(name: "l", value: "schinese"))
        items.append(.init(name: "p", value: String(page)))
        parts.queryItems = items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }
}

private extension String {
    var trimmingSuffixSlash: String { hasSuffix("/") ? String(dropLast()) : self }
}

struct WorkshopItem: Identifiable {
    let id: String
    let title: String
    let kind: String
    let tags: [String]
    let size: Int64
    let thumbnail: URL?
    let updated: Int
    var supported: Bool { !tags.contains("Preset") && ["Video", "Web", "Scene"].contains(kind) }
    var format: String {
        if tags.contains("Preset") { return "预设" }
        return switch kind { case "Web": "网页"; case "Video": "视频"; case "Scene": "场景"; case "Application": "应用程序"; default: "其他" }
    }
    var sizeText: String { size > 0 ? ByteCountFormatter.string(fromByteCount: size, countStyle: .file) : "" }
    var resolution: String? { tags.first { $0.contains(" x ") } }
    var url: URL { URL(string: "https://steamcommunity.com/sharedfiles/filedetails/?id=" + id)! }
    var folder: String { "Steam-" + id }
    static let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WorkshopArtwork", isDirectory: true)
    var previewName: String { "\(id)-\(updated).jpg" }
    var proxy: WEWallpaper {
        let project = WEProject(file: "", preview: previewName, tags: tags, title: title,
                                workshopid: .string(id), type: kind.lowercased())
        return WEWallpaper(using: project, where: Self.cache)
    }
    var previewFile: URL { Self.cache.appendingPathComponent(previewName) }

    init?(_ object: SteamObject) {
        guard let rawID = object["publishedfileid"] as? String,
              WorkshopSearch.itemID(rawID) == rawID,
              (object["consumer_app_id"] as? Int ?? object["consumer_appid"] as? Int) == 431960,
              (object["result"] as? Int ?? 1) == 1, (object["banned"] as? Int ?? 0) == 0,
              let name = object["title"] as? String, !name.isEmpty else { return nil }
        id = rawID
        title = String(name.prefix(256))
        var names = (object["tags"] as? [SteamObject] ?? []).compactMap { $0["tag"] as? String }
        kind = ["Application", "Scene", "Web", "Video"].first(where: names.contains) ?? "Other"
        if kind == "Video" || kind == "Scene", let pairs = object["kvtags"] as? [SteamObject],
           pairs.contains(where: { $0["key"] as? String == "app_workshop_eula_version" && $0["value"] as? String == "3" }) {
            names.append("Mobile")
        }
        tags = names
        updated = object["time_updated"] as? Int ?? 0
        size = Int64(object["file_size"] as? String ?? "") ?? (object["file_size"] as? NSNumber)?.int64Value ?? 0
        if let raw = object["preview_url"] as? String, let image = URL(string: raw),
           image.scheme == "https", let host = image.host?.lowercased(),
           [".steamusercontent.com", ".steamstatic.com", ".akamaihd.net", ".steampowered.com"].contains(where: host.hasSuffix) {
            thumbnail = image
        } else { thumbnail = nil }
    }

    static func parse(_ objects: [SteamObject], matching tags: [String]) -> [Self] {
        var seen = Set<String>()
        return objects.compactMap(Self.init).filter {
            Set(tags).isSubset(of: $0.tags.map { $0 == "Partial Nudity" ? "Questionable" : $0 }) && seen.insert($0.id).inserted
        }
    }

    static func trimCache() {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: Array(keys)) else { return }
        let files = urls.compactMap { url -> (URL, Date, Int)? in
            guard url.pathExtension == "jpg", let info = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, info.contentModificationDate ?? .distantPast, info.fileSize ?? 0)
        }
        var total = 0
        for (url, _, size) in files.sorted(by: { $0.1 > $1.1 }) {
            total += size
            if total > 96 * 1024 * 1024 { try? fm.removeItem(at: url) }
        }
    }

    // Keep a small, static thumbnail even when the Workshop preview is a large GIF.
    func loadPreview() async -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: previewFile.path) { return true }
        guard let thumbnail, !Task.isCancelled else { return false }
        do {
            let data = try await WorkshopAPI.fetch(URLRequest(url: thumbnail), limit: 12_000_000)
            guard !Task.isCancelled, let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 720, kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else { return false }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return false }
            try fm.createDirectory(at: Self.cache, withIntermediateDirectories: true)
            try (output as Data).write(to: previewFile, options: .atomic)
            return true
        } catch { return false }
    }
}

enum WorkshopAPI {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 42
        config.httpMaximumConnectionsPerHost = 5
        return URLSession(configuration: config)
    }()

    static func fetch(_ request: URLRequest, limit: Int) async throws -> Data {
        let (tmp, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let size = try tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else {
            throw WorkshopError.unavailable
        }
        return try Data(contentsOf: tmp)
    }

    static func ids(in html: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"filedetails/\?id=([0-9]{6,20})"#)
        var seen = Set<String>()
        var ids: [String] = []
        for match in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            let id = (html as NSString).substring(with: match.range(at: 1))
            if seen.insert(id).inserted { ids.append(id) }
            if ids.count == 30 { break }
        }
        return ids
    }

    static func details(_ ids: [String]) async throws -> [WorkshopItem] {
        guard !ids.isEmpty else { return [] }
        guard ids.count <= 100, ids.allSatisfy({ WorkshopSearch.itemID($0) == $0 }) else { throw WorkshopError.unavailable }
        var request = URLRequest(url: URL(string: "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let params = ["itemcount=\(ids.count)"] + ids.enumerated().map { "publishedfileids[\($0.offset)]=\($0.element)" }
        request.httpBody = Data(params.joined(separator: "&").utf8)
        let data = try await fetch(request, limit: 8_000_000)
        guard let json = try JSONSerialization.jsonObject(with: data) as? SteamObject,
              let response = json["response"] as? SteamObject,
              let files = response["publishedfiledetails"] as? [SteamObject] else { throw WorkshopError.unavailable }
        return WorkshopItem.parse(files, matching: []).filter { ids.contains($0.id) }
    }

    static func browse(_ search: WorkshopSearch) async throws -> ([WorkshopItem], Bool) {
        let data = try await fetch(URLRequest(url: search.publicURL), limit: 4_000_000)
        let html = String(decoding: data, as: UTF8.self)
        let ids = ids(in: html)
        if ids.isEmpty && !html.contains("431960") { throw WorkshopError.unavailable }
        let items = try await details(ids)
        return (items.filter { search.filters.accepts($0) }, ids.count == 30)
    }
}

extension WorkshopItem {
    static func isScenePackage(_ url: URL) -> Bool {
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 12), header.count == 12 else { return false }
        return header.starts(with: [8, 0, 0, 0, 80, 75, 71, 86]) && header.suffix(4).allSatisfy { (48...57).contains($0) }
    }

    /// Process only fresh, private staging directories. Never modify an existing library entry.
    func prepare(_ directory: URL) throws -> WEWallpaper {
        let fm = FileManager.default
        let json = directory.appendingPathComponent("project.json")
        guard supported, try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              let tree = fm.enumerator(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey]) else {
            throw WorkshopError.invalidProject
        }
        for case let url as URL in tree {
            let ext = url.pathExtension.lowercased()
            guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
                  (ext != "pkg" || (kind == "Scene" && Self.isScenePackage(url))),
                  !["app","command","exe","dmg","scpt","workflow","sh","dylib","dll","bat","scr"].contains(ext) else {
                throw WorkshopError.invalidProject
            }
        }
        let info = try json.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, (info.fileSize ?? Int.max) <= 4_194_304,
              let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? SteamObject,
              let type = raw["type"] as? String, type.lowercased() == kind.lowercased(),
              let name = raw["file"] as? String else { throw WorkshopError.invalidProject }
        let file = name.replacingOccurrences(of: "\\", with: "/")
        let allowed = kind == "Scene" ? ["json"] : kind == "Web" ? ["html", "htm"] : ["mp4", "m4v", "mov", "mpg", "mpeg", "webm"]
        guard allowed.contains((file as NSString).pathExtension.lowercased()) else {
            throw WorkshopError("系统播放器暂不支持此壁纸的文件格式。")
        }
        var project = WEProject(file: file, preview: raw["preview"] as? String ?? "", tags: tags, title: title,
                                workshopid: .string(id), type: kind.lowercased())
        project.contentrating = FRAgeRating.classification(tags + [raw["contentrating"] as? String ?? ""])?.tag
        let item = WEWallpaper(using: project, where: directory)
        guard let media = item.media, (try media.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
            throw WorkshopError.invalidProject
        }
        if item.previewURL == nil {
            project.preview = ""
            if fm.fileExists(atPath: previewFile.path) {
                let dest = directory.appendingPathComponent("steam-preview-\(id).jpg")
                if (try? fm.copyItem(at: previewFile, to: dest)) != nil { project.preview = dest.lastPathComponent }
            }
        }
        // Preserve extra author metadata for exports while normalizing the library manifest.
        try fm.moveItem(at: json, to: directory.appendingPathComponent(".workshop-original.json"))
        if kind == "Scene" {
            var manifest = raw
            manifest["file"] = project.file
            manifest["preview"] = project.preview
            manifest["title"] = project.title
            manifest["contentrating"] = project.contentrating
            manifest["workshopid"] = id
            manifest["tags"] = tags
            try JSONSerialization.data(withJSONObject: manifest).write(to: json, options: .atomic)
        } else {
            try JSONEncoder().encode(project).write(to: json, options: .atomic)
        }
        let bookkeeping = directory.appendingPathComponent(".DepotDownloader")
        if fm.fileExists(atPath: bookkeeping.path) { try fm.removeItem(at: bookkeeping) }
        guard let ready = WEWallpaper.read(directory), ready.media != nil else { throw WorkshopError.invalidProject }
        return ready
    }

    func commit(_ directory: URL, library: URL) throws -> WEWallpaper {
        let dest = library.appendingPathComponent(folder, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: dest.path) else {
            throw WorkshopError("壁纸库中已有同名文件夹，已保留原文件。")
        }
        try FileManager.default.moveItem(at: directory, to: dest)
        guard let saved = WEWallpaper.read(dest), saved.media != nil else { throw WorkshopError.invalidProject }
        return saved
    }
}
