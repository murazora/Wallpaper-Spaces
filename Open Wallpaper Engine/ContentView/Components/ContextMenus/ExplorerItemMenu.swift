import SwiftUI

struct ExplorerItemMenu: View {
    @EnvironmentObject private var workshop: WorkshopModel
    let item: WEWallpaper
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var player: WallpaperViewModel

    var body: some View {
        if !item.isWeb {
            Button("静音预览") { workshop.presentLocal(item, player: player) }
        }
        Button(player.activity.favorites.contains(item.folder) ? "取消本机收藏" : "加入本机收藏") {
            player.toggleFavorite(item.folder)
        }
        GroupMembershipMenu(browser: viewModel, player: player, folders: [item.folder])
        Divider()
        Menu("应用到桌面") {
            ForEach(player.layout.spaces) { space in
                Button(space.name + (space.isCurrent ? "（当前）" : "")) { player.apply(item, to: [space.id]) }
            }
            Divider()
            Button("所有桌面") { player.apply(item, to: player.layout.ids) }
        }
        if player.showTerminal {
            KaliTerminalAction(item: item, player: player)
        }
        Divider()
        Button("编辑名称与标签…") { viewModel.editing = item }
        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.wallpaperDirectory]) }
        Button("移到废纸篓…", role: .destructive) { viewModel.deletion = item }
    }
}

struct EditWallpaper: View {
    let item: WEWallpaper
    @ObservedObject var player: WallpaperViewModel
    @State private var name = ""
    @State private var tags = ""
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("编辑壁纸").font(.title2.bold())
            Form {
                TextField("名称", text: $name)
                TextField("标签", text: $tags, prompt: Text("用逗号分隔"))
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    do {
                        let file = item.wallpaperDirectory.appendingPathComponent("project.json")
                        let data = try Data(contentsOf: file)
                        var json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                        json["title"] = name
                        json["tags"] = tags.components(separatedBy: CharacterSet(charactersIn: "，,"))
                            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
                            .write(to: file, options: .atomic)
                        player.refreshLibrary()
                    } catch { player.notice = error.localizedDescription }
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(name.isEmpty)
            }
        }.padding(24).frame(width: 420)
        .onAppear { name = item.title; tags = (item.project.tags ?? []).joined(separator: "，") }
    }
}
