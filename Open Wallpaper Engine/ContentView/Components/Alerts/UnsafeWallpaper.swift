import SwiftUI

struct UnsafeWallpaper: View {
    let request: WallpaperViewModel.WebRequest
    @ObservedObject var player: WallpaperViewModel
    @State private var remember = false
    @State private var remaining = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("允许此网页作为壁纸运行吗？", systemImage: "exclamationmark.triangle").font(.title2.bold())
            Text(request.wallpaper.title).bold()
            Text("网页壁纸可以执行 JavaScript 并访问网络。请只打开来源可信的项目。")
            Text(request.wallpaper.media?.path ?? "").font(.caption).foregroundStyle(.secondary)
            Toggle("下次也允许此项目运行", isOn: $remember)
            HStack {
                Spacer()
                Button("取消") { player.pendingWeb = nil }.keyboardShortcut(.cancelAction)
                Button(remaining == 0 ? "允许并应用" : "允许并应用（\(remaining)）") {
                    player.approve(request, remember: remember)
                }.disabled(remaining > 0)
            }
        }.padding(24).frame(width: 448)
        .task {
            while remaining > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                remaining -= 1
            }
        }
    }
}
