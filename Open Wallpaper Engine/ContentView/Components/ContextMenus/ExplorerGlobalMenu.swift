import SwiftUI

struct ExplorerGlobalMenu: SubviewOfContentView {
    @ObservedObject var viewModel: ContentViewModel
    @ObservedObject var wallpaperViewModel: WallpaperViewModel

    var body: some View {
        Button("刷新壁纸库") { wallpaperViewModel.refreshLibrary() }
        Button("在访达中打开壁纸库") {
            NSWorkspace.shared.open(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
        }
    }
}
