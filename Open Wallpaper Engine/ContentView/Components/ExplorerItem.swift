import SwiftUI

struct ExplorerItem: View {
    let item: WEWallpaper
    @ObservedObject var player: WallpaperViewModel
    let selection: LibrarySelection
    let choose: () -> Void

    var body: some View {
        let chosen = selection.active ? selection.folders.contains(item.folder) : item.folder == player.selectedFolder
        let spaces = player.layout.spaces.filter { player.assignments.folders[$0.id] == item.folder }
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 9) {
                WallpaperThumbnail(item: item)
                    .overlay(alignment: .bottomLeading) {
                        if !spaces.isEmpty {
                            Text("桌面 " + spaces.map { String($0.number) }.joined(separator: "、"))
                                .lineLimit(1).font(.caption.weight(.medium))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.regularMaterial, in: Capsule()).padding(8)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .inset(by: -3).strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                Text(item.title).font(.callout.weight(chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? Color.accentColor : Color.primary)
                    .lineLimit(1).truncationMode(.middle).padding(.horizontal, 2)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(WallpaperDragSource(item: item, player: player, enabled: !selection.active))
        .overlay(alignment: .topLeading) {
            if selection.active {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(chosen ? Color.white : Color.primary, Color.accentColor)
                    .font(.title2).background(.regularMaterial, in: Circle())
                    .padding(8).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            if player.activity.favorites.contains(item.folder) {
                Image(systemName: "heart.fill").foregroundStyle(.pink).font(.caption)
                    .frame(width: 23, height: 23).background(.regularMaterial, in: Circle())
                    .padding(7).allowsHitTesting(false).accessibilityLabel("已收藏")
            }
        }
        .help(item.title + (selection.active ? " · 按住 ⇧ 连选" : " · 拖到桌面或右侧预览以应用"))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The sidebar, rotation editor and grid can ask for the same image together.
/// Decode once, off the main actor, with a small cost-limited memory cache.
actor LibraryThumbnails {
    static let shared = LibraryThumbnails()
    private let images = NSCache<NSString,CGImage>()
    init() {
        images.countLimit = 96
        images.totalCostLimit = 40 * 1024 * 1024
    }
    func decode(_ url: URL) -> CGImage? {
        guard !Task.isCancelled,
              let metadata = try? url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey,.isRegularFileKey]),
              metadata.isRegularFile == true, let bytes = metadata.fileSize,
              let stamp = metadata.contentModificationDate else { return nil }
        let key = "\(url.path)|\(bytes)|\(stamp.timeIntervalSinceReferenceDate)" as NSString
        if let cached = images.object(forKey:key) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:720,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else { return nil }
        images.setObject(thumbnail,forKey:key,cost:thumbnail.bytesPerRow * thumbnail.height)
        return thumbnail
    }
}

struct WallpaperThumbnail: View {
    let item: WEWallpaper
    @State private var image: NSImage?

    var body: some View {
        Rectangle().fill(.quaternary).aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: item.isScene ? "square.3.layers.3d" : item.isWeb ? "globe" : "film")
                        .font(.title).foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .task(id: item.previewURL) {
                image = nil
                guard let url = item.previewURL else { return }
                let result = await LibraryThumbnails.shared.decode(url)
                if let result, !Task.isCancelled { image = NSImage(cgImage: result, size: .zero) }
            }
    }
}
