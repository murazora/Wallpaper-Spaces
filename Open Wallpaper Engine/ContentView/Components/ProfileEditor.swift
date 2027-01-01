import SwiftUI

struct ProfileEditor: View {
    struct Request: Identifiable {
        let id = UUID()
        let targets: Set<String>
    }

    let request: Request
    @ObservedObject var player: WallpaperViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var problem: String?
    @State private var deletion: DesktopProfile?
    @FocusState private var editing: Bool

    private var canSave: Bool {
        let cleaned = DesktopProfile.cleaned(name)
        return !request.targets.isEmpty && request.targets.isSubset(of:player.layout.ids)
            && !cleaned.isEmpty && cleaned.count <= 40
    }

    var body: some View {
        VStack(alignment:.leading, spacing:16) {
            HStack {
                Text("桌面方案").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            VStack(alignment:.leading, spacing:8) {
                Text("保存当前配置 · " + DesktopProfile.scope(request.targets, in:player.layout))
                    .font(.headline).lineLimit(2)
                HStack {
                    TextField("方案名称", text:$name, prompt: Text("例如，日常工作"))
                        .textFieldStyle(.roundedBorder).focused($editing)
                        .onSubmit { if canSave { save() } }
                        .wallpaperChange(of: name) { value in
                            problem = value.count > 40 ? "名称最多 40 个字。" : nil
                        }
                    Button("保存方案", action:save).disabled(!canSave)
                }
                Text(request.targets.isEmpty ? "请先在壁纸库勾选桌面。下方可以直接切换已有方案。" :
                    "记录勾选桌面的壁纸、轮播、暂停、静音和缩放。切换时只更改方案中的桌面。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
            }
            Divider()
            if player.profiles.isEmpty {
                WallpaperEmptyState("还没有方案", systemImage:"rectangle.3.group",
                                       description:Text("保存后也能从程序坞或菜单栏一键切换。"))
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading, spacing:0) {
                        ForEach(player.profiles) { profile in
                            HStack(spacing:12) {
                                Image(systemName:"rectangle.3.group").font(.title2).foregroundStyle(.secondary)
                                VStack(alignment:.leading, spacing:4) {
                                    Text(profile.name).font(.headline).lineLimit(1).help(profile.name)
                                    Text(profile.summary(in:player.layout)).font(.callout).foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Button("应用") {
                                    problem = player.applyProfile(profile.id)
                                    if problem == nil { dismiss() }
                                }.disabled(!profile.targets.isSubset(of:player.layout.ids))
                                    .accessibilityLabel("应用方案「\(profile.name)」")
                                Button { deletion = profile } label: {
                                    Image(systemName:"trash")
                                }.buttonStyle(.borderless).help("删除方案").accessibilityLabel("删除方案「\(profile.name)」")
                            }
                            .padding(.vertical, 12).padding(.horizontal, 4)
                            Divider()
                        }
                    }
                }
            }
            if let problem {
                Text(problem).foregroundStyle(.red).lineLimit(3).help(problem)
            }
        }
        .padding(22).frame(width:520, height:426)
        .alert("删除「\(deletion?.name ?? "")」？", isPresented:Binding(
            get:{ deletion != nil }, set:{ if !$0 { deletion = nil } }), presenting:deletion) { item in
            Button("删除", role:.destructive) { player.removeProfile(item.id) }
            Button("取消", role:.cancel) {}
        } message: { item in
            let count = player.schedules.filter { $0.action == .profile(item.id) }.count
            Text((count == 0 ? "" : "同时移除使用这个方案的 \(count) 条定时规则。") + "已下载的文件和正在使用的桌面都会保留。")
        }
    }

    private func save() {
        problem = player.saveProfile(named:name, targets:request.targets)
        if problem == nil { name = ""; editing = false }
    }
}
