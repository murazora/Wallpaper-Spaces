# Steam support

The separate owe-steam-helper utility and its DepotDownloader sources come from [Open Wallpaper Engine Mac](https://github.com/deepratna-awale/open-wallpaper-engine-mac/tree/9ce6b73557a913a0c7e3ce5a02aeecff2f4ac2cc) at revision 9ce6b73557a913a0c7e3ce5a02aeecff2f4ac2cc.

* [SteamHelper](SteamHelper/README.md) is GPL-2.0-or-later. [DepotDownloader](Vendor/DepotDownloader/README.md) is GPL-2.0. Their licenses accompany the executable. Build the separate helper from these sources with the .NET 10 SDK via script/build_steam.sh.
* [SteamKit2 3.5.0](https://github.com/SteamRE/SteamKit/tree/3.5.0) is LGPL-2.1. See SteamHelper/OWESteamHelper.csproj for pinned package references, including protobuf-net and QRCoder. The helper runs with the [self-contained .NET runtime](https://github.com/dotnet/runtime).
* Wallpaper Spaces communicates over pipes. Only the child executable has JIT permission. It inherits the app sandbox. The app never needs a Steam password, a web API key or a copy of the Windows executable.
* This independent project is not affiliated with Valve or Wallpaper Engine. Content remains the property of its respective authors.

## Local changes on 2026-12-20

Wallpaper Spaces defers the DepotDownloader persistent account store until it is needed. Ephemeral downloads never open it. The regression test is included in SteamHelper/Tests/DownloadCommandTests.cs. The packaged sources omit the upstream interactive smoke-test scripts that persist a test login on disk.
