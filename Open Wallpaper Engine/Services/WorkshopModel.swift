import SwiftUI
import AVFoundation

@MainActor final class WorkshopModel: ObservableObject {
    @Published var showing = false
    @Published var showFilters = false
    @Published var search = WorkshopSearch()
    @Published var section = WorkshopSection.discover
    @Published private(set) var items: [WorkshopItem] = []
    @Published var selected: WorkshopItem?
    @Published private(set) var loading = false
    @Published private(set) var more = false
    @Published var problem: String?
    @Published var status: String?
    @Published var showLogin = false
    @Published var remember = false
    @Published private(set) var connected = false
    @Published private(set) var qr: NSImage?
    @Published private(set) var loginText = ""
    @Published private(set) var loginProblem: String?
    @Published private(set) var downloading: WorkshopItem?
    @Published private(set) var preview: WallpaperSampleWindow?
    @Published private(set) var loadingAssets = false
    @Published private(set) var assetsAvailable = SceneResources.available
    private var previewDirectory: URL?
    private var fetchingPreview = false
    var busy: Bool { transferTask != nil || preview != nil }
    @Published private(set) var fraction = 0.0
    @Published private(set) var transfers = WorkshopTransfers()
    @Published var personalQuery = ""
    private weak var queuePlayer: WallpaperViewModel?
    @Published var receivedPreviews: Set<String> = []
    private let client = SteamClient()
    private let displayPreview: @MainActor (NSWindow) -> Void
    private var login: SteamLogin?
    private var steamID = ""
    private var previouslyOpened = false
    @Published private(set) var restoringLogin = false
    private var queryTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?
    private var transferTask: Task<Void, Never>?
    private var transfer: SteamDownload?
    private var afterLogin: (() -> Void)?
    private var refreshEvent: Task<Void, Never>?
    var filteredItems: [WorkshopItem] {
        guard section != .discover, !personalQuery.isEmpty else { return items }
        return items.filter { $0.proxy.matches(search: personalQuery) }
    }
    var candidate: WorkshopItem? { showing ? selected : nil }

    private func filterKey(_ tab: WorkshopSection) -> String {
        switch tab {
        case .discover: return "WorkshopFilters.discover"
        case .favorites: return "WorkshopFilters.favorites"
        case .subscriptions: return "WorkshopFilters.subscriptions"
        }
    }

    func setFilters(_ value: WallpaperFilters) {
        guard value != search.filters else { return }
        search.filters = value
        value.save(filterKey(section))
        load(page: 1, debounce: true)
    }

    init(displayPreview: @escaping @MainActor (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }) {
        self.displayPreview = displayPreview
        search.filters = .saved(filterKey(.discover))
        client.onQR = { [weak self] image in
            self?.qr = image
            self?.loginText = "用手机 Steam 令牌扫描，再在手机上确认"
        }
        client.onExpired = { [weak self] in
            guard let self else { return }
            transfers = WorkshopTransfers()
            cancelDownload()
            connected = false
            login = nil
            steamID = ""
            if section != .discover { items = []; selected = nil }
            status = "Steam 已断开，请重新登录。"
        }
        client.onSubscriptionsChanged = { [weak self] in
            guard let self else { return }
            refreshEvent?.cancel()
            refreshEvent = Task {
                try? await Task.sleep(for: .milliseconds(800))
                if !Task.isCancelled && self.connected && self.section == .subscriptions { self.load() }
            }
        }
    }

    func open() {
        showing = true
        guard !previouslyOpened else {
            if section != .discover && connected { load() }
            return
        }
        previouslyOpened = true
        load()
        if SteamLogin.remembered {
            restoringLogin = true
            loginTask = Task {
                let saved = await Task.detached(priority: .userInitiated) { SteamLogin.read() }.value
                guard !Task.isCancelled else { return }
                restoringLogin = false
                if let saved { signIn(saved) }
            }
        }
        Task.detached(priority: .background) { WorkshopItem.trimCache() }
    }

    func choose(_ next: WorkshopSection) {
        guard !restoringLogin || next == .discover else { return }
        if next != .discover && !connected {
            afterLogin = { [weak self] in self?.choose(next) }
            signIn()
            return
        }
        personalQuery = ""
        section = next
        search.filters = .saved(filterKey(next))
        load(page: 1)
    }

    func signIn(_ saved: SteamLogin? = nil) {
        restoringLogin = false
        loginTask?.cancel()
        client.stop()
        qr = nil
        loginProblem = nil
        loginText = saved == nil ? "正在向 Steam 请求二维码…" : "正在连接 Steam…"
        showLogin = true
        loginTask = Task {
            do {
                let credentials: SteamLogin
                if let saved {
                    credentials = saved
                } else {
                    let result = try await client.rpc("signInWithQR", ["deviceName": "Wallpaper Spaces · macOS"], timeout: 180)
                    guard let account = result["accountName"] as? String, !account.isEmpty,
                          let token = result["refreshToken"] as? String, !token.isEmpty else { throw WorkshopError.unavailable }
                    credentials = SteamLogin(accountName: account, refreshToken: token)
                }
                try Task.checkCancellation()
                qr = nil
                loginText = "正在确认 Wallpaper Engine 许可…"
                let info = try await client.rpc("logOn", credentials.params)
                guard let id = info["steamID"] as? String, UInt64(id) != nil else { throw WorkshopError.unavailable }
                let ownership = try await client.rpc("ownsApp", ["appID": 431960])
                try Task.checkCancellation()
                guard ownership["owned"] as? Bool == true else {
                    throw WorkshopError("Steam 未在这个账号上确认 Wallpaper Engine 许可。请换用购买时的账号扫码。")
                }
                login = credentials
                steamID = id
                connected = true
                status = "已连接 Steam · 已确认 Wallpaper Engine 许可"
                if saved == nil {
                    if remember {
                        if !credentials.save() { status = "登录有效，钥匙串未能保存本次登录。" }
                    } else if !SteamLogin.clear() { status = "请在钥匙串中删除之前保存的 Steam 登录。" }
                }
                showLogin = false
                let resume = afterLogin
                afterLogin = nil
                if let resume { resume() } else { load(page: 1) }
            } catch {
                guard !Task.isCancelled else { return }
                let wasScanning = qr != nil
                let checkingLicense = loginText.contains("许可")
                qr = nil
                client.stop()
                if wasScanning {
                    loginProblem = "扫码会话已结束，请点「重新扫码」获取新的二维码。"
                } else if checkingLicense {
                    loginProblem = "账号或许可验证未完成。\n" + error.localizedDescription
                } else {
                    loginProblem = error.localizedDescription
                }
            }
        }
    }

    func cancelLogin() {
        guard !connected else { return }
        loginTask?.cancel()
        client.stop()
        afterLogin = nil
        qr = nil
        showLogin = false
    }

    func signOut() {
        stop()
        connected = false
        steamID = ""
        login = nil
        remember = false
        status = SteamLogin.clear() ? "已退出 Steam，本地壁纸会保留。" : "已断开，请在钥匙串中删除保存的 Steam 登录。"
        choose(.discover)
    }

    func stop() {
        queryTask?.cancel()
        loginTask?.cancel()
        refreshEvent?.cancel()
        transfers = WorkshopTransfers()
        afterLogin = nil
        cancelDownload()
        preview?.close()
        client.stop()
    }

    func load(page: Int? = nil, debounce: Bool = false) {
        queryTask?.cancel()
        if let page { search.page = page }
        let current = search
        let tab = section
        loading = true
        problem = nil
        selected = nil
        more = false
        items = []
        receivedPreviews = []
        queryTask = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                if current.filters.empty { return }
                if debounce { try await Task.sleep(for: .milliseconds(280)) }
                let result: ([WorkshopItem], Bool)
                if tab != .discover {
                    guard connected else { throw WorkshopError("请先登录 Steam。") }
                    let response = try await client.call("GetUserFiles", body: [
                        "steamid": steamID, "appid": 431960, "page": current.page, "numperpage": 30,
                        "type": tab == .subscriptions ? "mysubscriptions" : "myfavorites",
                        "return_short_description": false, "return_tags": true, "return_kv_tags": true
                    ])
                    let files = response["publishedfiledetails"] as? [SteamObject] ?? []
                    let ids = files.compactMap { $0["publishedfileid"] as? String ?? ($0["publishedfileid"] as? NSNumber)?.stringValue }
                    try Task.checkCancellation()
                    let parsed = WorkshopItem.parse(files, matching: [])
                    let complete = parsed.count == ids.count && parsed.allSatisfy { $0.kind != "Other" && FRAgeRating.classification($0.tags) != nil }
                    let details = complete ? parsed : try await WorkshopAPI.details(ids)
                    result = (details, Self.hasMore(response, current.page, files.count))
                } else if let id = WorkshopSearch.itemID(current.query) {
                    result = (try await WorkshopAPI.details([id]), false)
                } else if connected {
                    do {
                        let response = try await client.call("QueryFiles", body: current.parameters)
                        let files = response["publishedfiledetails"] as? [SteamObject] ?? []
                        let parsed = WorkshopItem.parse(files, matching: current.requiredTags)
                        guard files.isEmpty || !parsed.isEmpty else { throw WorkshopError.unavailable }
                        result = (parsed, Self.hasMore(response, current.page, files.count))
                    } catch {
                        try Task.checkCancellation()
                        result = try await WorkshopAPI.browse(current)
                    }
                } else {
                    result = try await WorkshopAPI.browse(current)
                }
                try Task.checkCancellation()
                items = result.0.filter { current.filters.accepts($0) }
                more = result.1
                selected = filteredItems.first
            } catch {
                if !Task.isCancelled { problem = (error as? WorkshopError)?.message ?? WorkshopError.unavailable.message }
            }
        }
    }

    private static func hasMore(_ obj: SteamObject, _ page: Int, _ count: Int) -> Bool {
        if let total = obj["total"] as? Int { return page * 30 < total }
        return count == 30
    }

    func local(_ item: WorkshopItem, _ player: WallpaperViewModel) -> WEWallpaper? {
        guard let local = player.installedWorkshopItems[item.id],
              local.project.type.lowercased() == item.kind.lowercased() else { return nil }
        return local
    }

    func presentLocal(_ item: WEWallpaper, player: WallpaperViewModel) {
        guard !fetchingPreview else {
            player.notice = "正在准备工坊预览。请先等它完成或在工坊取消下载。"
            return
        }
        guard !item.isWeb, item.media != nil else { player.notice = "项目文件不可用。"; return }
        if item.isScene && !SceneResources.available {
            player.notice = "请先打开创意工坊，在「已连接 Steam」菜单中下载场景共用素材。"
            return
        }
        preview?.close()
        presentPreview(item)
    }

    private func presentPreview(_ wallpaper: WEWallpaper, temporaryDirectory: URL? = nil) {
        guard !wallpaper.isWeb, preview == nil else { return }
        guard !wallpaper.isScene || SceneResources.available else {
            status = "请先在「已连接 Steam」菜单中下载场景共用素材。"
            return
        }
        let window = WallpaperSampleWindow(preview: WallpaperSample(wallpaper: wallpaper, temporary: temporaryDirectory != nil)) { [weak self] in
            self?.clearPreview()
        }
        previewDirectory = temporaryDirectory
        preview = window
        displayPreview(window)
    }

    private func clearPreview() {
        preview = nil
        if let directory = previewDirectory {
            try? FileManager.default.removeItem(at: directory)
            previewDirectory = nil
        }
        startNext()
    }

    func acquire(_ item: WorkshopItem, targets: Set<String> = [], player: WallpaperViewModel,
                 previewOnly: Bool = false) {
        guard item.supported, !previewOnly || item.kind == "Scene" || item.kind == "Video" else { return }
        if previewOnly, let preview { displayPreview(preview); return }
        if previewOnly && fetchingPreview { status = "正在准备工坊预览。"; return }
        selected = item
        let installed = local(item, player)
        if let installed, !installed.isScene || SceneResources.available {
            if previewOnly {
                presentPreview(installed)
            } else {
                if targets.isEmpty {
                    AppDelegate.shared.contentViewModel.reveal(installed,in:player)
                    showing = false
                } else {
                    player.selectedFolder = installed.folder
                    player.apply(installed, to: targets)
                }
            }
            return
        }
        let intent = player.intent(for: targets)
        let start = { [weak self, weak player] in
            guard let self, let player else { return }
            if previewOnly {
                guard !busy else { status = "请在当前下载结束后再预览。"; return }
                download(item, player: player, previewOnly: true)
            } else {
                enqueue(item, intent: intent, player: player)
            }
        }
        if restoringLogin { status = "正在恢复 Steam 登录，请稍候。"; return }
        if connected { start() } else {
            afterLogin = { start() }
            signIn()
        }
    }

    private func enqueue(_ item: WorkshopItem, intent: DesktopIntent, player: WallpaperViewModel) {
        queuePlayer = player
        transfers.enqueue(item, intent: intent)
        if preview != nil { status = "已加入队列，关闭预览后自动下载。" }
        startNext()
    }

    func retry(_ item: WorkshopItem, player: WallpaperViewModel) {
        guard connected else { status = "请先重新登录 Steam。"; return }
        // Retrying a failed request only saves it in the library. A delayed
        // retry must never replace a desktop without a fresh user gesture.
        enqueue(item, intent: player.intent(for: []), player: player)
    }
    func removeWaiting(_ id: String) { transfers.removeWaiting(id) }
    func clearWaiting() { transfers.clearWaiting() }
    func dismissFailure(_ id: String) { transfers.dismissFailure(id) }

    private func startNext() {
        guard !busy, connected, login != nil, let player = queuePlayer,
              let next = transfers.takeNext() else { return }
        download(next.item, player: player)
    }

    private func fetch(_ item: WorkshopItem?, login: SteamLogin, to directory: URL) async throws {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let download = SteamDownload()
        transfer = download
        fraction = 0
        try await download.run(item, login: login, into: directory) { [weak self, weak download] value in
            guard let self, let download, self.transfer === download else { return }
            if abs(value - fraction) > 0.002 { fraction = value }
        }
        try Task.checkCancellation()
        fraction = 1
        transfer = nil
    }

    func getAssets() { download(nil) }

    private func download(_ item: WorkshopItem?, player: WallpaperViewModel? = nil, previewOnly: Bool = false) {
        guard let login, connected, !busy else { return }
        fetchingPreview = previewOnly
        downloading = item
        loadingAssets = (item == nil || item?.kind == "Scene") && !SceneResources.available
        fraction = 0
        status = nil
        transferTask = Task {
            var failure: String?
            let fm = FileManager.default
            let library = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let root = fm.temporaryDirectory.appendingPathComponent("SpacesTransfer-\(UUID().uuidString)", isDirectory: true)
            let staging = root.appendingPathComponent("project", isDirectory: true)
            defer {
                if root != previewDirectory { try? fm.removeItem(at: root) }
                self.loadingAssets = false
                self.fetchingPreview = false
                self.downloading = nil
                self.transfer = nil
                self.transferTask = nil
                if let item, !previewOnly, transfers.active?.id == item.id {
                    transfers.finish(error: failure)
                }
                startNext()
            }
            do {
                try Task.checkCancellation()
                if let free = try? library.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
                   (item?.size ?? 0) > free { throw WorkshopError("空间不足，无法下载这张壁纸。") }
                if loadingAssets {
                    let resources = root.appendingPathComponent("resources", isDirectory: true)
                    try await fetch(nil, login: login, to: resources)
                    try SceneResources.install(from: resources)
                    try? fm.removeItem(at: resources)
                    assetsAvailable = SceneResources.available
                    loadingAssets = false
                    status = "场景共用素材已就绪。"
                }
                guard let item, let player else { return }
                let installed: WEWallpaper
                if let existing = local(item, player) {
                    if previewOnly {
                        presentPreview(existing)
                        return
                    }
                    installed = existing
                } else {
                    try await fetch(item, login: login, to: staging)
                    let prepared = try await Task.detached(priority: .utility) {
                        let result = try item.prepare(staging)
                        if result.isScene { try SceneResources.validate(result) }
                        return result
                    }.value
                    if !prepared.isWeb && !prepared.isScene, let media = prepared.media {
                        let asset = AVURLAsset(url: media)
                        guard try await asset.load(.isPlayable), try await !asset.loadTracks(withMediaType: .video).isEmpty else {
                            throw WorkshopError("这张视频壁纸的编码无法在这台 Mac 上播放。")
                        }
                    }
                    try Task.checkCancellation()
                    if previewOnly {
                        presentPreview(prepared, temporaryDirectory: root)
                        return
                    }
                    installed = try item.commit(staging, library: library)
                    player.refreshLibrary()
                }
                if showing && selected?.id == item.id { player.selectedFolder = installed.folder }
                status = "已加入壁纸库 · " + item.title
                guard let job = transfers.active, job.id == item.id, !job.intent.targets.isEmpty else { return }
                player.synchronize()
                let targets = player.unchangedTargets(in: job.intent)
                guard !targets.isEmpty, player.pendingWeb == nil else {
                    status = "已加入壁纸库。下载期间桌面已变化，请重新拖放。"
                    return
                }
                player.apply(installed, to: targets)
                if targets != job.intent.targets {
                    status = "仅应用到 \(targets.count) 个桌面，其余桌面已更改或关闭。"
                }
            } catch {
                if !Task.isCancelled || connected {
                    status = Task.isCancelled ? "下载已取消。" : (error as? WorkshopError)?.message ?? "下载或导入失败，请检查可用空间和项目文件。"
                    if !Task.isCancelled { failure = status }
                }
            }
        }
    }
    func cancelDownload() {
        transferTask?.cancel()
        transfer?.cancel()
    }
}
