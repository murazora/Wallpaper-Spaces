//
//  Menu.swift
//  Open Wallpaper Engine
//
//  Created by Haren on 2023/8/8.
//

import Cocoa

extension AppDelegate {
    @objc func searchWallpapers() {
        if mainWindowController.window?.isVisible != true { openMainWindow() }
        NotificationCenter.default.post(name: .focusWallpaperSearch, object: nil)
    }

    func setMainMenu() {
        // 主菜单
        let appMenu = NSMenuItem()
        appMenu.submenu = NSMenu(title: "Wallpaper Spaces")
        appMenu.submenu?.items = [
            // 在此处添加子菜单项
            .init(title: "关于 Wallpaper Spaces", action: #selector(self.showAboutUs), keyEquivalent: ""),
            .separator(),
            .init(title: String(localized: "Settings..."), action: #selector(openSettingsWindow), keyEquivalent: ","),
            .separator(),
            .init(title: String(localized: "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
            .separator(),
            .init(title: String(localized: "Hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            {
                let item = NSMenuItem(title: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
                item.keyEquivalentModifierMask = [.command, .option]
                return item
            }()
        ]
        
        // 导入子菜单
        let importMenu = NSMenuItem(title: String(localized: "Import"), action: nil, keyEquivalent: "")
        importMenu.submenu = NSMenu()
        importMenu.submenu?.items = [
            .init(title: "导入视频或壁纸文件夹…", action: #selector(openImportFromFolderPanel), keyEquivalent: "i"),

        ]
        
        // 文件菜单
        let fileMenu = NSMenuItem()
        fileMenu.submenu = NSMenu(title: String(localized: "File"))
        fileMenu.submenu?.items = [
            // 在此处添加子菜单项
            importMenu,
            .separator(),
            .init(title: String(localized: "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        ]
        
        // Edit Menu
        let editMenu = NSMenuItem()
        editMenu.submenu = NSMenu(title: String(localized: "Edit"))
        editMenu.submenu?.items = [
            .init(title: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z"),
            .init(title: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "Z"),
            .separator(),
            .init(title: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"),
            .init(title: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            .init(title: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            .init(title: String(localized: "Delete All"), action: #selector(NSText.delete(_:)), keyEquivalent: String(NSBackspaceCharacter)),
            .separator(),
            .init(title: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"),
            .separator(),
            .init(title: "查找壁纸…", action: #selector(searchWallpapers), keyEquivalent: "f")
        ]
        
        // 查看菜单
        let viewMenu = NSMenuItem()
        viewMenu.submenu = NSMenu(title: String(localized: "View"))
        viewMenu.submenu?.delegate = self
        viewMenu.submenu?.items = [
            {
                let item = NSMenuItem(title: String(localized: "Show Filter Results"), action: #selector(self.toggleFilter), keyEquivalent: "s")
                item.keyEquivalentModifierMask = [.command, .control]
                return item
            }(),
            .separator(),
            {
                let item = NSMenuItem(title: String(localized: "Enter Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
                item.keyEquivalentModifierMask = [.command, .control]
                return item
            }()
        ]
        
        if wallpaperViewModel.menuBarSync.available {
            viewMenu.submenu?.insertItem(withTitle: "菜单栏选中颜色跟随壁纸",
                                         action: #selector(matchMenuBarSelection), keyEquivalent: "", at: 0)
        }

        // 窗口菜单
        let windowMenu = NSMenuItem()
        windowMenu.submenu = NSMenu(title: String(localized: "Window"))
        windowMenu.submenu?.items = [
            {
                let item = NSMenuItem(title: String(localized: "Wallpaper Explorer"), action: #selector(openMainWindow), keyEquivalent: "1")
                item.keyEquivalentModifierMask = [.command, .shift]
                return item
            }()
        ]
        
        // Main Menu
        let mainMenu = NSMenu()
        mainMenu.items = [
            appMenu,
            fileMenu,
            editMenu,
            viewMenu,
            windowMenu
        ]
        
        NSApplication.shared.mainMenu = mainMenu
    }
    
}

extension NSMenuItem {
    public convenience init(title: String, systemImage: String, action: Selector?, keyEquivalent: String) {
        self.init(title: title, action: action, keyEquivalent: keyEquivalent)
        self.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
        
    }
}
