#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-run}"
if [[ -z "${DEVELOPER_DIR:-}" && -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
source script/target.sh
NAME="OWESpaces"
BUNDLE="$PWD/dist/Wallpaper Spaces.app"
if [[ "$WALLPAPER_ARCH" != "$(uname -m)" ]]; then
    BUNDLE="$PWD/dist/$WALLPAPER_ARCH/Wallpaper Spaces.app"
fi
SRC="Open Wallpaper Engine"
mkdir -p .build "$(dirname "$BUNDLE")"
case "$MODE" in
    --benchmark)
        xcrun swiftc -swift-version 5 -target "$APP_TARGET" -O -whole-module-optimization \
          "$SRC/Services/DesktopSpaces.swift" "$SRC/Services/WEProject.swift" "$SRC/Services/LibraryPlayback.swift" \
          "$SRC/Services/DesktopProfiles.swift" "$SRC/Services/PlaybackPolicy.swift" "$SRC/Services/LibrarySearch.swift" \
          Tests/LibraryBenchmark.swift -o ".build/LibraryBenchmark-$WALLPAPER_ARCH"
        ".build/LibraryBenchmark-$WALLPAPER_ARCH"
        exit 0 ;;
    --test)
        xcrun swiftc -swift-version 5 -target "$APP_TARGET" "$SRC/Services/DesktopSupport.swift" "$SRC/Services/DesktopSpaces.swift" "$SRC/Services/DesktopPicture.swift" "$SRC/Services/PosterImage.swift" "$SRC/Services/WEProject.swift" \
          "$SRC/Services/LibraryPlayback.swift" "$SRC/Services/DesktopProfiles.swift" "$SRC/Services/NativeWallpaperSelection.swift" "$SRC/Services/LockScreenStore.swift" "$SRC/Services/LockScreenMirror.swift" "$SRC/Services/PlaybackPolicy.swift" "$SRC/Services/WorkshopItem.swift" \
          "$SRC/Services/LibraryStorage.swift" "$SRC/Services/WorkshopTransfers.swift" \
          "$SRC/Services/LibrarySearch.swift" "$SRC/Services/DesktopSchedule.swift" \
          "$SRC/ContentView/ViewModels/FilterResultsViewModel.swift" Tests/main.swift Tests/PlaybackTests.swift \
          Tests/ScheduleAndLibraryTests.swift -o ".build/DesktopTests-$WALLPAPER_ARCH"
        ".build/DesktopTests-$WALLPAPER_ARCH"
        exit 0 ;;
    --build) ;;
    run|--verify|--debug|--logs|--telemetry)
        # Only stop the project-local build, never the installed app or upstream app.
        for pid in $(pgrep -x "$NAME" || true); do
            if [[ "$(ps -p "$pid" -o comm=)" == "$BUNDLE/Contents/MacOS/$NAME" ]]; then
                kill -TERM "$pid"
            fi
        done ;;
    *) echo "usage: $0 [run|--build|--test|--benchmark|--verify|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Wallpaper Spaces.app"
mkdir -p "$APP/Contents/MacOS"
source script/scene.sh "$APP"
FILES=()
while IFS= read -r -d '' file; do FILES+=("$file"); done < <(find "$SRC" -name '*.swift' -type f -print0)
xcrun swiftc -swift-version 5 -whole-module-optimization -O -target "$APP_TARGET" \
    "${SCENE_FLAGS[@]}" -module-name OWESpaces "${FILES[@]}" -o "$APP/Contents/MacOS/$NAME"
python3 script/resources.py "$APP"
./script/build_wallpaper.sh "$APP/Contents/Extensions/LockWallpaper.appex"
script/build_steam.sh "$APP" "$WALLPAPER_ARCH"
xattr -cr "$APP"
codesign --force --sign - --options runtime --entitlements "$SRC/Open_Wallpaper_Engine.entitlements" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
if [[ -d "$BUNDLE" ]]; then mv "$BUNDLE" "$STAGE/Previous.app"; fi
mv "$APP" "$BUNDLE"
echo "$BUNDLE"
case "$MODE" in
    --build) exit 0 ;;
    --debug) xcrun lldb -- "$BUNDLE/Contents/MacOS/$NAME" ;;
    --verify)
        /usr/bin/open -g -n "$BUNDLE" --args --background
        sleep 2
        pgrep -x "$NAME" | while read -r pid; do ps -p "$pid" -o comm=; done | grep -Fx "$BUNDLE/Contents/MacOS/$NAME" ;;
    --logs|--telemetry)
        /usr/bin/open -n "$BUNDLE"
        /usr/bin/log stream --level info --style compact --predicate 'process == "OWESpaces"' ;;
    run) /usr/bin/open -n "$BUNDLE" ;;
esac
