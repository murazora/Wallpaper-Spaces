import SwiftUI
import UniformTypeIdentifiers

struct KaliTerminalAction: View {
    let item: WEWallpaper
    let player: WallpaperViewModel

    var body: some View {
        Button {
            player.sendToTerminal(item)
        } label: {
            Label(item.isScene || item.isWeb ? "将预览图设为终端壁纸" : "设为终端壁纸", systemImage: "terminal")
        }
        .accessibilityIdentifier("kali.set")
    }
}

/// The private ticket never leaves Wallpaper Spaces. Finder drops use file
/// URLs only; remote links and arbitrary clipboard text cannot trigger a set.
enum KaliDrop: Transferable {
    case library(WallpaperTicket)
    case file(URL)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (ticket: WallpaperTicket) in Self.library(ticket) })
            .visibility(.ownProcess)
        ProxyRepresentation(importing: { (url: URL) in
            guard url.isFileURL, !url.hasDirectoryPath else { throw KaliMedia.Problem.unreadable }
            return Self.file(url)
        })
    }
}

struct KaliTerminalRow: View {
    @ObservedObject var player: WallpaperViewModel
    @ObservedObject var terminal: KaliTerminalTarget
    @EnvironmentObject private var drag: WallpaperDrag
    @EnvironmentObject private var workshop: WorkshopModel
    @State private var targeted = false
    @State private var choosing = false

    private var selection: WEWallpaper? {
        if workshop.showing { return workshop.candidate.flatMap { workshop.local($0, player) } }
        return player.selected
    }

    private var subtitle: String {
        if targeted {
            return drag.candidate?.project.file.isEmpty == true ? "请先下载到壁纸库" : "松开，仅更换终端背景"
        }
        switch terminal.feedback {
        case .idle: return "拖入壁纸或本地文件"
        case .sending: return "正在发送…"
        case .sent(let name): return "上次发送 · " + name
        case .cleared: return "已发送清空请求"
        case .failure(let message): return message
        }
    }

    private var failed: Bool {
        if case .failure = terminal.feedback { return !targeted }
        return false
    }

    @ViewBuilder private var commands: some View {
        if let selection { KaliTerminalAction(item: selection, player: player) }
        Button("选择本地文件…") { choosing = true }
        // The receiver owns the effective opacity. Open its panel on demand
        // so external kali-opacity changes never get overwritten by a default.
        Button("调整不透明度…") {
            Task { @MainActor in
                do { try await KaliTerminalBridge.showOpacityPanel() }
                catch { player.notice = error.localizedDescription }
            }
        }
        .accessibilityIdentifier("kali.opacity")
        Divider()
        Button("清除终端壁纸") { terminal.clear() }
            .accessibilityIdentifier("kali.clear")
    }

    var body: some View {
        HStack(spacing: 10) {
            TerminalGlyph()
            VStack(alignment: .leading, spacing: 3) {
                Text("Kali Live 终端").font(.body.weight(.semibold))
                Text(subtitle)
                    .font(.caption).foregroundStyle(failed ? Color.red : Color.secondary)
                    .lineLimit(failed ? 2 : 1).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(subtitle)
            }
            Spacer(minLength: 0)
            if targeted {
                Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
            } else {
                if terminal.feedback == .sending {
                    ProgressView().controlSize(.small)
                } else if let selection {
                    Button("使用") { player.sendToTerminal(selection) }
                        .controlSize(.small)
                        .help("仅将「" + selection.title + "」设为终端背景")
                        .accessibilityLabel("将所选壁纸设为终端背景")
                }
                Menu { commands } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 21, height: 24)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("终端壁纸选项").help("更换壁纸、调整不透明度或清空背景")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(targeted ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(targeted ? Color.accentColor : Color.primary.opacity(0.09),
                                      lineWidth: targeted ? 2 : 1)
                }
        }
        .contentShape(Rectangle())
        .contextMenu { commands }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kali.terminal")
        .animation(.easeInOut(duration: 0.14), value: targeted)
        .wallpaperChange(of: drag.candidate?.id) { id in if id == nil { targeted = false } }
        .dropDestination(for: KaliDrop.self) { drops, _ in
            guard drops.count == 1, let drop = drops.first else { return false }
            switch drop {
            case .library(let ticket):
                return drag.receiveForTerminal([ticket], player: player)
            case .file(let url):
                terminal.send(file: url)
                return true
            }
        } isTargeted: { targeted = $0 }
        .fileImporter(isPresented: $choosing, allowedContentTypes: KaliMedia.contentTypes) { result in
            switch result {
            case .success(let url): terminal.send(file: url)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { player.notice = "无法打开所选文件。" }
            }
        }
    }
}

/// A miniature terminal window replaces the numbered desktop checkbox.
private struct TerminalGlyph: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                ForEach([Color(red: 1, green: 0.4, blue: 0.38), .yellow, .green], id: \.self) { color in
                    Circle().fill(color).frame(width: 4, height: 4)
                }
            }
            HStack(spacing: 2) {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(Color(red: 0.37, green: 0.8, blue: 1))
                Capsule().fill(.white).frame(width: 8, height: 2).offset(y: 4)
            }
        }
        .padding(.leading, 7).frame(width: 51, height: 34, alignment: .leading)
        .background(Color(red: 0.08, green: 0.11, blue: 0.17), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
    }
}
