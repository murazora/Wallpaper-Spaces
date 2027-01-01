import SwiftUI

struct WorkshopView: View {
    @ObservedObject var model: WorkshopModel
    @ObservedObject var player: WallpaperViewModel

    @FocusState private var searchFocused: Bool
    @State private var showTransfers = false
    var body: some View {
        VStack(spacing: 0) {
            header
            filters
            Divider()
            if model.loadingAssets || model.downloading != nil {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(model.loadingAssets ? "下载场景共用素材" : model.downloading?.title ?? "").lineLimit(1)
                            Spacer()
                            Text(model.fraction == 1 ? "正在检查文件" :
                                 (model.loadingAssets ? "首次使用" : model.downloading?.sizeText ?? "") +
                                 (model.fraction > 0 ? " · " + model.fraction.formatted(.percent.precision(.fractionLength(0))) : ""))
                                .foregroundStyle(.secondary)
                        }.font(.caption)
                        if model.fraction > 0 && model.fraction < 1 { ProgressView(value: model.fraction) }
                        else { ProgressView().progressViewStyle(.linear) }
                    }
                    Button("取消") { model.cancelDownload() }
                }
                .padding(.horizontal, 20).padding(.vertical, 10)
            } else if let status = model.status {
                HStack {
                    Text(status).lineLimit(2).help(status)
                    Spacer()
                    Button { model.status = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("关闭提示")
                }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.vertical, 8)
            }
            HStack(spacing: 0) {
                if model.showFilters {
                    FilterResults(filters: Binding(get: { model.search.filters }, set: { model.setFilters($0) }),
                                  favorites: Binding(get: { model.section == .favorites },
                                                     set: { model.choose($0 ? .favorites : .discover) })) {
                        model.setFilters(WallpaperFilters())
                    }
                    Divider()
                }
                results.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.clipped()
            Divider()
            HStack(spacing: 10) {
                if model.transfers.count > 0 || !model.transfers.failures.isEmpty {
                    Button {
                        showTransfers.toggle()
                    } label: {
                        let failed = model.transfers.failures.count
                        Label(failed == 0 ? "下载队列 · \(model.transfers.count)" : "下载队列 · \(failed) 项失败",
                              systemImage: failed == 0 ? "arrow.down.circle" : "exclamationmark.circle")
                    }
                    .popover(isPresented: $showTransfers) { TransferList(model: model, player: player) }
                } else {
                Text("拖到桌面或右侧预览即可应用")
                    .foregroundStyle(.secondary).font(.callout).lineLimit(1)
                }
                Spacer()
                Button { model.load() } label: { Image(systemName: "arrow.clockwise") }
                    .keyboardShortcut("r").help("刷新工坊").disabled(model.loading)
                Button { model.load(page: model.search.page - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(model.search.page <= 1 || model.loading).help("上一页")
                Text("第 \(model.search.page) 页").monospacedDigit()
                Button { model.load(page: model.search.page + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(!model.more || model.loading).help("下一页")
            }.padding(.horizontal, 21).padding(.vertical, 12)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusWallpaperSearch)) { _ in searchFocused = true }
        .wallpaperChange(of: model.personalQuery) { _ in
            if !model.filteredItems.contains(where: { $0.id == model.selected?.id }) {
                model.selected = model.filteredItems.first
            }
        }
    }

    @ViewBuilder private var results: some View {
        if model.loading {
            ProgressView("正在读取创意工坊…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let problem = model.problem {
            WallpaperEmptyState {
                Label("暂时无法加载", systemImage: "wifi.exclamationmark")
            } description: { Text(problem) } actions: { Button("重试") { model.load() } }
        } else if model.filteredItems.isEmpty {
            WallpaperEmptyState(model.section == .discover ? "没有匹配的壁纸" : "没有可显示的项目",
                                   systemImage: "rectangle.stack",
                                   description: Text("请调整筛选条件，或查看下一页。"))
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 16)], spacing: 21) {
                    ForEach(model.filteredItems) { item in
                        WorkshopCard(item: item, model: model, player: player)
                    }
                }.padding(.horizontal, 21).padding(.vertical, 18)
            }.id(model.search.page)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { model.showing = false } label: {
                Label("壁纸库", systemImage: "chevron.left")
            }.keyboardShortcut("1")
            Spacer(minLength: 0)
            Picker("创意工坊", selection: Binding(get: { model.section }, set: { model.choose($0) })) {
                ForEach(WorkshopSection.allCases) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 290)
            Spacer(minLength: 0)
            if model.restoringLogin {
                ProgressView().controlSize(.small)
                Text("正在恢复登录…").foregroundStyle(.secondary)
            } else if model.connected {
                Menu {
                    Text("Wallpaper Engine 许可已确认")
                    if model.assetsAvailable {
                        Text("场景共用素材已就绪")
                    } else {
                        Button("下载场景共用素材") { model.getAssets() }.disabled(model.busy)
                    }
                    Divider()
                    Button("退出 Steam") { model.signOut() }
                } label: { Label("已连接 Steam", systemImage: "checkmark.circle.fill") }
                .fixedSize().accessibilityLabel("已连接 Steam")
            } else {
                Button { model.signIn() } label: { Label("登录 Steam", systemImage: "qrcode") }
                    .buttonStyle(.borderedProminent).accessibilityLabel("登录 Steam")
            }
        }.padding(.horizontal, 20).padding(.vertical, 16)
    }

    private var filters: some View {
        HStack(spacing: 9) {
            FilterButton(visible: $model.showFilters)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                let discover = model.section == .discover
                TextField(discover ? "搜索工坊或粘贴链接" : "搜索本页标题、标签或 ID",
                          text: discover ? $model.search.text : $model.personalQuery)
                    .focused($searchFocused).textFieldStyle(.plain)
                    .onSubmit { if discover { model.load(page: 1) } }
                if !(discover ? model.search.text : model.personalQuery).isEmpty {
                    Button {
                        if discover { model.search.text = ""; model.load(page: 1) }
                        else { model.personalQuery = "" }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 10).frame(minWidth: 125).frame(height: 29)
                .background(.quaternary.opacity(0.6), in: Capsule())
            if model.section == .discover {
            Picker("排序", selection: $model.search.sort) {
                ForEach(WorkshopSort.allCases) { Text($0.rawValue).tag($0) }
            }.frame(width: 103).disabled(!model.search.query.isEmpty)
                .wallpaperChange(of: model.search.sort) { _ in model.load(page: 1) }
            } else {
                Spacer()
                Text(model.section.rawValue + " · " + String(model.filteredItems.count) + " 项").foregroundStyle(.secondary)
            }
        }.labelsHidden().padding(.horizontal, 20).padding(.bottom, 12)
    }
}

private struct WorkshopCard: View {
    let item: WorkshopItem
    @ObservedObject var model: WorkshopModel
    @ObservedObject var player: WallpaperViewModel
    private var chosen: Bool { model.selected?.id == item.id }
    private var local: WEWallpaper? { model.local(item, player) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if item.supported {
                artwork.modifier(WallpaperDragSource(item: local ?? item.proxy, player: player, acquire: { id in
                    model.acquire(item, targets: [id], player: player)
                }))
            } else { artwork }
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.callout.weight(chosen ? .semibold : .regular))
                        .foregroundStyle(chosen ? Color.accentColor : Color.primary)
                    Text(item.supported ? [item.format, item.sizeText].filter { !$0.isEmpty }.joined(separator: " · ") :
                            item.format + " · 暂不支持").font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1).truncationMode(.tail).contentShape(Rectangle()).onTapGesture { model.selected = item }
                Spacer(minLength: 0)
                if item.supported && ["Scene", "Video"].contains(item.kind) {
                    Button { model.acquire(item, player: player, previewOnly: true) } label: {
                        Image(systemName: "play.circle").font(.title3)
                    }
                    .buttonStyle(.plain).disabled(model.busy && local == nil)
                    .help(local == nil ? "临时下载并静音预览 · 关闭后清理项目" : "静音预览")
                    .accessibilityLabel("临时预览" + item.format)
                    .accessibilityValue([FRAgeRating.classification(item.tags)?.label ?? "未分级", item.sizeText].joined(separator: " · "))
                    .accessibilityIdentifier(item.kind.lowercased() + ".preview." + item.id)
                }
                if item.supported {
                    let queued = model.transfers.contains(item.id)
                    Button { model.acquire(item, player: player) } label: {
                        Image(systemName: queued ? "clock" : local == nil ? "arrow.down.circle" : "checkmark.circle.fill")
                            .font(.title3).foregroundStyle(local == nil ? Color.accentColor : Color.green)
                    }
                    .buttonStyle(.plain)
                    .disabled(queued)
                    .help(queued ? "已加入下载队列" : local == nil ? "下载到壁纸库" : "在壁纸库中显示")
                    .accessibilityLabel(queued ? "已加入下载队列" : local == nil ? "下载到壁纸库" : "在壁纸库中显示")
                }
            }
        }
        .help(item.title)
        .contextMenu {
            if item.supported {
                Button(local == nil ? "下载到壁纸库" : "在壁纸库中显示") { model.acquire(item, player: player) }
            }
            if player.showTerminal, let local {
                KaliTerminalAction(item: local, player: player)
            }
            Link("查看 Steam 创意工坊页面", destination: item.url)
        }
        .task(id: item.previewName) {
            if await item.loadPreview(), !Task.isCancelled { model.receivedPreviews.insert(item.id) }
        }
    }

    private var artwork: some View {
        Button { model.selected = item } label: {
            WallpaperThumbnail(item: item.proxy)
                .id(model.receivedPreviews.contains(item.id))
                .overlay(alignment: .bottomTrailing) {
                    if let resolution = item.resolution {
                        Text(resolution.replacingOccurrences(of: " x ", with: "×"))
                            .font(.caption2.weight(.medium)).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule()).padding(6)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 13).inset(by: -3)
                        .strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 2.5)
                }
        }.buttonStyle(.plain).accessibilityLabel(item.title)
    }
}

struct SteamLoginSheet: View {
    @ObservedObject var model: WorkshopModel
    var body: some View {
        VStack(spacing: 16) {
            Text("连接 Steam").font(.title2.bold())
            Group {
                if let problem = model.loginProblem {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                        Text(problem).multilineTextAlignment(.center)
                        Button("重新扫码") { model.signIn() }
                        if SteamLogin.remembered {
                            Button("清除已保存的登录") { SteamLogin.clear(); model.cancelLogin() }
                        }
                    }
                } else {
                    if let image = model.qr {
                        Image(nsImage: image).interpolation(.none).resizable().frame(width: 214, height: 214)
                            .padding(24).background(.white, in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityLabel("Steam 登录二维码已就绪")
                            .privacySensitive()
                    } else { ProgressView().frame(height: 180) }
                    Text(model.loginText).font(.headline).multilineTextAlignment(.center)
                    Text("请核对设备名称 Wallpaper Spaces · macOS\n只在 Steam 手机应用中确认登录。")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if model.qr != nil {
                        Toggle("在这台 Mac 的钥匙串中记住登录", isOn: $model.remember)
                    }
                }
            }
            Divider()
            HStack {
                Button("取消", role: .cancel) { model.cancelLogin() }.keyboardShortcut(.cancelAction)
                Spacer()
                if model.qr != nil { Button("刷新二维码") { model.signIn() } }
            }
        }
        .padding(26).frame(width: 412)
    }
}

private struct TransferList: View {
    @ObservedObject var model: WorkshopModel
    @ObservedObject var player: WallpaperViewModel

    private var transfers: WorkshopTransfers { model.transfers }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("下载队列").font(.headline)
                Spacer()
                if !transfers.waiting.isEmpty {
                    Button("清空等待项") { model.clearWaiting() }.buttonStyle(.link)
                }
            }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let active = transfers.active {
                        jobRow(active, active: true)
                        ProgressView(value: model.fraction)
                    }
                    ForEach(transfers.waiting) { job in jobRow(job, active: false) }
                    ForEach(transfers.failures) { failure in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(failure.item.title).lineLimit(1)
                                Text(failure.message).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("重试") { model.retry(failure.item, player: player) }
                                .help("只重试入库，不会更改桌面")
                            Button { model.dismissFailure(failure.id) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).accessibilityLabel("移除失败记录")
                        }
                    }
                }
            }.frame(height: min(310, CGFloat(transfers.count + transfers.failures.count) * 62 + 12))
            Text("逐项下载。退出应用将取消未完成的任务。").foregroundStyle(.secondary).font(.caption)
        }.frame(width: 334).padding(18)
    }

    private func jobRow(_ job: WorkshopTransfers.Job, active: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(job.item.title).lineLimit(1)
                let targets = player.layout.spaces.filter { job.intent.targets.contains($0.id) }.map(\.name)
                let action = targets.isEmpty ? "加入壁纸库" : "应用到" + targets.joined(separator: "、")
                Text([active ? "下载中" : "等待中", action, job.item.sizeText].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button(active ? "取消" : "移除") {
                if active { model.cancelDownload() } else { model.removeWaiting(job.id) }
            }
        }
    }
}
