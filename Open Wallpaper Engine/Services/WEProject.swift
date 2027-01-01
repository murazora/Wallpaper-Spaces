//
//  WEProject.swift
//  Open Wallpaper Engine
//
//  Created by Haren on 2023/6/5.
//

import SwiftUI
import ImageIO

struct WEProjectPropertyOption: Codable, Equatable, Hashable {
    var label: String
    var value: String
}

struct WEProjectProperty: Codable, Equatable, Hashable {
    // optional
    var condition: String?
    var index: Int?
    var options: [WEProjectPropertyOption]?
    var order: Int?
    
    // must have
    var text: String
    var type: String
    var value: String
}

struct WEProjectProperties: Codable, Equatable, Hashable {
    var schemecolor: WEProjectProperty?
}

struct WEProjectGeneral: Codable, Equatable, Hashable {
    var properties: WEProjectProperties
}

enum WorkshopId: Codable, Equatable, Hashable {
    case int(Int)
    case string(String)
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let x = try? container.decode(Int.self) {
            self = .int(x)
            return
        }
        if let x = try? container.decode(String.self) {
            self = .string(x)
            return
        }
        throw DecodingError.typeMismatch(Self.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Wrong type for Workshop ID"))
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let x):
            try container.encode(x)
        case .string(let x):
            try container.encode(x)
        }
    }
}

struct WEProject: Codable, Equatable, Hashable {
    var contentrating: String?
    var description: String?
    var file: String
    var general: WEProjectGeneral?
    var preview: String
    var tags: [String]?
    var title: String
    var visibility: String?
    var workshopid: WorkshopId?
    var type: String
    var version: Int?
    
    static let invalid = Self(file: "",
                              preview: "",
                              title: "Error", 
                              type: "video")
}

struct WEWallpaper: Codable, RawRepresentable, Identifiable {
    
    var id: String { wallpaperDirectory.standardizedFileURL.path }
    var rawValue: String {
        do {
            let rawValueData = try JSONEncoder().encode(self)
            return String(data: rawValueData, encoding: .utf8)!
        } catch {
            print(error)
            return ""
        }
    }
    
    let wallpaperDirectory: URL
    /// Used in every filter, grid identifier and membership check. Avoid
    /// repeatedly asking Foundation to parse the same URL on each redraw.
    let folder: String
    var project: WEProject
    
    init(using project: WEProject, where url: URL) {
        self.wallpaperDirectory = url
        self.folder = url.lastPathComponent
        self.project = project
    }
    
    enum CodingKeys: CodingKey {
        case wallpaperDirectory
        case project
        // <all the other elements too>
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.wallpaperDirectory = try container.decode(URL.self, forKey: .wallpaperDirectory)
        self.folder = wallpaperDirectory.lastPathComponent
        self.project = try container.decode(WEProject.self, forKey: .project)
        // <and so on>
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(wallpaperDirectory, forKey: .wallpaperDirectory)
        try container.encode(project, forKey: .project)
        // <and so on>
    }
    
    init?(rawValue: String) {
        if let rawValueData = rawValue.data(using: .utf8),
           let wallpaper = try? JSONDecoder().decode(WEWallpaper.self, from: rawValueData) {
            self = wallpaper
        } else {
            return nil
        }
    }
}

enum WEWallpaperSortingMethod: String {
    case name, rating, likes, size, dateSubscribed, dateAdded
}

enum WEWallpaperSortingSequence: String, CaseIterable {
    case increased, decreased
}

enum WEInitError: Error {
    enum WEJSONProjectInitError: Error {
        case notFound, corrupted, mismatched, unkownError
    }
    
    enum WEResourcesInitError: Error {
        case notFound, mismatchedFormat, corrupted, unkownError
    }
    
    enum WEPreviewInitError: Error {
        case notFound, notImage, unkownError
    }
    
    case badDirectoryPath
    case JSONProject(was: WEJSONProjectInitError)
    case resources(was: WEResourcesInitError)
    case preview(was: WEPreviewInitError)
}

extension WEWallpaper {
    var title: String { project.title.isEmpty ? folder : project.title }
    var steamID: String? {
        switch project.workshopid {
        case .string(let id): id
        case .int(let id): String(id)
        case nil: nil
        }
    }
    func matches(search: String) -> Bool {
        let terms = search.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        var fields = [title, folder] + (project.tags ?? [])
        if let steamID { fields.append(steamID) }
        let text = fields.joined(separator: " ")
        return terms.allSatisfy { text.localizedStandardContains(String($0)) }
    }
    var isWeb: Bool { project.type.lowercased() == "web" }
    var isScene: Bool { project.type.lowercased() == "scene" }
    var media: URL? {
        guard let name = Self.relative(project.file) else { return nil }
        if isScene {
            let path = name as NSString
            guard path.pathExtension.lowercased() == "json" else { return nil }
            let package = path.deletingPathExtension + ".pkg"
            if let url = file(named:package) { return url }
        }
        return file(named:name)
    }
    var rating: FRAgeRating {
        FRAgeRating.classification((project.tags ?? []) + [project.contentrating ?? ""]) ?? .everyone
    }
    var previewURL: URL? { file(named: project.preview) }

    /// Windows Workshop projects sometimes ship relative backslash paths.
    /// Normalize before resolving any component, including scene packages.
    static func relative(_ input: String) -> String? {
        let name = input.replacingOccurrences(of:"\\", with:"/")
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\0"),
              !name.contains(":"), !name.split(separator:"/").contains("..") else { return nil }
        return name
    }
    private func file(named input: String) -> URL? {
        guard let name = Self.relative(input) else { return nil }
        let base = wallpaperDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let url = base.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
        guard url.path.hasPrefix(base.path + "/"),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return url
    }

    static func read(_ directory: URL) -> WEWallpaper? {
        let json = directory.appendingPathComponent("project.json")
        guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let info = try? json.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size <= 4_194_304,
              let data = try? Data(contentsOf: json),
              let project = decodeProject(data),
              ["video", "web", "scene"].contains(project.type.lowercased()) else { return nil }
        return WEWallpaper(using: project, where: directory)
    }
}

extension WEWallpaper {
    static func decodeProject(_ data: Data) -> WEProject? {
        if let typed = try? JSONDecoder().decode(WEProject.self, from: data) { return typed }
        // Custom properties have arbitrary types. Keep them in the author's
        // manifest for the renderer and decode only the library's fields here.
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = raw["type"] as? String, ["scene","video","web"].contains(type.lowercased()),
              let name = raw["file"] as? String, let title = raw["title"] as? String else { return nil }
        let id = raw["workshopid"] as? String ?? (raw["workshopid"] as? NSNumber)?.stringValue
        let tags = (raw["tags"] as? [Any])?.compactMap { $0 as? String }
        return WEProject(contentrating:raw["contentrating"] as? String, description:raw["description"] as? String,
                         file:name, preview:raw["preview"] as? String ?? "", tags:tags,
                         title:title, visibility:raw["visibility"] as? String, workshopid:id.map(WorkshopId.string),
                         type:type, version:raw["version"] as? Int)
    }
}

/// The raw values preserve the original library preference. On Steam the
/// historical second tag "Partial Nudity" is now named "Questionable".
struct FRAgeRating: OptionSet, Hashable, Codable {
    let rawValue: Int
    static let everyone = Self(rawValue: 1)
    static let partialNudity = Self(rawValue: 2)
    static let mature = Self(rawValue: 4)
    static let all: Self = [.everyone, .partialNudity, .mature]
    static let options: [Self] = [.everyone, .partialNudity, .mature]
    static let none: Self = []
    var tag: String {
        switch self { case .everyone: "Everyone"; case .partialNudity: "Questionable"; case .mature: "Mature"; default: "" }
    }
    var label: String {
        switch self { case .everyone: "大众化 (G)"; case .partialNudity: "有争议 (PG-13)"; case .mature: "成人 (R-18)"; default: "全部" }
    }
    var selected: [Self] { Self.options.filter { contains($0) } }
    var excluded: [String] { Self.options.filter { !contains($0) }.map(\.tag) }
    static func classification(_ tags: [String]) -> Self? {
        let keys = Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        if keys.contains("mature") { return .mature }
        if !keys.isDisjoint(with: ["questionable","partial nudity","suggestive"]) { return .partialNudity }
        return keys.contains("everyone") ? .everyone : nil
    }
    func accepts(_ tags: [String]) -> Bool {
        if self == .all { return true }
        guard let rating = Self.classification(tags) else { return false }
        return contains(rating)
    }
}
