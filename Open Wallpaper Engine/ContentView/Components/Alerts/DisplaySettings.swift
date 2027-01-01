import SwiftUI

struct DisplaySettings: View {
    @ObservedObject var player: WallpaperViewModel
    let candidate: String?
    let batch: [String]?
    @State private var profiles: ProfileEditor.Request?
    @State private var showingSchedule = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Text("桌面").font(.headline)
                Spacer()
                Button {
                    showingSchedule = true
                } label: {
                    if player.scheduleIssues.isEmpty {
                        Text("定时")
                    } else {
                        Label("定时", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    }
                }.help("按时间切换壁纸或桌面方案").accessibilityLabel("定时切换")
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Button("方案") {
                    profiles = ProfileEditor.Request(targets:player.targets)
                }.help("保存和切换桌面方案").accessibilityLabel("桌面方案")
                Button {
                    player.editRotation(player.targets, choosing: batch)
                } label: {
                    Text("轮播")
                }.disabled(player.targets.isEmpty || (batch?.count ?? 2) < 2)
                    .help("为勾选的桌面设置轮播（⇧⌘L）")
                    .accessibilityLabel("设置轮播")
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("当前") { player.targets = player.layout.current }.disabled(player.layout.current.isEmpty)
                Button(player.targets == player.layout.ids ? "取消全选" : "全选") {
                    player.targets = player.targets == player.layout.ids ? [] : player.layout.ids
                }.disabled(player.layout.spaces.isEmpty)
            }.buttonStyle(.link)
            if player.layout.spaces.isEmpty {
                Text("暂时未能读取桌面列表。请返回普通桌面，点击刷新。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(player.layout.spaces) { space in
                            DesktopRow(space: space, player: player)
                        }
                    }
                }
            }
            if player.showTerminal && batch == nil {
                KaliTerminalRow(player: player, terminal: player.terminal)
            }
        }
        .sheet(item:$profiles) { request in ProfileEditor(request:request, player:player) }
        .sheet(isPresented: $showingSchedule) { ScheduleEditor(player: player, candidate: candidate) }
    }
}

private struct DesktopRow: View {
    let space: DesktopSpace
    @EnvironmentObject private var drag: WallpaperDrag
    @State private var targeted = false
    @ObservedObject var player: WallpaperViewModel

    var body: some View {
        let hovered = targeted && drag.candidate != nil
        let done = drag.completed == space.id && player.assignments.folders[space.id] != nil
            && !player.failures.contains(space.id)
        let thumbnail = hovered ? drag.candidate : player.wallpaper(for: space)
        HStack(spacing: 9) {
            Toggle(isOn: Binding(
                get: { player.targets.contains(space.id) },
                set: { checked in
                    if checked { player.targets.insert(space.id) }
                    else { player.targets.remove(space.id) }
                }
            )) {
                HStack(spacing: 10) {
                    Group {
                        if let wallpaper = thumbnail {
                            WallpaperThumbnail(item: wallpaper)
                        } else {
                            RoundedRectangle(cornerRadius: 7).fill(.quaternary)
                                .overlay { Image(systemName: "desktopcomputer").foregroundStyle(.secondary) }
                        }
                    }
                    .frame(width: 64, height: 37)
                    .overlay(alignment: .bottomTrailing) {
                        if done {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .green)
                                .font(.system(size: 17, weight: .semibold))
                                .background(.white, in: Circle())
                                .offset(x: 3, y: 3)
                                .transition(.scale.combined(with: .opacity))
                                .accessibilityLabel("已应用")
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(space.name).fontWeight(.medium)
                            if space.isCurrent {
                                Text("当前").font(.caption).foregroundStyle(Color.accentColor)
                            }
                            if let list = player.assignments.rotations[space.id] {
                                Image(systemName: list.shuffled ? "shuffle" : "repeat")
                                    .font(.caption).help(DesktopRotation.intervalLabel(list.seconds))
                            }
                            if let wallpaper = player.wallpaper(for: space), !wallpaper.isWeb {
                                let playback = player.playback(for: space.id)
                                if playback.paused || playback.muted {
                                    Image(systemName: playback.paused ? "pause.fill" : "speaker.slash.fill")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text(hovered ? "松开以应用" : player.label(for: space)).font(.caption)
                            .foregroundStyle(hovered ? Color.accentColor : Color.secondary)
                            .lineLimit(1).truncationMode(.middle).help(player.label(for: space))
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .toggleStyle(.checkbox)
            .accessibilityLabel(space.name)
            if hovered {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.title3)
                    .frame(width: 22, height: 22)
                    .transition(.scale.combined(with: .opacity))
            } else if player.assignments.folders[space.id] != nil {
                if player.assignments.rotations[space.id] != nil {
                    Button { player.advance([space.id]) } label: {
                        Image(systemName: "forward.end.fill").frame(width: 18, height: 22)
                    }.buttonStyle(.borderless).help("下一张").accessibilityLabel("\(space.name)下一张")
                } else {
                    Button { player.restore([space.id]) } label: {
                        Image(systemName: "arrow.uturn.backward").frame(width: 18, height: 22)
                    }.buttonStyle(.borderless).help("恢复系统壁纸").accessibilityLabel("将\(space.name)恢复为系统壁纸")
                }
                Menu {
                    DesktopCommands(space: space, player: player)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 22, height: 22)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("\(space.name)选项").help("播放、轮播与恢复系统壁纸")
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 7)
        .contentShape(Rectangle())
        .background {
            let tone: Color = done ? .green : .accentColor
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tone.opacity(hovered || done ? 0.13 : drag.candidate != nil ? 0.04 : 0))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(tone.opacity(hovered ? 0.95 : 0), lineWidth: 2)
                }
        }
        .animation(.easeInOut(duration: 0.16), value: hovered)
        .animation(.easeInOut(duration: 0.18), value: done)
        .wallpaperChange(of: drag.candidate?.folder) { folder in if folder == nil { targeted = false } }
        .contextMenu { DesktopCommands(space: space, player: player) }
        .dropDestination(for: WallpaperTicket.self) { tickets, _ in
            drag.receive(tickets, target: .desktop(space.id), player: player)
        } isTargeted: { targeted = $0 }
    }
}

private struct DesktopCommands: View {
    let space: DesktopSpace
    @ObservedObject var player: WallpaperViewModel

    var body: some View {
        let id = space.id
        let playback = player.playback(for: id)
        if let list = player.assignments.rotations[id] {
            Text("\(list.folders.count) 张 · " + DesktopRotation.intervalLabel(list.seconds))
            Button("上一张") { player.advance([id], backwards: true) }
            Button("下一张") { player.advance([id]) }
            Button("编辑轮播…") { player.editRotation([id]) }
            Button("停止轮播并保留当前壁纸") { player.stopRotation([id]) }
        } else {
            Button("设置轮播…") { player.editRotation([id]) }
        }
        if let wallpaper = player.wallpaper(for: space), !wallpaper.isWeb {
            Divider()
            Toggle("单独暂停", isOn: Binding(
                get: { playback.paused }, set: { value in player.configure(id) { $0.paused = value } }))
            Toggle("单独静音", isOn: Binding(
                get: { playback.muted }, set: { value in player.configure(id) { $0.muted = value } }))
            if !wallpaper.isScene {
                Menu("画面缩放") {
                    Picker("缩放", selection: Binding(get: { playback.framing }, set: { value in
                        player.configure(id) { $0.framing = value }
                    })) {
                        ForEach(VideoFraming.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.inline)
                }
            }
        }
        if player.assignments.folders[id] != nil {
            Divider()
            Button("恢复系统壁纸") { player.restore([id]) }
        }
    }
}
