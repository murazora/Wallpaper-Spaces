import SwiftUI

struct WallpaperPreview: View {
    @ObservedObject var viewModel: ContentViewModel
    @EnvironmentObject private var drag: WallpaperDrag
    @EnvironmentObject private var workshop: WorkshopModel
    @State private var targeted = false
    @ObservedObject var player: WallpaperViewModel

    private var current: DesktopSpace? {
        let display = AppDelegate.shared.mainWindowController?.window?.screen?.wallpaperDisplayID
        if let display { return WallpaperDropTarget.display(display).resolve(in: player.layout) }
        return player.layout.current.count == 1 ? player.layout.spaces.first(where: { $0.isCurrent }) : nil
    }

    private func applyLabel(_ remote: WorkshopItem?, needsDownload: Bool) -> String {
        if workshop.showing && remote == nil { return "请选择壁纸" }
        if let remote, !remote.supported { return "暂不支持此类型" }
        if player.targets.isEmpty { return "请先勾选桌面" }
        let prefix = remote != nil && needsDownload ? (workshop.busy ? "排队下载并" : "下载并") : ""
        return prefix + "应用到 \(player.targets.count) 个桌面"
    }

    var body: some View {
        GeometryReader { geometry in
            inspector(compact: player.showTerminal && geometry.size.height < 650)
        }
    }

    private func inspector(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 9 : 15) {
            let remote = workshop.candidate
            let local = remote.flatMap { workshop.local($0, player) }
            if let item = drag.candidate ?? local ?? remote?.proxy ?? (workshop.showing ? nil : player.selected) {
                WallpaperThumbnail(item: item)
                    .id(remote.map { workshop.receivedPreviews.contains($0.id) } ?? false)
                    .frame(maxHeight: 170)
                    .overlay {
                        if drag.candidate != nil, let current {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11)
                                    .fill(Color.black.opacity(targeted ? 0.18 : 0.36))
                                    .overlay(RoundedRectangle(cornerRadius: 11)
                                        .strokeBorder(Color.accentColor.opacity(targeted ? 1 : 0), lineWidth: 3))
                                Label((targeted ? "松开以应用到" : "拖到这里应用到") + current.name,
                                      systemImage: targeted ? "arrow.down.circle.fill" : "desktopcomputer")
                                    .font(.headline).padding(.horizontal, 14).padding(.vertical, 9)
                                    .dropLabelBackground()
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .contentShape(Rectangle())
                    .animation(.easeOut(duration: 0.15), value: targeted)
                    .wallpaperChange(of: drag.candidate?.folder) { folder in if folder == nil { targeted = false } }
                    .dropDestination(for: WallpaperTicket.self) { tickets, _ in
                        guard let current else { return false }
                        return drag.receive(tickets, target: .desktop(current.id), player: player)
                    } isTargeted: { targeted = $0 }
                HStack {
                    Text(item.title).font(.headline).lineLimit(1).truncationMode(.middle).help(item.title)
                    Spacer()
                    if let remote {
                        Link(destination: remote.url) { Image(systemName: "arrow.up.right.square") }
                            .help("在 Steam 中查看")
                    } else if drag.candidate == nil && !viewModel.selection.active {
                        let favorite = player.activity.favorites.contains(item.folder)
                        Button { player.toggleFavorite(item.folder) } label: {
                            Image(systemName: favorite ? "heart.fill" : "heart")
                                .foregroundStyle(favorite ? Color.pink : Color.primary)
                        }.buttonStyle(.plain)
                            .keyboardShortcut("d", modifiers: .command)
                            .help(favorite ? "取消本机收藏（⌘D）" : "加入本机收藏（⌘D）")
                            .accessibilityLabel(favorite ? "取消本机收藏" : "加入本机收藏")
                        if !item.isWeb {
                            Button { workshop.presentLocal(item, player: player) } label: {
                                Image(systemName: "play.circle").font(.title3)
                            }.buttonStyle(.plain).help("静音预览（⌘Y）").accessibilityLabel("静音预览")
                                .keyboardShortcut("y", modifiers: .command)
                        }
                        Button { viewModel.editing = item } label: { Image(systemName: "pencil") }
                            .buttonStyle(.plain).help("编辑名称与标签")
                    }
                }
            }
            DisplaySettings(player: player, candidate: workshop.showing ? local?.folder :
                            (viewModel.selection.active ? nil : player.selectedFolder),
                            batch: viewModel.selectedFolders(player))
                .frame(maxHeight: .infinity)
            if viewModel.selection.active {
                VStack(alignment: .leading, spacing: 5) {
                    Label("正在多选", systemImage: "checkmark.circle").font(.headline)
                    Text("按住 ⇧ 连选。勾选目标桌面后，可用下方的「创建轮播」统一设置。")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
            } else {
                VStack(spacing: 9) {
                    Button {
                        if let remote { workshop.acquire(remote, targets: player.targets, player: player) }
                        else if let item = player.selected { player.apply(item, to: player.targets) }
                    } label: {
                        Text(applyLabel(remote, needsDownload: local == nil))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(player.targets.isEmpty || (workshop.showing ? remote?.supported != true || workshop.restoringLogin : player.selected == nil))
                    .keyboardShortcut(.return, modifiers: .command)
                    Button { player.restore(player.targets) } label: {
                        Text("将所选桌面恢复为系统壁纸").frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .disabled(!player.targets.contains { player.assignments.folders[$0] != nil })
                }
            }
            Divider()
            PlaybackBar(player: player)
        }.padding(.horizontal, 21).padding(.vertical, compact ? 11 : 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PlaybackBar: View {
    @ObservedObject var player: WallpaperViewModel

    var body: some View {
        HStack(spacing: 9) {
            Button {
                player.playRate = player.playRate == 0 ? player.lastRate : 0
            } label: { Image(systemName: player.playRate == 0 ? "play.fill" : "pause.fill").frame(width: 18) }
                .buttonStyle(.plain).help("暂停或继续视频、场景、轮播和定时切换")
                .accessibilityLabel(player.playRate == 0 ? "继续播放" : "暂停播放")
            Menu {
                if let time = player.resumeLabel {
                    Text("将在 \(time) 恢复播放")
                    Button("立即继续") { player.playRate = player.lastRate }
                    Button("保持暂停，不自动恢复") { player.playRate = 0 }
                    Divider()
                }
                ForEach(PauseDuration.allCases, id: \.rawValue) { duration in
                    Button("暂停 " + duration.title) { player.pause(for: duration) }
                }
            } label: {
                if let deadline = player.resumeAt {
                    Text(deadline, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
                        .font(.callout.monospacedDigit()).foregroundStyle(Color.accentColor)
                } else {
                    Image(systemName: "timer")
                }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(player.resumeLabel.map { $0 + " 自动恢复" } ?? "暂停一段时间")
                .accessibilityLabel("定时暂停")
            Menu {
                ForEach([0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { speed in
                    Button(String(format: "%g×", speed)) { player.playRate = Float(speed) }
                }
            } label: {
                Text(String(format: "%g×", player.playRate == 0 ? player.lastRate : player.playRate))
            }.frame(width: 68).help("视频播放速度")
            Spacer()
            Button {
                player.playVolume = player.playVolume == 0 ? player.lastVolume : 0
            } label: { Image(systemName: player.playVolume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 19) }
                .buttonStyle(.plain).help("静音或取消静音")
            Slider(value: $player.playVolume, in: 0...1).frame(minWidth: 68, maxWidth: 104).accessibilityLabel("视频音量")
        }
    }
}
