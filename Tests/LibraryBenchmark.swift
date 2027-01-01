import Foundation

/// A reproducible metadata-only comparison. Run in Release mode, offline.
/// File enumeration, thumbnail decoding and SwiftUI layout are intentionally
/// outside the measured region. Both paths must return the same folders.
@main struct LibraryBenchmark {
    static func main() {
        let library = (0..<5_000).map { index -> WEWallpaper in
            let tags = [index.isMultiple(of: 3) ? "Nature" : "Abstract", "Landscape", "1920 x 1080"]
            let title = (index.isMultiple(of: 5) ? "静夜 • Moon" : "山谷 • Dawn") + " \(index)"
            let project = WEProject(file: "sample.mp4", preview: "poster.jpg", tags: tags, title: title,
                                    workshopid: .int(900_000 + index), type: "Video")
            return WEWallpaper(using: project, where: URL(fileURLWithPath: "/Samples/Folder-\(index)"))
        }
        let queries = ["moon", "谷 nature", "Folder-17", "902301", "静夜 1080"]
        let start = DispatchTime.now().uptimeNanoseconds
        let documents = Dictionary(uniqueKeysWithValues: library.map { ($0.folder, LibrarySearch.Document($0)) })
        let indexTime = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        print("Synthetic wallpapers:", library.count, "index setup:", String(format: "%.1f ms", indexTime))
        func median(_ filter: (String) -> [String]) -> Double {
            var times = [Double]()
            for _ in 0..<3 {
                for query in queries {
                    let begin = DispatchTime.now().uptimeNanoseconds
                    let result = filter(query)
                    let elapsed = DispatchTime.now().uptimeNanoseconds - begin
                    precondition(!result.isEmpty)
                    times.append(Double(elapsed) / 1_000_000)
                }
            }
            return times.sorted()[times.count / 2]
        }
        func original(_ term: String) -> [String] {
            library.filter { $0.matches(search: term) }.map(\.folder)
        }
        func indexed(_ term: String) -> [String] {
            let query = LibrarySearch(term)
            return library.compactMap { item -> String? in
                let key = item.folder
                return query.matches(documents[key]!, favorite: false, playing: false) ? key : nil
            }
        }
        for term in queries { precondition(original(term) == indexed(term)) }
        let before = median(original)
        let after = median(indexed)
        print(String(format: "Median per query (15 samples): original %.2f ms, indexed %.2f ms", before, after))
    }
}
