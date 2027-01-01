# 编译和测试

[返回首页](../README.md)　·　[English](../README.en.md)　·　[使用指南](Guide.md)　·　[发布版本](https://github.com/murazora/Wallpaper-Spaces/releases)

## 环境

构建机需要 macOS 26 SDK、Swift 6.3、Clang、Metal 工具链（含 `metal` 和 `metallib`）、Python 3 与 .NET 10 SDK。首次还原 .NET 依赖需要联网。完整构建使用仓库根目录的脚本。Xcode 工程可浏览 Swift 源码，直接运行工程不会打包场景模块、Steam 组件及锁屏扩展。

```sh
./script/build_and_run.sh --build
./script/check_release.sh
```

主机架构的产物为 `dist/Wallpaper Spaces.app`。不带参数或使用 `run` 会先停止本项目目录内的旧构建，再构建并打开应用。运行前请退出其他版本，避免重复播放。只编译时使用 `--build`。脚本优先使用独立的 Command Line Tools。可用 `DEVELOPER_DIR` 指定工具链，用 `METAL_BIN` 指定包含两个 Metal 可执行文件的目录。

### 分别构建两种架构

```sh
WALLPAPER_ARCH=arm64 ./script/build_and_run.sh --build
WALLPAPER_ARCH=x86_64 ./script/build_and_run.sh --build
```

交叉编译的应用存放于 `dist/<架构>/Wallpaper Spaces.app`。例如在 Apple 芯片 Mac 上，Intel 构建输出到 `dist/x86_64/Wallpaper Spaces.app`。Swift 模块、C++ 对象和 Metal 库按架构与最低系统版本分开缓存。更换 SDK 或编译器后，请先移走对应的 `SceneEngine/.build/<架构>-13.0` 目录。

- 主程序和 SceneCompiler 目标为 macOS 13，内置 Metal 着色器按 Metal 3.0 编译。CPU 上传的纹理使用显卡的默认存储方式，GPU 解码的纹理使用私有存储。[Apple 的 Intel 和 AMD 显卡资源存储说明](https://developer.apple.com/documentation/metal/choosing-a-resource-storage-mode-for-intel-and-amd-gpus)
- 只有 macOS 26 使用按桌面切换系统底图的接口。锁屏扩展是单独的可执行文件，最低版本为 26。旧系统隐藏相应设置和菜单。
- Steam 组件按操作系统和处理器打包，自带 .NET 10 运行时。可用 `WALLPAPER_STEAM_HELPER` 指向自行构建的同架构可执行文件。若路径中没有 dotnet，脚本可复用项目中 `.build/osx-arm64` 或 `.build/osx-x64` 里的构建。macOS 13 超出 [Microsoft 的 .NET 10 支持范围](https://learn.microsoft.com/zh-cn/dotnet/core/install/macos)。本地视频无需登录 Steam。
- `xcrun swift script/make_icon.swift` 会重新绘制 16 至 1024 像素的山谷图标，并同步更新首页的 `Docs/Icon.png`。程序坞、访达与墙纸扩展共用这套图形。菜单栏使用单独绘制的 18 点单色山谷，亮色和深色由 AppKit 自动切换。

## 离线验证

完成依赖还原后，在有图形登录会话的 Mac 上使用以下命令。测试素材在本地创建，无需 Steam 账号，也不会切换桌面、登记系统墙纸或锁定 Mac。

```sh
./script/build_and_run.sh --test
./script/build_and_run.sh --benchmark
./script/test_workflows.sh
./script/test_workflows.sh --legacy
./script/test_scene.sh
./script/test_native_wallpaper.sh
dotnet test SteamSupport/SteamHelper/Tests -c Release
./script/check_release.sh
```

| 入口 | 检查范围 |
| --- | --- |
| `Tests/main.swift` 与 `Tests/PlaybackTests.swift` | 桌面重排和移除、多屏、恢复和持久化，项目解析、路径边界、筛选和锁屏缓存 |
| `Tests/ScheduleAndLibraryTests.swift` | 夏令时、跨周、同一桌面冲突、唤醒补偿、检索语法及可见范围多选 |
| `Tests/LibraryBenchmark.swift` | `--benchmark` 以优化构建比较 5,000 条合成记录的搜索。先核对结果一致，再分别报告建索引时间与 15 次查询的中位数，不含磁盘读取、图片解码或界面绘制 |
| `Tests/ScheduleWorkflows.swift` | 在独立偏好设置中模拟重新启动、撤销定时暂停、分组操作、桌面变动和下载竞态 |
| `Tests/KaliTerminalTests.swift` | 用模拟接收方检查快速切换、文件类型、沙盒交接和失败反馈，测试不修改本机终端 |
| `Tests/WorkflowTests.swift` | 独立测试沙盒中的 SwiftUI、AppKit、AVFoundation、离线工坊、拖放、下载队列和桌面方案。加 `--legacy` 模拟 macOS 13 的可用功能，加 `--snapshots --retina` 以两倍分辨率导出离线示例界面 |
| `Tests/ScenePlayback.swift` | 用临时 scene.pkg 验证 Metal 首帧、暂停、恢复和停止 |
| `Tests/NativeLock.swift` | macOS 26 上用两个临时沙盒程序检查锁屏素材交接及渲染 |
| `SteamSupport/SteamHelper/Tests` | 组件协议、登录状态、队列、下载参数与缓存回归测试 |
| `script/check_release.sh` | 验证完整包的签名、系统版本、架构和图标。在无网络权限的临时沙盒中启动包内的两个助手，用离线 ping 核对 Steam 协议 |

测试脚本也接受 `WALLPAPER_ARCH`。在 Apple 芯片 Mac 上运行 Intel 可执行文件需要 Rosetta。此类测试使用本机系统和显卡，无法验证旧版系统行为或 Intel、AMD 显卡的实际渲染效果。包内助手需要继承父进程沙盒，请通过 `check_release.sh` 测试。

如需手工检查，请在测试机的两个普通桌面上分别分配不同视频，让第三个继续显示系统墙纸。重排桌面，确认壁纸仍跟随原桌面。单独恢复第二个桌面，重启后检查其余分配。macOS 26 的锁屏效果还需在用户会话中实际锁定后查看。

## 实现和许可

- [DesktopSpaces.swift](../Open%20Wallpaper%20Engine/Services/DesktopSpaces.swift) 通过 SkyLight 的非公开接口读取桌面，按 UUID 保存分配。若接口不可用则保留分配并停止覆盖。SwiftUI 管理壁纸库，AppKit 在系统背景与访达图标之间承载播放器。
- [WallpaperDrag.swift](../Open%20Wallpaper%20Engine/ContentView/Components/WallpaperDrag.swift) 用临时标识在进程内传递拖放动作。macOS 26 使用拖动会话回调，旧版使用 NSItemProvider。松手时重新核对目标桌面，避免误改刚刚重排的桌面。
- [WallpaperViewModel.swift](../Open%20Wallpaper%20Engine/Services/WallpaperViewModel.swift) 在桌面首次可见时创建播放器，隐藏时暂停或释放资源。每个视频单独使用 AVQueuePlayer 和 AVPlayerLooper。
- [DesktopSchedule.swift](../Open%20Wallpaper%20Engine/Services/DesktopSchedule.swift) 按本地日历计算上次与下次触发时刻。应用已有的桌面同步流程会检查到期事件，休眠期间不创建唤醒任务。每个桌面只提交最近的切换结果。
- [LibrarySearch.swift](../Open%20Wallpaper%20Engine/Services/LibrarySearch.swift) 在本地项目刷新时规范化标题与标签。筛选结果跟随资料库版本、分组、检索条件和使用状态更新。
- [KaliTerminalBridge.swift](../Open%20Wallpaper%20Engine/Services/KaliTerminalBridge.swift) 是可选的 macOS 14+ 发送接口。正常构建无需安装接收程序，未检测到接收方时隐藏入口。分发时无需额外拷贝终端文件。
- 发布包启用 App Sandbox 与 Hardened Runtime，使用本地临时签名，未经 Apple 公证。`--verify` 会实际启动播放器。其他调试参数包括 `--debug`、`--logs` 和 `--telemetry`。

本项目修改自 [Open Wallpaper Engine v0.5.2](https://github.com/haren724/wallpaper-player-mac/tree/v0.5.2)（提交 `a6522eb5eac5a1e0cb968ecaf477314bf698c9b2`）。2026 年 12 月至 2027 年 1 月修改，保留 [GPLv3 许可证](../LICENSE) 和[原作者署名](../AUTHORS.md)。[场景渲染器](../SceneEngine/README.md)、[Steam 组件](../SteamSupport/README.md)及[锁屏扩展](../NativeWallpaper/README.md)各自附有集成说明及第三方许可。
