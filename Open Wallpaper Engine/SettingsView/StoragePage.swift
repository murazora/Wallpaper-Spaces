import SwiftUI
import class SpacesRenderer.SceneSurface

struct StoragePage: View {
    @State private var stats: LibraryStorage?
    @State private var revision = 0
    @State private var confirm = false
    @State private var message: String?
    @State private var clearing = false
    private var library: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    private func text(_ value: Int64?) -> String {
        guard let value else { return "正在统计…" }
        return value == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
    var body: some View {
        Form {
            Section {
                HStack(spacing: 13) {
                    Image(systemName: "internaldrive").font(.title).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(text(stats?.total)).font(.title2.weight(.semibold)).monospacedDigit()
                        Text(stats.map { "本机有 \($0.count) 个壁纸项目" } ?? "读取壁纸库").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("刷新") { revision += 1 }.disabled(stats == nil || clearing)
                }
                LabeledContent("本地壁纸", value: text(stats?.projects))
                LabeledContent("场景共用素材", value: text(stats?.sharedAssets))
                LabeledContent("菜单栏底图与还原记录", value: text(stats?.posters))
                LabeledContent("工坊缩略图缓存", value: text(stats?.artwork))
            } header: {
                Label("本机用量", systemImage: "chart.pie")
            } footer: {
                Text("按文件大小统计，实际磁盘占用可能不同。菜单栏底图和场景素材会保留。")
            }
            Section {
                Button("在访达中打开壁纸库") { NSWorkspace.shared.open(library) }
                Button("清理工坊缩略图缓存…") { confirm = true }
                    .disabled((stats?.artwork ?? 0) == 0 || clearing)
                if let message { Text(message).foregroundStyle(.secondary) }
            } footer: {
                Text("清理后下次浏览时会重新加载缩略图。已下载的壁纸和 Steam 登录均不会改变。")
            }
        }
        .formStyle(.grouped)
        .task(id: revision) {
            stats = nil
            let directory = library
            let assets = SceneSurface.assets
            let posters = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("MenuBarPictures")
            let worker = Task.detached(priority: .utility) {
                LibraryStorage.read(library: directory, sceneAssets: assets, cache: WorkshopItem.cache, posters: posters)
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            if !Task.isCancelled { stats = result }
        }
        .confirmationDialog("清理 \(text(stats?.artwork)) 的工坊缩略图缓存？", isPresented: $confirm, titleVisibility: .visible) {
            Button("清理缓存", role: .destructive) {
                clearing = true
                Task {
                    do {
                        try await Task.detached(priority: .utility) { try LibraryStorage.clearArtwork(in: WorkshopItem.cache) }.value
                        NotificationCenter.default.post(name: .workshopArtworkCleared, object: nil)
                        message = "已清理缩略图。"
                    } catch { message = "部分缩略图未能清理，请稍后重试。" }
                    clearing = false
                    revision += 1
                }
            }
        }
    }
}

extension Notification.Name {
    static let workshopArtworkCleared = Notification.Name("WallpaperSpaces.WorkshopArtworkCleared")
}
