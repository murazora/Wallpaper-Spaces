import SwiftUI

struct ExplorerBottomBar: View {
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var player: WallpaperViewModel
    @EnvironmentObject private var drag: WallpaperDrag
    var body: some View {
        HStack(spacing: 12) {
            Button { AppDelegate.shared.openSettingsWindow() } label: { Image(systemName: "gearshape") }
                .buttonStyle(.plain).help("设置")
            if viewModel.isImporting {
                ProgressView().controlSize(.small)
                Text("正在导入…")
            } else if player.undoManager.canUndo {
                Button { player.undoManager.undo() } label: {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                }.help("撤销\(player.undoManager.undoActionName)（⌘Z）")
            }
            Spacer()
            ViewThatFits(in: .horizontal) {
                if drag.candidate != nil {
                    Label("松开应用 · Esc 取消", systemImage: "cursorarrow.motionlines")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text("拖到桌面或右侧预览即可应用")
                }
                EmptyView()
            }
            Spacer()
            Image(systemName: "square.grid.3x3")
            Slider(value: $viewModel.explorerIconSize, in: 128...272)
                .frame(width: 112).controlSize(.small).accessibilityLabel("缩略图大小")
            Image(systemName: "square.grid.2x2")
        }
        .font(.callout).foregroundStyle(.secondary)
        .padding(.horizontal, 23).padding(.vertical, 14)
    }
}
