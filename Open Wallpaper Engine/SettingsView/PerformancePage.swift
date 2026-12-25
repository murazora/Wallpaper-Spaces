import SwiftUI

struct PerformancePage: View {
    @ObservedObject var viewModel: GlobalSettingsViewModel

    private func rule(_ title: String, _ value: Binding<GSPlayback>) -> some View {
        Picker(title, selection: value) {
            ForEach([GSPlayback.keepRunning, .mute, .pause]) { Text($0.label).tag($0) }
        }.fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        Form {
            Section {
                rule("在其他应用中工作时", $viewModel.settings.otherApplicationFocused)
                rule("壁纸完全被窗口遮住时", $viewModel.settings.whenCovered)
                rule("使用电池供电时", $viewModel.settings.laptopOnBattery)
                rule("开启低电量模式时", $viewModel.settings.lowPower)
            } header: {
                Label("视频和场景", systemImage: "play.square.stack")
            } footer: {
                Text("多个条件同时生效时，暂停优先于静音。条件解除后恢复之前的播放状态。访达和壁纸库不触发第一条规则。")
            }
            Section {
                Toggle("释放非当前桌面的播放资源", isOn: $viewModel.settings.releaseInactive)
                Picker("场景帧率上限", selection: $viewModel.settings.fps) {
                    ForEach([15, 24, 30, 60], id: \.self) { Text("\($0) FPS").tag($0) }
                }
            } header: {
                if #available(macOS 14, *) {
                    Label("资源用量", systemImage: "gauge.with.dots.needle.50percent")
                } else {
                    Label("资源用量", systemImage: "speedometer")
                }
            } footer: {
                Text("其他桌面的壁纸自动暂停。开启资源释放可以节省内存，切回时会重新加载。网页在切换桌面或休眠时始终卸载。")
            }
            Section {
                Button("恢复默认播放规则") {
                    let appearance = viewModel.settings.appearance
                    viewModel.settings = GlobalSettings(appearance: appearance)
                }
            }
        }.formStyle(.grouped)
    }
}
