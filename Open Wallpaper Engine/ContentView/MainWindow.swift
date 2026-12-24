import Cocoa
import SwiftUI

final class MainWindowController: NSWindowController, NSWindowDelegate {
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        AppDelegate.shared.wallpaperViewModel.undoManager
    }

    override init(window: NSWindow?) {
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 686),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
        super.init(window: panel)
        panel.delegate = self
        panel.title = "Wallpaper Spaces"
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
        panel.setFrameAutosaveName("WallpaperSpaces.library")
        panel.contentView = NSHostingView(rootView: ContentView(
            viewModel: AppDelegate.shared.contentViewModel, wallpaperViewModel: AppDelegate.shared.wallpaperViewModel
        ))
        if !panel.setFrameUsingName("WallpaperSpaces.library") { panel.center() }
    }

    required init?(coder: NSCoder) { fatalError() }
}
