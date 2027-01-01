<h1 align="center"><img src="Docs/Icon.png" width="64" height="64" align="absmiddle" alt=""> Wallpaper Spaces</h1>

<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

<p align="center">Give each Mac desktop its own live wallpaper. Drag a video to a Space and leave the others alone.</p>

<p align="center">
  <strong><a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.11.0/Wallpaper-Spaces-0.11.0-macOS-arm64.zip">Download for Apple silicon</a></strong>
  · <strong><a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.11.0/Wallpaper-Spaces-0.11.0-macOS-x86_64.zip">Download for Intel</a></strong>
  · <a href="https://github.com/murazora/Wallpaper-Spaces/releases/latest">Latest release</a>
</p>

https://github.com/user-attachments/assets/69424cb0-25dc-41dd-b2ed-e0eb14758403

<p align="center">
  Trailer · 1 min 12 sec · <a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.10.1/Wallpaper-Spaces-1080p60.mp4">1080p 60 fps</a> · <a href="https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.10.1/Wallpaper-Spaces-4K60.mp4">4K 60 fps</a>
</p>

**New in 0.11.0** · [Schedules and timed pauses](#schedules-and-timed-pauses) · [Multi-select, groups and search](#multi-select-groups-and-search) · [Optional terminal integration](#optional-terminal-integration)

## Installation

Choose **Apple menu → About This Mac**. If the chip name starts with Apple M, download the Apple silicon build. For an Intel processor, download the Intel build. Quit any older copy, unzip the download and move **Wallpaper Spaces.app** into **Applications**. Existing Wallpaper Spaces libraries and desktop assignments carry over.

The app currently uses Simplified Chinese. This guide includes the labels you'll see in the window.

| macOS | Features |
| --- | --- |
| 26 Tahoe | Per-Space playback, drag and drop, schedules, playlists, profiles, Steam Workshop, optional Lock Screen and menu bar color matching |
| 14 Sonoma and 15 Sequoia | Per-Space playback, drag and drop, schedules, playlists, profiles and Steam Workshop |
| 13 Ventura | Local playback, drag and drop, schedules, playlists and profiles. The Steam helper may not run on Ventura, which is outside [Microsoft’s .NET 10 support matrix](https://learn.microsoft.com/en-us/dotnet/core/install/macos). |

Scenes require Metal. Both builds were tested on Apple silicon running macOS 26, with the Intel build running under Rosetta. Testing on physical Intel Macs and macOS 13–15 is still pending.

The apps are ad hoc signed and have not been notarized by Apple. Check the [SHA-256 sums](https://github.com/murazora/Wallpaper-Spaces/releases/download/v0.11.0/Wallpaper-Spaces-0.11.0-SHA256.txt) before opening the app. If macOS cannot verify the developer, see [Apple’s guidance](https://support.apple.com/en-us/102445) or [build from source](#build-and-test).

## Change one desktop

1. Pick **导入** (Import) or press **⌘I**. Choose a local video that macOS can play, such as an MP4 or MOV. You can also drop a file or a wallpaper project folder into the library.
2. Drag a thumbnail to **桌面 2** (Desktop 2) on the right. Release when the row highlights. For several desktops, check the rows and click **应用到 N 个桌面** (Apply to N desktops).
3. Click the curved arrow beside a desktop to restore its system wallpaper. Unchecking a row only changes which desktops the next action affects. Use **⌘Z** to undo a desktop change.

![Library on the left and individual desktop checkboxes, previews and restore controls on the right](Docs/Library.png)

The example below changes Desktop 2 and restores Desktop 3 while you stay on Desktop 1. Drop onto an exposed desktop outside the window to target the active Space on that display.

![Dragging a wallpaper to Desktop 2, then restoring Desktop 3](Docs/Drag.webp)

Closing the window keeps playback running. Right-click the Dock icon to reopen the library, pause or restore a desktop, even if the menu bar icon is hidden.

## Schedules and timed pauses

Select a local wallpaper and click **定时** (Schedule) or press **⇧⌘T**. Choose the time, weekdays and desktops, then click **添加定时** (Add schedule). A rule can also load a saved profile or restore the system wallpaper.

In this example, the Work profile applies to Desktops 1 and 3 at 9 am on weekdays. Every day, Desktop 1 changes to Sunset at 6 pm and returns to the system wallpaper at 11 pm.

<img src="Docs/Schedule.png" width="596" alt="A weekday profile and two daily rules with independent target desktops">

Rules use local time. Two rules can run at the same minute on different desktops. After sleep, a relaunch or a global pause, the app catches up with just the latest change for each desktop. Missing media and unavailable desktops are reported in the schedule window.

Click the timer beside Play, or choose **暂停一段时间** (Pause for) from the Dock or menu bar. Choose 15 minutes, 30 minutes, one hour or two hours. Playback resumes at the previous speed. Manually resuming or choosing to stay paused cancels the timer.

## Multi-select, groups and search

Click **多选** (Select), ⌘-click individual items or ⇧-click a range. **⌘A** selects the visible results when the grid has focus. Use the bottom bar to favorite items, add them to **分组** (Groups) or create a playlist. A wallpaper can belong to several local groups. Removing a group keeps the files and desktop assignments intact.

Press **⌘F** to search by title, project folder, tag or Workshop ID. Separate terms with spaces, quote a phrase or prefix a term with a minus sign to exclude it.

| Try | Matches |
| --- | --- |
| `type:video #Nature -night` | Nature videos without “night” |
| `"blue moon" is:favorite` | Local favorites containing this phrase |
| `type:scene -is:playing` | Scenes not currently assigned to a desktop |
| `tag:"Pixel art"` | A multiword tag |
| `id:123456` | An exact Workshop ID |

![Three selected wallpapers with batch favorites, group and playlist controls at the bottom](Docs/Selection.png)

## Steam Workshop

Click **创意工坊** (Workshop). Search by name or paste an item link. Expand **筛选结果** (Filters) for type, age rating, resolution and tags. Sign in with the Steam mobile app using an account that owns Wallpaper Engine to browse **我的订阅** (Subscriptions) and **我的收藏** (Favorites). Local favorites are independent of Steam.

Click the download icon to save an item to the library. Dragging a Workshop card to a desktop applies it after download. Scenes may need shared assets. Scene compatibility varies by project. Web wallpapers can run scripts and access the network, so approve only projects you trust.

<img src="Docs/Workshop.png" width="700" alt="Workshop discovery, subscriptions, favorites, filters and download controls">

## Playlists and profiles

Check one or more desktops, then click **轮播** (Playlist) or press **⇧⌘L**. Add at least two videos or playable scenes. Set the interval, reorder the list or turn on shuffle. Each desktop can run its own playlist.

<img src="Docs/Rotation.png" width="758" alt="Choose wallpapers on the left and edit their order and timing on the right">

<details>
<summary><strong>Save a combination of desktops</strong></summary>

Click **方案** (Profiles), name the selection and save it. Reapply it from the Dock, the menu bar or a schedule. A profile remembers wallpapers, playlists, mute, pause and framing for its own desktops.

<img src="Docs/Profiles.png" width="520" alt="Saving and switching desktop profiles">

</details>

<details>
<summary><strong>Reduce power and memory use</strong></summary>

Under **设置 → 播放** (Settings → Playback), choose what happens on battery, in Low Power Mode or when a window completely covers the wallpaper. Enable **释放非当前桌面的播放资源** to release playback resources on inactive desktops.

<img src="Docs/Playback.png" width="544" alt="Battery, occlusion, memory and scene frame rate settings">

</details>

## Optional terminal integration

On macOS 14 or later, a **Kali Live 终端** card appears only if a compatible KaliBackdrop receiver is installed separately. Drag a wallpaper to the card or right-click a library item and choose **设为终端壁纸** (Set as terminal wallpaper). Use **… → 清除终端壁纸** to clear it. Scenes and web projects send a local preview when available.

Terminal windows share one manually selected background. Desktop switches, schedules and playlists never send updates. Hide the card under **设置 → 通用** (Settings → General). The repository includes the [Swift sender](Open%20Wallpaper%20Engine/Services/KaliTerminalBridge.swift) only. No receiver, shell configuration or Terminal profile is bundled. [See the optional card](Docs/Terminal.png).

## Lock Screen on macOS 26

Assign a wallpaper to the current desktop. Open **设置 → 锁屏 → 打开系统墙纸设置** (Settings → Lock Screen → Open Wallpaper Settings). In System Settings, disable **Show on all Spaces** and select **Wallpaper Spaces**. Return to the app and click **刷新** (Refresh). The current desktop should show **跟随** (Following).

<img src="Docs/LockScreen.png" width="564" alt="Per-desktop Lock Screen status and a button to open System Settings">

Videos loop silently. Scenes and web projects use a still preview. Unassigned desktops keep the system image. Keep the app running and remember that the selected content is visible before you unlock. macOS still controls the screen saver, display sleep, password and FileVault login. The provider uses a private macOS 26 interface that can change after system updates. Switch back to a system wallpaper before uninstalling.

## Build and test

Use a Mac with the macOS 26 SDK, Swift 6.3, Clang, the Metal toolchain, Python 3 and the .NET 10 SDK. The first .NET restore needs network access. From the repository root, run the following commands.

```sh
./script/build_and_run.sh --build
./script/check_release.sh
./script/build_and_run.sh --test
./script/test_workflows.sh
```

The native build is at `dist/Wallpaper Spaces.app`. Set `WALLPAPER_ARCH=x86_64` or `WALLPAPER_ARCH=arm64` to target another architecture. Use `./script/build_and_run.sh --benchmark` for the offline library search benchmark.

[Full guide in Chinese](Docs/Guide.md) · [Build notes in Chinese](Docs/Build.md) · [Releases](https://github.com/murazora/Wallpaper-Spaces/releases) · [Report an issue](https://github.com/murazora/Wallpaper-Spaces/issues)

Based on [Open Wallpaper Engine v0.5.2](https://github.com/haren724/wallpaper-player-mac/tree/v0.5.2). Distributed under [GPLv3](LICENSE) with [upstream credits](AUTHORS.md). Screenshots use synthetic examples. The downloads contain no sample wallpapers, Workshop items or commercial assets. This independent project is unaffiliated with Apple, Valve and the Wallpaper Engine team.
