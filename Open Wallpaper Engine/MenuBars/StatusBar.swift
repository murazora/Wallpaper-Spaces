import Cocoa

/// A monochrome version of the app mark. AppKit handles light/dark,
/// highlighting and accessibility contrast without a tinted background.
enum StatusArtwork {
    static func image() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            defer { c.restoreGState() }
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            c.setFillColor(CGColor(gray: 0, alpha: 1))
            c.setStrokeColor(CGColor(gray: 0, alpha: 1))
            c.setLineCap(.round)
            c.setLineWidth(1.45)
            let moon = CGRect(x: 5.2, y: 2.0, width: 10.8, height: 10.8)
            c.fillEllipse(in: moon)
            c.fillEllipse(in: CGRect(x: 1.3, y: 4, width: 2.7, height: 2.7))
            func wave(_ y: CGFloat) {
                c.move(to: .init(x: 1, y: y))
                c.addCurve(to: .init(x: 17, y: y - 0.6), control1: .init(x: 6, y: y - 2.2),
                           control2: .init(x: 10, y: y + 5.0))
                c.strokePath()
            }
            wave(9.7)
            wave(12.9)
            c.addEllipse(in: moon)
            c.clip()
            c.setBlendMode(.clear)
            wave(9.7)
            c.endTransparencyLayer()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Wallpaper Spaces"
        return icon
    }
}

extension AppDelegate: NSMenuDelegate {
    @objc func mute() { wallpaperViewModel.playVolume = 0 }
    @objc func unmute() { wallpaperViewModel.playVolume = wallpaperViewModel.lastVolume }
    @objc func pause() { wallpaperViewModel.playRate = 0 }
    @objc func resume() { wallpaperViewModel.playRate = wallpaperViewModel.lastRate }

    @objc func matchMenuBarSelection() {
        wallpaperViewModel.setMenuBarSync(!wallpaperViewModel.menuBarSync.enabled)
    }

    func setStatusMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = StatusArtwork.image()
        statusItem.button?.toolTip = "Wallpaper Spaces"
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === statusItem?.menu {
            populate(menu)
        } else if let item = menu.items.first(where: { $0.action == #selector(matchMenuBarSelection) }) {
            item.state = wallpaperViewModel.menuBarSync.enabled ? .on : .off
            item.target = self
        }
    }

    func populate(_ menu: NSMenu, forDock: Bool = false) {
        let model = wallpaperViewModel
        model.synchronize()
        menu.removeAllItems()
        menu.addItem(withTitle: "打开壁纸库…", action: #selector(openMainWindow), keyEquivalent: "o").target = self
        menu.addItem(.separator())
        for space in model.layout.spaces {
            let title = space.name + (space.isCurrent ? "（当前）" : "")
            let row = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let choices = NSMenu()
            row.submenu = choices
            func command(_ title: String, _ action: Selector) {
                let item = choices.addItem(withTitle: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = space.id
            }
            if let list = model.assignments.rotations[space.id] {
                choices.addItem(withTitle: "轮播 · \(list.folders.count) 张 · " + DesktopRotation.intervalLabel(list.seconds),
                                action: nil, keyEquivalent: "")
                command("下一张", #selector(nextInRotation(_:)))
                command("上一张", #selector(previousInRotation(_:)))
                command("停止轮播并保留当前壁纸", #selector(stopRotation(_:)))
            }
            if let project = model.wallpaper(for: space), !project.isWeb {
                let settings = model.playback(for: space.id)
                command(settings.paused ? "继续此桌面" : "暂停此桌面", #selector(pauseSpace(_:)))
                command(settings.muted ? "取消此桌面静音" : "此桌面静音", #selector(muteSpace(_:)))
                choices.addItem(.separator())
            }
            let reset = choices.addItem(withTitle: "恢复系统壁纸", action: #selector(chooseDesktop(_:)), keyEquivalent: "")
            reset.target = self
            reset.representedObject = [space.id]
            reset.state = model.assignments.folders[space.id] == nil ? .on : .off
            choices.addItem(.separator())
            for wallpaper in model.library where contentViewModel.filters.ratings.contains(wallpaper.rating) {
                let item = choices.addItem(withTitle: wallpaper.title, action: #selector(chooseDesktop(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = [space.id, wallpaper.folder]
                item.state = model.assignments.folders[space.id] == wallpaper.folder ? .on : .off
            }
        }
        if !model.profiles.isEmpty {
            let row = menu.addItem(withTitle:"桌面方案", action:nil, keyEquivalent:"")
            let choices = NSMenu()
            row.submenu = choices
            for profile in model.profiles {
                let available = profile.targets.isSubset(of:model.layout.ids)
                let item = choices.addItem(withTitle:profile.name + " · " + DesktopProfile.scope(profile.targets, in:model.layout),
                    action:available ? #selector(chooseProfile(_:)) : nil, keyEquivalent:"")
                item.target = self
                item.representedObject = profile.id.uuidString
            }
        }
        menu.addItem(.separator())
        if model.undoManager.canUndo {
            menu.addItem(withTitle: "撤销" + model.undoManager.undoActionName, action: #selector(undoWallpaperChange), keyEquivalent: "").target = self
        }
        let paused = model.playRate == 0
        let muted = model.playVolume == 0
        menu.addItem(withTitle: paused ? "继续播放" : "暂停播放", action: paused ? #selector(resume) : #selector(pause), keyEquivalent: "p").target = self
        menu.addItem(withTitle: muted ? "取消静音" : "静音", action: muted ? #selector(unmute) : #selector(mute), keyEquivalent: "m").target = self
        if model.menuBarSync.available {
            let match = menu.addItem(withTitle: "菜单栏选中颜色跟随壁纸",
                                     action: #selector(matchMenuBarSelection), keyEquivalent: "")
            match.target = self
            match.state = model.menuBarSync.enabled ? .on : .off
            match.toolTip = "临时用静帧作为系统底图。关闭或退出时还原原图。航拍或系统动态壁纸可能需要重选。"
        }
        if model.support.lockScreen {
            menu.addItem(withTitle: "锁屏跟随桌面…", action: #selector(showLockSettings), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "设置…", action: #selector(openSettingsWindow), keyEquivalent: ",").target = self
        if forDock { return }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Wallpaper Spaces", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func undoWallpaperChange() { wallpaperViewModel.undoManager.undo() }
    @MainActor @objc private func chooseProfile(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString:raw) else { return }
        if let issue = wallpaperViewModel.applyProfile(id) {
            openMainWindow()
            wallpaperViewModel.notice = issue
        }
    }
    @objc private func nextInRotation(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { wallpaperViewModel.advance([id]) }
    }
    @objc private func previousInRotation(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { wallpaperViewModel.advance([id], backwards: true) }
    }
    @objc private func stopRotation(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { wallpaperViewModel.stopRotation([id]) }
    }
    @objc private func pauseSpace(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { wallpaperViewModel.configure(id) { $0.paused.toggle() } }
    }
    @objc private func muteSpace(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { wallpaperViewModel.configure(id) { $0.muted.toggle() } }
    }

    @MainActor @objc private func chooseDesktop(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? [String], let space = choice.first else { return }
        if choice.count == 1 { wallpaperViewModel.restore([space]) }
        else if let wallpaper = wallpaperViewModel.library.first(where: { $0.folder == choice[1] }) {
            wallpaperViewModel.apply(wallpaper, to: [space])
        }
    }
}
