# Scene 渲染模块

本目录按 GPLv3 集成并修改自 [Open Wallpaper Engine for Mac](https://github.com/deepratna-awale/open-wallpaper-engine-mac/tree/9ce6b73557a913a0c7e3ce5a02aeecff2f4ac2cc)。改动日期为 2026 年 12 月。原项目的作者、许可和声明见 AUTHORS.md、LICENSE 和 ATTRIBUTION.txt。Vendor/ShaderToolchain 内保留 glslang 和 SPIRV-Cross 的许可证。仓库与分发的应用均不含商业版 Wallpaper Engine 素材、创意工坊作品或用户账号数据。

## 集成方式

- Sources/SpacesRenderer/Bridge.swift 将场景加载、Metal 绘制和播放器生命周期封装为 SceneSurface。壁纸窗口和静音预览共享此视图。首帧无法生成时通知宿主，释放播放资源。
- Sources/SpacesRenderer/Host.swift 提供 Wallpaper Spaces 的资源路径、沙盒进程入口和设置适配。没有引入上游编辑器、快捷操作执行、系统音频捕获、系统播放器控制或自动依赖下载。以空频谱和静默媒体会话提供这些接口。场景脚本通过 JavaScriptCore 运行，只接收引擎提供的接口。
- Sources 还包含上游 WEFormat、OWESceneEditing 的格式和场景数据支持。移植中调整了模块导入、设置、日志、路径、进程和界面相关的依赖。Runtime/SceneScript 为开源兼容层，Metal 为内置着色器源码。Steam 许可验证成功后才请求商业版的共用资源。
- 从应用根目录运行 ./script/build_and_run.sh --build。SceneEngine/build.py 也能单独构建模块，依次编译 Swift 依赖、C++ 着色器工具、Metal 着色器与渲染器。架构与系统目标分开缓存，更换 SDK 或编译器后请先移走对应的 .build 子目录。若 Metal 工具不在默认位置，可用 METAL_BIN 指定同时包含 metal 与 metallib 的目录。
- macOS 13 及以上的 arm64 和 x86_64 构建均使用 Metal 3.0。由 CPU 上传的压缩纹理和深度纹理沿用设备默认存储方式，计算着色器解码的目标纹理使用私有显存，避免要求 Intel 或 AMD 显卡分配共享纹理。构建与测试见[开发说明](../Docs/Build.md)。
- 主程序和独立的 SceneCompiler 采用静态链接。script/scene.sh 负责复制资源和许可证并签署编译助手。着色器编译助手使用继承的 App Sandbox。应用无需关闭动态库验证。
