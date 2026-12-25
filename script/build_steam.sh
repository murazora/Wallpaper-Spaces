#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$1"
arch="${2:-$(uname -m)}"
case "$arch" in
    arm64) rid=osx-arm64 ;;
    x86_64) rid=osx-x64 ;;
    *) echo 'Unsupported architecture' >&2; exit 2 ;;
esac
if [[ -n "${WALLPAPER_STEAM_HELPER:-}" ]]; then
    helper="$WALLPAPER_STEAM_HELPER"
elif ! command -v dotnet >/dev/null && [[ -x "$PWD/.build/$rid/owe-steam-helper" ]]; then
    helper="$PWD/.build/$rid/owe-steam-helper"
    echo "Reusing the local Steam helper at $helper"
else
    command -v dotnet >/dev/null || { echo "Install the .NET 10 SDK to build the Steam helper." >&2; exit 1; }
    dotnet publish SteamSupport/SteamHelper/OWESteamHelper.csproj -c Release -r "$rid" --self-contained \
        -p:PublishSingleFile=true -p:DebugType=None -p:DebugSymbols=false -p:IncludeSourceRevisionInInformationalVersion=false -o "$PWD/.build/$rid"
    helper="$PWD/.build/$rid/owe-steam-helper"
fi
if ! xcrun lipo "$helper" -verify_arch "$arch" >/dev/null 2>&1; then
    echo "Steam helper does not contain the requested $arch slice." >&2
    exit 1
fi
mkdir -p "$app/Contents/Helpers" "$app/Contents/Resources/Steam"
bin="$app/Contents/Helpers/owe-steam-helper"
cp -X "$helper" "$bin"
chmod 755 "$bin"
cp SteamSupport/SteamHelper/LICENSE "$app/Contents/Resources/Steam/SteamHelper-LICENSE"
cp SteamSupport/Vendor/DepotDownloader/LICENSE "$app/Contents/Resources/Steam/DepotDownloader-LICENSE"
cp SteamSupport/Notices/*.txt "$app/Contents/Resources/Steam/"
cp SteamSupport/README.md "$app/Contents/Resources/Steam/"
codesign -fs - --options runtime --entitlements script/SteamHelper.entitlements "$bin"
