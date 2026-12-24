#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
python3 SceneEngine/build.py
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/MetalCheck.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/home"
cp SceneEngine/.build/default.metallib "$app/Contents/Resources/"
ditto --noextattr --norsrc SceneEngine/Runtime/SceneScript "$app/Contents/Resources/SceneScript"
xcrun swiftc -target "$(uname -m)-apple-macosx26.0" -parse-as-library -swift-version 5 \
  -I SceneEngine/.build -I SceneEngine/Modules Tests/ScenePlayback.swift \
  SceneEngine/.build/libSpacesRenderer.a SceneEngine/.build/WEFormat.o SceneEngine/.build/OWESceneEditing.o \
  SceneEngine/.build/libTools.a -lc++ -o "$app/Contents/MacOS/MetalCheck"
CFFIXED_USER_HOME="$tmp/home" "$app/Contents/MacOS/MetalCheck"
