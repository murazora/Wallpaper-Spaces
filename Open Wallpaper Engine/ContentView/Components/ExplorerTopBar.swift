import SwiftUI

struct ExplorerTopBar: View {
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    @EnvironmentObject private var workshop: WorkshopModel
    @FocusState private var searching: Bool
    @State private var tips = false
    var body: some View {
        HStack(spacing: 9) {
            FilterButton(visible: $viewModel.isFilterReveal)
            Menu {
                Picker("名称", selection: $viewModel.sortingSequence) {
                    Text("名称升序").tag(WEWallpaperSortingSequence.increased)
                    Text("名称降序").tag(WEWallpaperSortingSequence.decreased)
                }
            } label: { Image(systemName: "arrow.up.arrow.down") }
            .menuIndicator(.hidden).fixedSize().help("按名称排序")
            .disabled(viewModel.section == .recent)
            Button { workshop.open() } label: {
                Label("创意工坊", systemImage: "square.grid.2x2.fill")
            }.help("浏览 Wallpaper Engine 创意工坊").keyboardShortcut("2")
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button { tips.toggle() } label: {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                }.buttonStyle(.plain).help("搜索语法和示例").accessibilityLabel("搜索语法和示例")
                    .popover(isPresented: $tips, arrowEdge: .bottom) {
                        LibrarySearchHelp(browser: viewModel, presented: $tips)
                    }
                TextField("搜索壁纸", text: $viewModel.query).textFieldStyle(.plain)
                    .focused($searching).accessibilityLabel("搜索本地壁纸").help("搜索标题、标签、文件夹或 Steam ID（⌘F）")
                if !viewModel.query.isEmpty {
                    Button { viewModel.query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).frame(minWidth: 85, idealWidth: 160, maxWidth: 177).frame(height: 29)
            .background(.quaternary.opacity(0.6), in: Capsule())
            Button { player.refreshLibrary() } label: { Image(systemName: "arrow.clockwise") }
                .keyboardShortcut("r").help("刷新壁纸库和桌面列表")
            Button { AppDelegate.shared.openImportFromFolderPanel() } label: {
                Label("导入", systemImage: "plus")
            }
            .disabled(viewModel.isImporting)
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onReceive(NotificationCenter.default.publisher(for: .focusWallpaperSearch)) { _ in searching = true }
    }
}

extension Notification.Name {
    static let focusWallpaperSearch = Notification.Name("WallpaperSpaces.FocusSearch")
}

struct LibraryNavigation: View {
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    let count: Int

    var body: some View {
        HStack(spacing: 9) {
            Picker("壁纸库分组", selection: $viewModel.section) {
                ForEach(LibrarySection.allCases) { section in
                    Text(section.rawValue).tag(section)
                }
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            LibraryGroupPicker(browser: viewModel, player: player)
            Spacer(minLength: 0)
            if viewModel.section == .recent && !player.activity.recent.isEmpty {
                Menu {
                    Button("清空最近使用记录") { player.clearRecents() }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuIndicator(.hidden).menuStyle(.borderlessButton)
                    .fixedSize().help("管理最近使用记录")
            }
            if viewModel.selection.active {
                Button("完成") { viewModel.selection.end() }
                    .keyboardShortcut(.cancelAction).buttonStyle(.borderedProminent)
            } else {
                Text("\(count) 张").font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                Button("多选") { viewModel.selection.begin() }.disabled(count == 0)
                    .help("也可以按住 ⌘ 点选多张壁纸，按住 ⇧ 连选")
            }
        }
        .padding(.horizontal, 22).padding(.bottom, 13)
    }
}
