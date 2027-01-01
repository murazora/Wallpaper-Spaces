import Cocoa

/// The template retains the valley silhouette at menu-bar sizes.
/// All open areas are transparent so AppKit can tint it for each background.
enum StatusArtwork {
    static func image() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            defer { c.restoreGState() }
            c.setFillColor(CGColor(gray: 0, alpha: 1))
            c.setStrokeColor(CGColor(gray: 0, alpha: 1))

            let frame = CGPath(roundedRect: CGRect(x: 1.25, y: 2.75, width: 15.5, height: 12.5),
                               cornerWidth: 2.75, cornerHeight: 2.75, transform: nil)
            c.addPath(frame)
            c.setLineWidth(1.5)
            c.strokePath()
            c.addPath(frame)
            c.clip()

            c.move(to: CGPoint(x: 0, y: 6.05))
            c.addCurve(to: CGPoint(x: 8.15, y: 9.95), control1: CGPoint(x: 3.25, y: 6.05),
                       control2: CGPoint(x: 5.5, y: 9.4))
            c.addCurve(to: CGPoint(x: 2.45, y: 16), control1: CGPoint(x: 5.36, y: 11.62),
                       control2: CGPoint(x: 3.33, y: 12.82))
            c.addLine(to: CGPoint(x: 0, y: 16))
            c.closePath()

            c.move(to: CGPoint(x: 4.2, y: 16))
            c.addCurve(to: CGPoint(x: 9.82, y: 10.65), control1: CGPoint(x: 5.3, y: 12.98),
                       control2: CGPoint(x: 7.7, y: 11.95))
            c.addCurve(to: CGPoint(x: 18, y: 6.2), control1: CGPoint(x: 12.29, y: 9.13),
                       control2: CGPoint(x: 14.58, y: 6.2))
            c.addLine(to: CGPoint(x: 18, y: 16))
            c.closePath()
            c.fillPath()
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
    @objc func pauseTemporarily(_ sender: NSMenuItem) {
        if let duration = PauseDuration(rawValue: sender.tag) { wallpaperViewModel.pause(for: duration) }
    }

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
        let label = model.resumeLabel.map { "暂停至 " + $0 } ?? "暂停一段时间"
        let timer = menu.addItem(withTitle: label, action: nil, keyEquivalent: "")
        let durations = NSMenu()
        timer.submenu = durations
        for duration in PauseDuration.allCases {
            let item = durations.addItem(withTitle: duration.title, action: #selector(pauseTemporarily(_:)), keyEquivalent: "")
            item.tag = duration.rawValue
            item.target = self
        }
        if model.resumeAt != nil {
            durations.addItem(.separator())
            durations.addItem(withTitle: "保持暂停，不自动恢复", action: #selector(pause), keyEquivalent: "").target = self
        }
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
