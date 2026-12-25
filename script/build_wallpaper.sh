#!/bin/bash
# Build the macOS 26 com.apple.wallpaper provider. The diagnostic entry point
# is a different executable, with no extension registration and no UI.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
out="$1"
[[ "$out" == */LockWallpaper.appex || "$out" == */LockWallpaperTest.app ]] || exit 2
mode="${2:-release}"
case "$mode" in release|--test) ;; *) exit 2;; esac
src="NativeWallpaper"
source script/target.sh
target="$WALLPAPER_ARCH-apple-macosx26.0"
sdk="$(xcrun --show-sdk-path)"
stage="$(mktemp -d -t LockWallpaperBuild)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
files=("$src"/Interfaces/*.swift "$src"/Lock*.swift "$src"/Provider.swift "$src"/Request.swift
       "Open Wallpaper Engine/Services/LockScreenStore.swift")
flags=(-sdk "$sdk" -target "$target" -swift-version 5 -import-objc-header "$src/Interfaces/PrivateWallpaper.h" -parse-as-library)
clangflags=(-target "$target" -isysroot "$sdk" -fobjc-arc)
cp "$src/Info.plist" "$out/Contents/"
cp "$src"/Licenses/* "$out/Contents/Resources/"
cp "Open Wallpaper Engine/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" "$out/Contents/Resources/LockWallpaper.png"
if [[ "$mode" == "--test" ]];then
    files+=("Tests/NativeLock.swift" "Tests/TestPattern.swift")
    flags+=(-D LOCK_DIAGNOSTICS)
    clangflags+=(-DLOCK_DIAGNOSTICS)
    plutil -remove EXAppExtensionAttributes "$out/Contents/Info.plist"
    plutil -replace CFBundlePackageType -string APPL "$out/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string local.openwallpaperengine.locktests "$out/Contents/Info.plist"
    plutil -insert LSUIElement -bool YES "$out/Contents/Info.plist"
    cp "$src/Provider.entitlements" "$stage/permissions.plist"
    plutil -replace com\\.apple\\.application-identifier -string local.openwallpaperengine.locktests "$stage/permissions.plist"
    if [[ "$3" == LockHandoff.* && "$3" != */* ]]; then
        plutil -replace com\\.apple\\.security\\.temporary-exception\\.files\\.home-relative-path\\.read-only.0 -string "/Library/Caches/$3/" "$stage/permissions.plist"
    else
        exit 3
    fi
else
    files+=("$src/Entry.swift")
    flags+=(-Xlinker -e -Xlinker _NSExtensionMain -O)
    cp "$src/Provider.entitlements" "$stage/permissions.plist"
fi
xcrun clang "${clangflags[@]}" -c "$src/Interfaces/PrivateWallpaper.m" -o "$stage/PrivateWallpaper.o"
xcrun swiftc "${flags[@]}" -module-name LockWallpaper "${files[@]}" "$stage/PrivateWallpaper.o" \
    -framework ExtensionFoundation -framework IOSurface -framework Security -o "$out/Contents/MacOS/LockWallpaper"
xattr -d com.apple.FinderInfo "$out" 2>/dev/null || true
codesign --force --sign - --options runtime --entitlements "$stage/permissions.plist" "$out"
codesign --verify --strict "$out"
