#!/usr/bin/env bash
# Source from the checkout root. Keep the two architectures' object files and
# Swift modules separate, including during incremental builds on Apple silicon.
export WALLPAPER_ARCH="${WALLPAPER_ARCH:-$(uname -m)}"
case "$WALLPAPER_ARCH" in
    arm64|x86_64) ;;
    *) echo "WALLPAPER_ARCH must be arm64 or x86_64" >&2; exit 2 ;;
esac
export WALLPAPER_MIN_OS=13.0
APP_TARGET="$WALLPAPER_ARCH-apple-macosx$WALLPAPER_MIN_OS"
SCENE_BUILD="SceneEngine/.build/$WALLPAPER_ARCH-$WALLPAPER_MIN_OS"
SCENE_FLAGS=(-I "$SCENE_BUILD" -I SceneEngine/Modules "$SCENE_BUILD/libSpacesRenderer.a"
    "$SCENE_BUILD/WEFormat.o" "$SCENE_BUILD/OWESceneEditing.o" "$SCENE_BUILD/libTools.a" -lc++)
