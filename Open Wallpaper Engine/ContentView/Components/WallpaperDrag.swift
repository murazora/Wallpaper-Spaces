import SwiftUI
import UniformTypeIdentifiers

/// Keep the file URL, metadata and media contents off the system pasteboard.
struct WallpaperTicket: Codable, Transferable, Equatable {
    let id: UUID
    static let type = UTType(exportedAs: "local.openwallpaperengine.desktops.wallpaper", conformingTo: .data)
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: type).visibility(.ownProcess)
    }
}

/// One drag for the whole library. The same ticket is accepted by the
/// inspector and temporary desktop windows. A successful drop consumes it.
@MainActor final class WallpaperDrag: ObservableObject {
    @Published private(set) var candidate: WEWallpaper?
    @Published private(set) var completed: String?
    private var pending: (ticket: WallpaperTicket, item: WEWallpaper, acquire: ((String) -> Void)?)?
    private var sessionID: AnyHashable?
    private let discover: () -> DesktopLayout
    private let showDropPanels: Bool

    init(discover: @escaping () -> DesktopLayout = DesktopDiscovery.read, showDropPanels: Bool = true) {
        self.discover = discover
        self.showDropPanels = showDropPanels
    }
    private var panels: [NSPanel] = []
    private var feedback: Task<Void, Never>?
    private var cleanup: Task<Void, Never>?
    private var mouseRelease: Task<Void, Never>?

    @available(macOS 26, *)
    func update(_ session: DragSession, ticket: WallpaperTicket, item: WEWallpaper, player: WallpaperViewModel, acquire: ((String) -> Void)?) {
        switch session.phase {
        case .initial, .active:
            begin(id: AnyHashable(session.id), ticket: ticket, item: item, player: player, acquire: acquire)
        case .ended, .dataTransferCompleted:
            if sessionID == AnyHashable(session.id) { finish() }
        @unknown default:
            finish()
        }
    }

    /// SwiftUI before Tahoe has no DragSession callbacks. The provider
    /// factory runs when a drag actually starts. Issue a fresh capability
    /// per gesture and use the same process-private Transferable encoding.
    func legacyProvider(item: WEWallpaper, player: WallpaperViewModel, acquire: ((String) -> Void)?) -> NSItemProvider {
        let ticket = WallpaperTicket(id: UUID())
        let provider = NSItemProvider()
        provider.register(ticket)
        begin(id: AnyHashable(ticket.id), ticket: ticket, item: item, player: player, acquire: acquire)
        return provider
    }

    private func begin(id: AnyHashable, ticket: WallpaperTicket, item: WEWallpaper, player: WallpaperViewModel,
                       acquire: ((String) -> Void)?) {
        guard sessionID != id else { return }
        finish()
        cleanup?.cancel()
        feedback?.cancel()
        completed = nil
        pending = (ticket, item, acquire)
        candidate = item
        sessionID = id
        guard showDropPanels else { return }
        for screen in NSScreen.screens {
            guard let display = screen.wallpaperDisplayID else { continue }
            let panel = DesktopDropPanel(screen: screen, display: display, player: player, drag: self)
            panels.append(panel)
            panel.orderFrontRegardless()
        }
        // Also handles a lazy grid removing the source before the drag ends.
        mouseRelease = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                if NSEvent.pressedMouseButtons == 0 {
                    self?.finish()
                    return
                }
            }
        }
    }

    func finish() {
        guard sessionID != nil else { return }
        mouseRelease?.cancel()
        sessionID = nil
        candidate = nil
        for panel in panels {
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        }
        panels = []
        // SwiftUI can deliver a decoded Transferable just after the source
        // gets its end notification. Only the original ticket can redeem it.
        cleanup?.cancel()
        cleanup = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, self?.sessionID == nil else { return }
            self?.pending = nil
        }
    }

    private func consume(_ tickets: [WallpaperTicket]) -> (item: WEWallpaper, acquire: ((String) -> Void)?)? {
        guard let pending, tickets == [pending.ticket] else { return nil }
        self.pending = nil
        finish()
        return (pending.item, pending.acquire)
    }

    func receiveForTerminal(_ tickets: [WallpaperTicket], player: WallpaperViewModel) -> Bool {
        guard let source = consume(tickets) else { return false }
        // A Workshop drag may carry a desktop download callback. Never call
        // it here, even if the original Space changed during the gesture.
        return player.sendToTerminal(source.item)
    }

    func receive(_ tickets: [WallpaperTicket], target: WallpaperDropTarget, player: WallpaperViewModel) -> Bool {
        guard let pending = consume(tickets) else { return false }
        guard let space = target.resolve(in: discover()) else {
            player.notice = "桌面已变化，请重新拖放。"
            return false
        }
        if let acquire = pending.acquire {
            acquire(space.id)
            return true
        }
        guard let item = player.library.first(where: { $0.folder == pending.item.folder }),
              item.project.file == pending.item.project.file, item.isWeb == pending.item.isWeb,
              item.isScene == pending.item.isScene else {
            player.notice = "桌面或壁纸已变化，请重新拖放。"
            return false
        }
        player.apply(item, to: [space.id])
        if player.pendingWeb == nil && player.assignments.folders[space.id] == item.folder {
            completed = space.id
            feedback?.cancel()
            feedback = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { self?.completed = nil }
            }
        }
        return true
    }
}

private final class DesktopDropPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen, display: String, player: WallpaperViewModel, drag: WallpaperDrag) {
        super.init(contentRect: screen.visibleFrame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        // Above Finder's desktop, below application windows. Normal windows,
        // Dock and the menu bar never become shortcuts to an implicit apply.
        level = .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        isRestorable = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        contentView = NSHostingView(rootView: DesktopDropSurface(display: display, player: player, drag: drag))
        setFrame(screen.visibleFrame, display: true)
    }
}

private struct DesktopDropSurface: View {
    let display: String
    @ObservedObject var player: WallpaperViewModel
    @ObservedObject var drag: WallpaperDrag
    @State private var hovered = false

    var body: some View {
        let target = WallpaperDropTarget.display(display)
        let space = target.resolve(in: player.layout)
        ZStack {
            Color.accentColor.opacity(hovered ? 0.10 : 0.012)
            if let space {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(hovered ? 1 : 0.65), lineWidth: hovered ? 4 : 2)
                    .shadow(color: Color.accentColor.opacity(0.7), radius: hovered ? 14 : 4)
                    .padding(6)
                VStack {
                    Spacer()
                    Label(hovered ? "松开以应用到\(space.name)" : "拖到这里，应用到\(space.name)",
                          systemImage: hovered ? "arrow.down.to.line.compact" : "desktopcomputer")
                        .font(.headline).padding(.horizontal, 18).padding(.vertical, 9)
                        .dropLabelBackground()
                        .padding(.bottom, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.15), value: hovered)
        .dropDestination(for: WallpaperTicket.self) { tickets, _ in
            drag.receive(tickets, target: target, player: player)
        } isTargeted: { hovered = $0 }
    }
}

struct WallpaperDragPreview: View {
    let item: WEWallpaper
    var body: some View {
        Color.clear.frame(width: 150, height: 85)
            .overlay {
                if let url = item.previewURL, let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").font(.title)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.65), lineWidth: 1.5) }
            .rotationEffect(.degrees(-4))
            .shadow(color: .black.opacity(0.24), radius: 6, y: 4)
            .padding(12)
    }
}

struct WallpaperDragSource: ViewModifier {
    let item: WEWallpaper
    @ObservedObject var player: WallpaperViewModel
    var enabled = true
    @EnvironmentObject private var drag: WallpaperDrag
    var acquire: ((String) -> Void)? = nil
    @State private var ticket = WallpaperTicket(id: UUID())

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if #available(macOS 26, *) {
            content
                .draggable(ticket) { WallpaperDragPreview(item: item) }
                .dragConfiguration(.init(operationsOutsideApp: .init(allowCopy: false)))
                .onDragSessionUpdated { session in
                    drag.update(session, ticket: ticket, item: item, player: player, acquire: acquire)
                }
        } else {
            content.onDrag {
                drag.legacyProvider(item: item, player: player, acquire: acquire)
            } preview: {
                WallpaperDragPreview(item: item)
            }
        }
    }
}
