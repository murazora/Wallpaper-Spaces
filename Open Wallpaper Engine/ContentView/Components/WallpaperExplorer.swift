import SwiftUI

struct WallpaperExplorer: View {
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    let items: [WEWallpaper]
    let ordered: [String]

    var body: some View {
        Group {
            if items.isEmpty {
                WallpaperEmptyState {
                    Label(player.library.isEmpty ? "导入第一张壁纸" : "没有匹配的壁纸", systemImage: viewModel.section.icon)
                } description: {
                    Text(emptyMessage)
                } actions: {
                    if player.library.isEmpty {
                        Button("选择文件…") { AppDelegate.shared.openImportFromFolderPanel() }
                    } else {
                        Button("显示全部") { viewModel.resetLibrarySearch() }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: viewModel.explorerIconSize), spacing: 16)],
                              alignment: .leading, spacing: 20) {
                        ForEach(items, id: \.folder) { item in
                            ExplorerItem(item: item, player: player, selection: viewModel.selection) {
                                let flags = NSEvent.modifierFlags
                                if viewModel.selection.active || flags.contains(.command) || flags.contains(.shift) {
                                    viewModel.selection.toggle(item.folder, in: ordered, extending: flags.contains(.shift),
                                                               previous: player.selectedFolder)
                                }
                                player.selectedFolder = item.folder
                            }
                            .contextMenu {
                                if !viewModel.selection.active {
                                    ExplorerItemMenu(item: item, viewModel: viewModel, player: player)
                                }
                            }
                        }
                    }.padding(.horizontal, 22).padding(.vertical, 6)
                }
                .id(viewModel.section)
                .contextMenu { ExplorerGlobalMenu(viewModel: viewModel, wallpaperViewModel: player) }
            }
        }
        .wallpaperChange(of: ordered, initial: true) { folders in
            if viewModel.selection.active { viewModel.selection.reconcile(folders) }
            if !folders.contains(player.selectedFolder ?? "") { player.selectedFolder = folders.first }
        }
        .wallpaperChange(of: player.selectedFolder) { folder in
            guard let folder, !items.contains(where:{ $0.folder == folder }) else { return }
            player.selectedFolder = items.first?.folder
        }
    }

    private var emptyMessage: String {
        if player.library.isEmpty { return "将视频或包含 project.json 的文件夹拖到这里。" }
        if viewModel.groupID != nil { return "试试其他分组，或从壁纸右键菜单将它加入这个分组。" }
        if viewModel.query.isEmpty {
            switch viewModel.section {
            case .favorites where player.activity.favorites.isEmpty: return "点壁纸旁的爱心加入本机收藏。"
            case .recent where player.activity.recent.isEmpty: return "这里会显示最近应用过的壁纸。"
            case .playing where player.usedFolders.isEmpty: return "所有桌面都在使用系统壁纸。"
            default: break
            }
        }
        return "换个关键词或重置筛选。"
    }
}
