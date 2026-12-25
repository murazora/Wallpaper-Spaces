import SwiftUI

struct AboutUsView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Wallpaper Spaces").font(.title.bold())
            Text("版本 " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                .foregroundStyle(.secondary)
            Text("基于 Open Wallpaper Engine 0.5.2").padding(.top, 12)
            Link("原项目与作者 · haren724", destination: URL(string: "https://github.com/haren724/wallpaper-player-mac")!)
            Text("GPLv3 · macOS 13+").font(.callout).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
