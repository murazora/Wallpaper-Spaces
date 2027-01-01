import SwiftUI
import ServiceManagement

struct GeneralPage: View {
    @ObservedObject var viewModel: GlobalSettingsViewModel

    var body: some View {
        Form {
            Section {
                Toggle("登录时在后台启动", isOn: Binding(get: { viewModel.autoStart }, set: viewModel.changeLoginItem))
                if let error = viewModel.loginError { Text(error).foregroundStyle(.secondary) }
                if viewModel.needsApproval || viewModel.loginError != nil {
                    Button("在系统设置中查看登录项") { SMAppService.openSystemSettingsLoginItems() }
                }
                Picker("外观", selection: $viewModel.settings.appearance) {
                    Text("跟随系统").tag(GSAppearance.followSystem)
                    Text("浅色").tag(GSAppearance.light)
                    Text("深色").tag(GSAppearance.dark)
                }
            } header: {
                Label("应用", systemImage: "macwindow")
            }
            if AppDelegate.shared.wallpaperViewModel.support.systemPictures {
                MenuBarMatchSettings(sync: AppDelegate.shared.wallpaperViewModel.menuBarSync)
            }
            TerminalSettings(player: AppDelegate.shared.wallpaperViewModel)
            Section {
                LabeledContent("全选当前搜索结果", value: "⌘A")
                LabeledContent("预览所选本地壁纸", value: "⌘Y")
                LabeledContent("设置所选桌面轮播", value: "⇧⌘L")
                LabeledContent("定时切换壁纸或方案", value: "⇧⌘T")
                LabeledContent("撤销上一次桌面操作", value: "⌘Z")
                LabeledContent("应用到所选桌面", value: "⌘↩")
            } header: {
                Label("壁纸库快捷键", systemImage: "keyboard")
            } footer: {
                Text("菜单栏图标被隐藏时，右键点按程序坞里的 Wallpaper Spaces 也能控制壁纸。")
            }
        }
        .formStyle(.grouped)
        .onAppear { viewModel.refreshLoginItem() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.refreshLoginItem()
        }
    }
}

private struct TerminalSettings: View {
    @ObservedObject var player: WallpaperViewModel
    var body: some View {
        if player.terminalInstalled {
            Section {
                Toggle("在桌面列表和右键菜单中显示终端", isOn: $player.terminalEnabled)
            } header: {
                Label("Kali Live 终端", systemImage: "terminal")
            } footer: {
                Text("仅在手动指定时发送背景。隐藏入口不影响已设置的终端壁纸。")
            }
        }
    }
}

private struct MenuBarMatchSettings: View {
    @ObservedObject var sync: MenuBarSync
    var body: some View {
        Section {
            Toggle("菜单栏选中颜色跟随壁纸", isOn: Binding(
                get: { sync.enabled },
                set: { AppDelegate.shared.wallpaperViewModel.setMenuBarSync($0) }
            )).disabled(!sync.available)
            if !sync.message.isEmpty {
                Text(sync.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Label("菜单栏", systemImage: "menubar.rectangle")
        } footer: {
            Text("仅在播放动态壁纸的桌面使用视频静帧或预览图取色。关闭或退出时尝试还原底图，系统动态或航拍壁纸可能需要重选。若视频被遮住，请在系统设置中关闭“显示菜单栏背景”。")
        }
    }
}
