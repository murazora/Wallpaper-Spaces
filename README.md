<h1 align="center"><img src="Docs/Icon.png" width="64" height="64" align="absmiddle" alt=""> Wallpaper Spaces</h1>

<p align="center"><strong>简体中文</strong> · <a href="README.en.md">English</a></p>

<p align="center">给 Mac 的每个桌面单独设置动态壁纸。拖过去就能换，其他桌面照旧。</p>

<p align="center">
  <strong><a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.11.0/Wallpaper-Spaces-0.11.0-macOS-arm64.zip">下载 Apple 芯片版</a></strong>
 　·　<strong><a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.11.0/Wallpaper-Spaces-0.11.0-macOS-x86_64.zip">下载 Intel 版</a></strong>
 　·　<a href="https://github.com/murazora/Wallpaper-Spaces/releases/latest">最新版本</a>
</p>

https://github.com/user-attachments/assets/69424cb0-25dc-41dd-b2ed-e0eb14758403

<p align="center">
  宣传片　1 分 12 秒　·　<a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.10.1/Wallpaper-Spaces-1080p60.mp4">下载 1080p 60 帧</a>　·　<a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.10.1/Wallpaper-Spaces-4K60.mp4">下载 4K 60 帧</a>
</p>

**0.11.0 新增**　[定时切换和暂停](#定时切换和暂停)　·　[多选、分组和搜索](#多选分组和搜索)　·　[可选终端接口](#可选终端接口)

## 安装

在苹果菜单中打开 **关于本机**。芯片名称以 Apple M 开头就选 Apple 芯片版，处理器写着 Intel 就选 Intel 版。退出旧版后解压，把 **Wallpaper Spaces.app** 拖进「应用程序」。

| 系统 | 可用功能 |
| --- | --- |
| macOS 26 Tahoe | 多桌面壁纸、拖放、轮播、方案、创意工坊，以及可选的锁屏跟随和菜单栏按下时的底色同步 |
| macOS 14 Sonoma、macOS 15 Sequoia | 多桌面壁纸、拖放、轮播、方案和创意工坊 |
| macOS 13 Ventura | 可使用本地壁纸、拖放、轮播和方案。Ventura 不在 [.NET 10 的支持列表](https://learn.microsoft.com/zh-cn/dotnet/core/install/macos)内，Steam 组件可能无法运行 |

定时、多选和本机分组从 macOS 13 起可用。场景壁纸需要 Metal。我们在运行 macOS 26 的 Apple 芯片 Mac 上测试了两个版本，Intel 版通过 Rosetta 运行。macOS 13、14、15 和 Intel 实机尚未验证。

安装包采用本地签名，未经 Apple 公证。首次打开前可核对 [SHA-256 校验值](https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.11.0/Wallpaper-Spaces-0.11.0-SHA256.txt)。如果 macOS 提示无法验证开发者，请参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)，也可以[从源码编译](Docs/Build.md)。

## 给桌面换壁纸

1. 点 **导入** 或按 **⌘I**，选择 MP4、MOV 等本机可播放的视频。也可以从访达拖进壁纸库。
2. 把缩略图拖到右侧的 **桌面 2**，看到蓝框后松手。要同时更换几个桌面，勾选对应的行，再点 **应用到 N 个桌面**。
3. 点 **桌面 3** 右侧的回转箭头，只恢复这个桌面的系统墙纸。取消勾选只改变操作范围。按 **⌘Z** 可以撤销上一次操作。

![左侧导入和浏览壁纸，右侧勾选桌面或单独恢复系统墙纸](Docs/Library.png)

下面把「红日」放到桌面 2，再恢复桌面 3。整个过程都可以留在桌面 1。直接拖到窗口外露出的桌面，则会应用到那块屏幕当前的桌面。

![将红日拖到桌面 2 的预览行，随后单独恢复桌面 3 的演示动画](Docs/Drag.webp)

关闭主窗口后，壁纸会继续播放。菜单栏图标被遮住时，右键点程序坞里的 Wallpaper Spaces 也能打开壁纸库、暂停播放或恢复桌面。

## 定时切换和暂停

选中一张壁纸，点右侧的 **定时**（⇧⌘T）。设置时间、星期和目标桌面，再点 **添加定时**。可以切换到单张壁纸、一整套桌面方案，或恢复系统墙纸。

下图中，工作日早上 9 点，桌面 1 和 3 切换到「工作」方案。每天傍晚 6 点，桌面 1 换成「落日余晖」，晚上 11 点恢复系统墙纸。

<img src="Docs/Schedule.png" width="596" alt="定时窗口，按星期指定切换时间、壁纸或方案和目标桌面">

想专心一会儿，点播放栏的计时器，或在程序坞右键菜单选 **暂停一段时间**。15 分钟、30 分钟、1 小时、2 小时后会按原倍速恢复。电脑唤醒、应用重开或继续播放时，每个桌面只补上最近一次切换。[定时规则和冲突处理](Docs/Guide.md#定时切换和暂停)

## 多选、分组和搜索

点 **多选**，或按住 ⌘ 逐张点选、⇧ 连选。底栏可以批量收藏、加入本机分组，或用所选壁纸创建轮播。分组只保存引用，删除分组会保留原文件。

按 ⌘F 搜索。试试 `type:视频 #Nature -夜晚`，找出带 Nature 标签且不含“夜晚”的视频。点放大镜查看示例。[搜索语法](Docs/Guide.md#多选分组和搜索)

![壁纸库同时选中三张视频，底部提供收藏、分组和创建轮播](Docs/Selection.png)

## Steam 创意工坊

点 **创意工坊**，搜索名称或粘贴作品链接。展开左侧 **筛选结果**，选择类型、年龄分级和分辨率。使用已购买 Wallpaper Engine 的 Steam 账号扫码登录后，就能查看 **我的订阅** 和 **我的收藏**。

点卡片上的下载按钮保存到壁纸库，或把卡片拖到目标桌面，下载完成后自动应用。首次打开场景可能需要下载共用素材。[工坊登录、筛选和场景兼容性](Docs/Guide.md#steam-创意工坊)

<img src="Docs/Workshop.png" width="700" alt="创意工坊中的发现、我的订阅、我的收藏、分类筛选和下载按钮">

## 轮播与方案

勾选桌面，点 **轮播** 或按 **⇧⌘L**，添加至少两张壁纸。下图给桌面 1 选了三张，每 15 分钟随机换一张。其他桌面可以有自己的列表。

<img src="Docs/Rotation.png" width="758" alt="从左边添加壁纸，在右边调整顺序、间隔与随机播放">

<details>
<summary><strong>把几个桌面的搭配存成方案</strong></summary>

勾选要一起切换的桌面，点 **方案**，输入名称并保存。下次从程序坞或菜单栏选择这个方案，就能一起切换壁纸、轮播与播放规则。

<img src="Docs/Profiles.png" width="520" alt="桌面方案可以保存当前组合，点应用即可切换">

</details>

<details>
<summary><strong>用电池供电时暂停，或在窗口遮住壁纸时暂停</strong></summary>

在 **设置 → 播放** 里按需更改 **使用电池供电时** 和 **壁纸完全被窗口遮住时** 的规则。需要节省内存时，可以打开 **释放非当前桌面的播放资源**。

<img src="Docs/Playback.png" width="544" alt="播放设置中的电池、遮挡、资源释放和帧率选项">

</details>

## 可选终端接口

macOS 14 及以上，检测到单独安装的 KaliBackdrop 后，右侧桌面列表下方会出现 **Kali Live 终端**。右键本机壁纸选 **设为终端壁纸**，或拖到终端卡片。背景由你手动指定，切换桌面、轮播和定时都不会改变它。

本仓库只提供发送端。安装包不含接收程序、终端描述文件或个人配置。[使用说明与接口](Docs/Guide.md#可选终端接口) · [查看界面](Docs/Terminal.png)

## 锁屏跟随桌面

仅限 **macOS 26**。给当前桌面分配壁纸，打开 **设置 → 锁屏 → 打开系统墙纸设置**。在系统的「墙纸」中关闭 **在所有空间中显示**，选择 **Wallpaper Spaces**。回到应用点 **刷新**，确认当前桌面出现「跟随」。

<img src="Docs/LockScreen.png" width="564" alt="锁屏设置列出每个桌面的启用状态，底部有打开系统墙纸设置和刷新按钮">

锁定后，视频静音循环，场景和网页显示静帧。未分配的桌面保留系统画面。选中的内容在解锁前可见，屏保和显示器休眠仍由系统控制。[设置、恢复和卸载](Docs/Guide.md#锁屏跟随桌面)

---

[完整使用指南](Docs/Guide.md)　·　[编译与测试](Docs/Build.md)　·　[发布记录](https://github.com/murazora/Wallpaper-Spaces/releases)　·　[反馈问题](https://github.com/murazora/Wallpaper-Spaces/issues)

基于 [Open Wallpaper Engine v0.5.2](https://github.com/haren724/wallpaper-player-mac/tree/v0.5.2) 独立开发，保留 [GPLv3](LICENSE) 和[原作者署名](AUTHORS.md)。界面截图使用离线演示数据。安装包不含演示壁纸、工坊作品或商业版素材。项目与 Apple、Valve 及 Wallpaper Engine 团队无隶属关系。
