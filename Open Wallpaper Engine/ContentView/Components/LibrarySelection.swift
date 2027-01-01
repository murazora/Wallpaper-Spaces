import SwiftUI

struct GroupEditorRequest: Identifiable {
    let id = UUID()
    var existing: LibraryGroup?
    var folders: Set<String> = []
}

struct LibraryGroupEditor: View {
    let request: GroupEditorRequest
    @ObservedObject var player: WallpaperViewModel
    @ObservedObject var browser: ContentViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @State private var deleting = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(request.existing == nil ? "新建本机分组" : "编辑本机分组").font(.title2.bold())
            TextField("分组名称", text: $name).textFieldStyle(.roundedBorder).focused($focused)
                .onSubmit { save() }
            if let error {
                Text(error).foregroundStyle(.red)
            } else if !request.folders.isEmpty {
                Text("将所选的 \(request.folders.count) 张壁纸加入分组。原文件和工坊收藏保持不变。")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("一张壁纸可以加入多个分组。分组仅保存在这台 Mac 上。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if request.existing != nil {
                    Button("删除分组…", role: .destructive) { deleting = true }
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存", action: save).keyboardShortcut(.defaultAction)
                    .disabled(DesktopProfile.cleaned(name).isEmpty)
            }
        }.padding(22).frame(width: 420)
        .onAppear { name = request.existing?.name ?? ""; focused = true }
        .alert("删除分组「\(request.existing?.name ?? "")」？", isPresented: $deleting) {
            Button("删除分组", role: .destructive) {
                if let group = request.existing {
                    if browser.groupID == group.id { browser.groupID = nil }
                    player.removeGroup(group.id)
                }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: { Text("分组中的壁纸、收藏和桌面设置都会保留。") }
    }
    private func save() {
        error = player.saveGroup(id: request.existing?.id, name: name, including: request.folders)
        if error == nil { dismiss() }
    }
}

struct LibraryGroupPicker: View {
    @ObservedObject var browser: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    var body: some View {
        let selected = player.groups.first { $0.id == browser.groupID }
        Menu {
            Picker("本机分组", selection: $browser.groupID) {
                Text("所有分组").tag(nil as UUID?)
                ForEach(player.groups) { group in
                    Text(group.name).tag(Optional(group.id))
                }
            }.pickerStyle(.inline)
            Divider()
            Button("新建分组…") { browser.groupEditor = GroupEditorRequest() }
            if let selected {
                Button("编辑当前分组…") { browser.groupEditor = GroupEditorRequest(existing: selected) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: selected == nil ? "folder" : "folder.fill")
                Text(selected?.name ?? "分组").lineLimit(1).truncationMode(.tail)
            }
            .foregroundStyle(selected == nil ? Color.primary : Color.accentColor)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(minWidth: 60, idealWidth: selected == nil ? 60 : 88, maxWidth: selected == nil ? 60 : 110)
            .help(selected?.name ?? "按本机分组查看").accessibilityLabel("本机分组")
    }
}

struct GroupMembershipMenu: View {
    @ObservedObject var browser: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    let folders: Set<String>
    var body: some View {
        Menu("分组") {
            Button("加入新分组…") { browser.groupEditor = GroupEditorRequest(folders: folders) }
            if !player.groups.isEmpty { Divider() }
            ForEach(player.groups) { group in
                let included = folders.isSubset(of: group.folders)
                Button((included ? "移出「" : "加入「") + group.name + "」") {
                    player.setMembership(!included, group: group.id, folders: folders)
                }
            }
        }
    }
}

struct LibrarySelectionBar: View {
    @ObservedObject var browser: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    let ordered: [String]

    var body: some View {
        let selected = ordered.filter(browser.selection.folders.contains)
        let all = selected.count == ordered.count && !ordered.isEmpty
        HStack(spacing: 10) {
            Text("已选 \(selected.count) 张").font(.headline.monospacedDigit()).lineLimit(1)
            Button(all ? "取消全选" : "全选") { browser.selection.selectAll(all ? [] : ordered) }
                .disabled(ordered.isEmpty).help("只选择当前显示的壁纸")
            Spacer(minLength: 0)
            Menu("收藏") {
                Button("加入本机收藏") { player.setFavorite(true, for: Set(selected)) }
                Button("取消本机收藏") { player.setFavorite(false, for: Set(selected)) }
            }.fixedSize().disabled(selected.isEmpty)
            GroupMembershipMenu(browser: browser, player: player, folders: Set(selected))
                .fixedSize().disabled(selected.isEmpty)
            Button("创建轮播…") { player.editRotation(player.targets, choosing: selected) }
                .disabled(selected.count < 2 || player.targets.isEmpty)
                .help("按当前显示顺序添加到轮播，可在下一步调整")
        }
        .padding(.horizontal, 22).padding(.vertical, 13)
        .background(.bar)
    }
}

struct LibrarySearchHelp: View {
    @ObservedObject var browser: ContentViewModel
    @Binding var presented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("搜索壁纸库").font(.headline)
            Text("空格组合多个条件，用双引号查找短语。点按示例添加到搜索框。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            example("type:视频", "类型，也支持场景和网页")
            example("#Nature", "作品标签")
            example("is:favorite", "已在本机收藏")
            example("is:playing", "桌面正在使用")
            example("-夜晚", "排除关键词或条件")
            example("id:123456", "完整的工坊编号")
        }.padding(15).frame(width: 304)
    }

    private func example(_ term: String, _ explanation: String) -> some View {
        HStack {
            Button(term) {
                browser.query = [browser.query, term].filter { !$0.isEmpty }.joined(separator: " ")
                presented = false
                NotificationCenter.default.post(name: .focusWallpaperSearch, object: nil)
            }.buttonStyle(.link).font(.system(.callout, design: .monospaced))
            Spacer()
            Text(explanation).font(.callout)
        }
    }
}
