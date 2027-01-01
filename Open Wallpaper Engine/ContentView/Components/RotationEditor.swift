import SwiftUI

/// Local edits stay in this sheet until the user commits. Reordering a Space
/// while the sheet is open never changes which desktop receives the playlist.
struct RotationEditor: View {
    let request: RotationEditorRequest
    @ObservedObject var player: WallpaperViewModel
    @ObservedObject var browser: ContentViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var favoritesOnly = false
    @State private var chosen: [String]
    @State private var seconds: Int
    @State private var shuffled: Bool
    @State private var problem: String?
    @State private var eligible = Set<String>()

    init(request: RotationEditorRequest, player: WallpaperViewModel, browser: ContentViewModel) {
        self.request = request
        self.player = player
        self.browser = browser
        _chosen = State(initialValue: request.initial)
        _seconds = State(initialValue: request.seconds)
        _shuffled = State(initialValue: request.shuffled)
    }

    private var targets: String {
        player.layout.spaces.filter { request.targets.contains($0.id) }.map(\.name).joined(separator: "、")
    }

    private var items: [WEWallpaper] {
        let search = LibrarySearch(query)
        let used = player.usedFolders
        return player.library.filter {
            eligible.contains($0.folder) && browser.filters.accepts($0)
            && (!favoritesOnly || player.activity.favorites.contains($0.folder))
            && player.matches($0.folder, search: search, used: used)
        }
    }

    private var ready: Bool {
        chosen.count >= 2 && Set(chosen).isSubset(of: eligible) && request.targets.isSubset(of: player.layout.ids)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("桌面轮播").font(.title2.bold())
                    Text(targets.isEmpty ? "原桌面已关闭" : targets).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("切换间隔", selection: $seconds) {
                    ForEach(DesktopRotation.choices, id: \.self) { value in
                        Text(DesktopRotation.intervalLabel(value)).tag(value)
                    }
                }.labelsHidden().frame(width: 122).accessibilityLabel("切换间隔")
                Toggle("随机顺序", isOn: $shuffled).toggleStyle(.checkbox)
            }.padding(20)
            Divider()
            HStack(spacing: 0) {
                choices.frame(maxWidth: .infinity)
                Divider()
                playlist.frame(maxWidth: .infinity)
            }
            Divider()
            HStack(spacing: 16) {
                if let problem {
                    Text(problem).foregroundStyle(.red)
                } else if !request.targets.isSubset(of: player.layout.ids) {
                    Text("目标桌面已关闭，请返回壁纸库重新选择。").foregroundStyle(.secondary)
                } else if !Set(chosen).isSubset(of: eligible) {
                    Text("请先移除不可用的项目。").foregroundStyle(.secondary)
                } else {
                    Text(request.replacing ? "保存会替换所选桌面的原轮播。" :
                         "至少选两张。列表中有当前壁纸时会从它继续播放。").foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用轮播") {
                    if player.startRotation(chosen, seconds: seconds, shuffled: shuffled, on: request.targets) {
                        dismiss()
                    } else {
                        refresh()
                        problem = "桌面或文件已变化，请检查选择。"
                    }
                }.keyboardShortcut(.defaultAction).disabled(!ready)
            }.padding(20)
        }
        .frame(width: 758, height: 502)
        .onReceive(player.$library) { items in
            eligible = Set(items.filter { player.canRotate($0) }.map(\.folder))
        }
        .wallpaperChange(of: chosen) { _ in problem = nil }
    }

    private func refresh() {
        eligible = Set(player.library.filter { player.canRotate($0) }.map(\.folder))
    }

    private var choices: some View {
        let matches = items
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("搜索本地壁纸", text: $query, prompt: Text("搜索本地壁纸")).textFieldStyle(.roundedBorder)
                Toggle(isOn: $favoritesOnly) { Label("本机收藏", systemImage: favoritesOnly ? "heart.fill" : "heart") }
                    .toggleStyle(.button).labelStyle(.iconOnly).help("只显示本机收藏")
            }
            if matches.isEmpty {
                WallpaperEmptyState("没有匹配的壁纸", systemImage: "photo.on.rectangle.angled",
                    description: Text("请检查搜索、收藏或壁纸库筛选。轮播支持本地视频和能够播放的场景。"))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(matches, id: \.folder) { item in
                            let included = chosen.contains(item.folder)
                            Button {
                                if included { chosen.removeAll { $0 == item.folder } }
                                else { chosen.append(item.folder) }
                            } label: {
                                HStack(spacing: 9) {
                                    WallpaperThumbnail(item: item).frame(width: 62, height: 35)
                                    Text(item.title).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Image(systemName: included ? "checkmark.circle.fill" : "plus.circle")
                                        .font(.title3).foregroundStyle(included ? Color.accentColor : .secondary)
                                }
                                .padding(5).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityValue(included ? "已加入" : "未加入")
                        }
                    }
                }
            }
            HStack {
                Text("可选视频和场景").foregroundStyle(.secondary)
                Spacer()
                Button("添加当前结果") {
                    let known = Set(chosen)
                    chosen += matches.map(\.folder).filter { !known.contains($0) }
                }.buttonStyle(.link).disabled(matches.allSatisfy { chosen.contains($0.folder) })
            }.font(.callout)
        }.padding(16)
    }

    private var playlist: some View {
        VStack(spacing: 10) {
            HStack {
                Text("播放列表 · \(chosen.count)").font(.headline)
                Spacer()
                Button("清空") { chosen.removeAll() }.buttonStyle(.link).disabled(chosen.isEmpty)
            }.padding(.horizontal, 16)
            if chosen.isEmpty {
                WallpaperEmptyState("还没添加壁纸", systemImage: "rectangle.stack.badge.plus",
                                       description: Text("从左侧点选要轮播的壁纸。"))
            } else {
                List {
                    ForEach(chosen, id: \.self) { folder in
                        if let index = chosen.firstIndex(of: folder) {
                            entry(folder, at: index)
                        }
                    }.onMove { offsets, destination in chosen.move(fromOffsets: offsets, toOffset: destination) }
                }.listStyle(.inset).scrollContentBackground(.hidden)
            }
            Text(shuffled ? "随机播放，避免连续显示同一张。" : "拖动或使用箭头调整播放顺序。")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).font(.callout).foregroundStyle(.secondary)
        }.padding(.vertical, 18).frame(maxHeight: .infinity)
    }

    private func entry(_ folder: String, at index: Int) -> some View {
        let item = player.library.first { $0.folder == folder }
        return HStack(spacing: 8) {
            Text(String(index + 1)).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 16)
            if let item, browser.filters.accepts(item), eligible.contains(folder) {
                WallpaperThumbnail(item: item).frame(width: 50, height: 29)
                Text(item.title).lineLimit(1).truncationMode(.middle)
            } else {
                Text(eligible.contains(folder) ? "已被筛选隐藏" : "文件或场景素材不可用").foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 3)
            Button { move(folder, by: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0).help("上移").accessibilityLabel("上移")
            Button { move(folder, by: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index + 1 == chosen.count).help("下移").accessibilityLabel("下移")
            Button { chosen.removeAll { $0 == folder } } label: { Image(systemName: "minus.circle") }
                .help("移出列表").accessibilityLabel("移出列表")
        }.buttonStyle(.borderless).padding(.vertical, 4)
    }

    private func move(_ folder: String, by offset: Int) {
        guard let from = chosen.firstIndex(of: folder), chosen.indices.contains(from + offset) else { return }
        chosen.swapAt(from, from + offset)
    }
}
