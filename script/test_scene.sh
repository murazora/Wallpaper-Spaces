#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
source script/target.sh
python3 SceneEngine/build.py
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/MetalCheck.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/home"
cp "$SCENE_BUILD/default.metallib" "$app/Contents/Resources/"
ditto --noextattr --norsrc SceneEngine/Runtime/SceneScript "$app/Contents/Resources/SceneScript"
xcrun swiftc -target "$APP_TARGET" -parse-as-library -swift-version 5 \
  "${SCENE_FLAGS[@]}" Tests/ScenePlayback.swift -o "$app/Contents/MacOS/MetalCheck"
CFFIXED_USER_HOME="$tmp/home" "$app/Contents/MacOS/MetalCheck"
