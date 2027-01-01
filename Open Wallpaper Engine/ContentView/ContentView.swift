import SwiftUI

protocol SubviewOfContentView: View {
    var viewModel: ContentViewModel { get set }
}

struct ContentView: View {
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var wallpaperViewModel: WallpaperViewModel
    @State private var dropping = false
    @StateObject private var drag = WallpaperDrag()

    @StateObject private var workshop = WorkshopModel()
    @State private var launchHandled = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if workshop.showing {
                    WorkshopView(model: workshop, player: wallpaperViewModel)
                } else {
                    let items = viewModel.filtered(wallpaperViewModel)
                    let ordered = items.map(\.folder)
                    ExplorerTopBar(viewModel: viewModel, player: wallpaperViewModel)
                    LibraryNavigation(viewModel: viewModel, player: wallpaperViewModel, count: items.count)
                    HStack(spacing: 0) {
                        if viewModel.isFilterReveal {
                            FilterResults(filters: $viewModel.filters, isLibrary: true) {
                                viewModel.resetLibrarySearch()
                            }
                            Divider()
                        }
                        WallpaperExplorer(viewModel: viewModel, player: wallpaperViewModel, items: items, ordered: ordered)
                            .dropDestination(for: URL.self) { urls, _ in
                                guard !urls.isEmpty, !viewModel.isImporting else { return false }
                                AppDelegate.shared.importWallpapers(urls)
                                return true
                            } isTargeted: { dropping = $0 }
                            .overlay {
                                if dropping {
                                    RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor, lineWidth: 3).padding(8)
                                }
                            }
                    }.clipped()
                    if viewModel.selection.active {
                        LibrarySelectionBar(browser: viewModel, player: wallpaperViewModel, ordered: ordered)
                    } else {
                        ExplorerBottomBar(viewModel: viewModel, player: wallpaperViewModel)
                    }
                }
            }
            .frame(minWidth: 500, maxWidth: .infinity)
            Divider()
            WallpaperPreview(viewModel: viewModel, player: wallpaperViewModel)
                .frame(width: 340)
                .background(.regularMaterial)
        }
        .environmentObject(drag)
        .environmentObject(workshop)
        .wallpaperChange(of: workshop.showing) { showing in
            viewModel.workshopVisible = showing
            if showing { viewModel.selection.end() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in workshop.stop() }
        .onAppear {
            guard !launchHandled else { return }
            launchHandled = true
            if CommandLine.arguments.contains("--workshop") { workshop.open() }
        }
        .sheet(isPresented: $workshop.showLogin, onDismiss: { workshop.cancelLogin() }) {
            SteamLoginSheet(model: workshop)
        }
        .onDisappear { drag.finish() }
        .onReceive(NotificationCenter.default.publisher(for: .workshopArtworkCleared)) { _ in
            workshop.receivedPreviews.removeAll()
        }
        .frame(minWidth: 900, minHeight: 604)
        .sheet(item: $wallpaperViewModel.pendingWeb) { request in
            UnsafeWallpaper(request: request, player: wallpaperViewModel)
        }
        .sheet(item: $viewModel.editing) { wallpaper in
            EditWallpaper(item: wallpaper, player: wallpaperViewModel)
        }
        .sheet(item: $viewModel.groupEditor) { request in
            LibraryGroupEditor(request: request, player: wallpaperViewModel, browser: viewModel)
        }
        .sheet(item: $wallpaperViewModel.rotationEditor) { request in
            RotationEditor(request: request, player: wallpaperViewModel, browser: viewModel)
        }
        .alert("壁纸库", isPresented: Binding(get: { wallpaperViewModel.notice != nil },
                                           set: { if !$0 { wallpaperViewModel.notice = nil } })) {
            Button("好") { wallpaperViewModel.notice = nil }
        } message: { Text(wallpaperViewModel.notice ?? "") }
        .confirmationDialog("要把这张壁纸移到废纸篓吗？",
                            isPresented: Binding(get: { viewModel.deletion != nil },
                                                 set: { if !$0 { viewModel.deletion = nil } }),
                            titleVisibility: .visible, presenting: viewModel.deletion) { item in
            Button("移到废纸篓", role: .destructive) {
                do {
                    try FileManager.default.trashItem(at: item.wallpaperDirectory, resultingItemURL: nil)
                    wallpaperViewModel.forget(item)
                } catch { wallpaperViewModel.notice = error.localizedDescription }
            }
        } message: { item in Text("“\(item.title)”会从收藏、分组和轮播中移除。直接使用它的定时会被删除，单独使用它的桌面将恢复系统壁纸。") }
    }
}
