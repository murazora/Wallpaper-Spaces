import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var viewModel: GlobalSettingsViewModel

    var body: some View {
        Group {
            switch viewModel.selection {
            case 1: GeneralPage(viewModel: viewModel)
            case 2 where AppDelegate.shared.wallpaperViewModel.support.lockScreen:
                LockScreenPage(player:AppDelegate.shared.wallpaperViewModel,
                                   mirror:AppDelegate.shared.wallpaperViewModel.lockScreen)
            case 3: StoragePage()
            case 4: AboutUsView()
            default: PerformancePage(viewModel: viewModel)
            }
        }.frame(minWidth: 490, idealWidth: 540, minHeight: 420, idealHeight: 510)
    }
}

extension AppDelegate: NSToolbarDelegate {
    private static let pages: [(NSToolbarItem.Identifier, String, String)] = [
        (.init("performance"), "播放", "play.circle"),
        (.init("general"), "通用", "gearshape"),
        (.init("lock"), "锁屏", "lock.rectangle"),
        (.init("storage"), "存储", "internaldrive"),
        (.init("about"), "关于", "info.circle")
    ]

    // Keep tag numbers stable when the lock page isn't available.
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Self.pages.map(\.0).filter { $0 != Self.pages[2].0 || wallpaperViewModel.support.lockScreen }
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard toolbarDefaultItemIdentifiers(toolbar).contains(identifier),
              let page = Self.pages.first(where: { $0.0 == identifier }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = page.1
        item.image = NSImage(systemSymbolName: page.2, accessibilityDescription: page.1)
        item.target = self
        item.action = #selector(switchSettingsTab(_:))
        return item
    }

    @objc private func switchSettingsTab(_ sender: NSToolbarItem) {
        guard let index = Self.pages.firstIndex(where: { $0.0 == sender.itemIdentifier }) else { return }
        globalSettingsViewModel.selection = index
        settingsWindow.toolbar?.selectedItemIdentifier = sender.itemIdentifier
    }

    @objc func showAboutUs() {
        globalSettingsViewModel.selection = 4
        settingsWindow.toolbar?.selectedItemIdentifier = Self.pages[4].0
        openSettingsWindow()
    }

    @objc func showLockSettings() {
        guard wallpaperViewModel.support.lockScreen else { return }
        globalSettingsViewModel.selection = 2
        settingsWindow.toolbar?.selectedItemIdentifier = Self.pages[2].0
        openSettingsWindow()
    }
}

private struct LockScreenPage: View {
    @ObservedObject var player: WallpaperViewModel
    @ObservedObject var mirror: LockScreenMirror
    @State private var confirmOff = false

    private func follows(_ space: DesktopSpace) -> Bool {
        mirror.selected.contains { $0.space == space.id }
    }

    private func state(_ space: DesktopSpace) -> String {
        guard let item = player.wallpaper(for:space) else { return "系统壁纸" }
        guard mirror.readable else { return "状态未知" }
        guard mirror.enabled && follows(space) else { return "尚未启用" }
        return item.isWeb || item.isScene ? "跟随 · 静帧" : "跟随 · 静音视频"
    }

    var body: some View {
        Form {
            Section {
                ForEach(player.layout.spaces) { space in
                    HStack {
                        Image(systemName:space.isCurrent ? "desktopcomputer" : "rectangle")
                        Text(space.name)
                        if space.isCurrent { Text("当前").font(.caption).foregroundStyle(Color.accentColor) }
                        Spacer()
                        Text(state(space)).foregroundStyle(.secondary)
                    }
                }
                if !mirror.readable {
                    Text("无法读取系统墙纸选择，已保留现有墙纸。").foregroundStyle(.secondary)
                } else if !mirror.selected.isEmpty && !mirror.message.isEmpty {
                    Text(mirror.message).font(.callout).foregroundStyle(.secondary)
                }
            } header: {
                Label("锁屏跟随桌面", systemImage:"lock.rectangle")
            } footer: {
                Text("已登录后锁定 Mac 时，视频静音循环，场景和网页只显示静帧。登录前的开机画面、屏幕保护程序和锁屏时间保持不变。")
            }
            Section {
                Text("切到要启用的桌面，在系统「墙纸」中关闭「在所有空间中显示」，然后选择 Wallpaper Spaces。每个需要跟随的桌面只需设置一次。")
                    .fixedSize(horizontal:false, vertical:true)
                HStack {
                    Button("打开系统墙纸设置…") {
                        player.setLockScreen(true)
                        if let url = URL(string:"x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Spacer()
                    Button("刷新") { player.synchronize() }
                    if !mirror.selected.isEmpty && mirror.enabled {
                        Button("关闭跟随…") { confirmOff = true }
                    }
                }
            } header: {
                Label("系统墙纸扩展", systemImage:"macwindow")
            } footer: {
                Text("选中的壁纸会在解锁前可见。切换到未分配的桌面会停止共享。恢复系统壁纸后，再次使用需在系统设置中重选。")
            }
        }
        .formStyle(.grouped)
        .onAppear { player.synchronize() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            player.synchronize()
        }
        .alert("关闭所有桌面的锁屏跟随？",isPresented:$confirmOff) {
            Button("取消",role:.cancel) {}
            Button("关闭跟随") { player.setLockScreen(false) }
        } message: {
            Text("已分配的桌面仍会播放。可恢复的系统底图会按菜单栏设置还原或切换到静帧。")
        }
    }
}
