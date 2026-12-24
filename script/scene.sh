#!/usr/bin/env bash
# Source from build_and_run.sh, or execute as a pre-build Xcode phase.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
APP="$1"
python3 SceneEngine/build.py
SCENE_FLAGS=(-I SceneEngine/.build -I SceneEngine/Modules SceneEngine/.build/libSpacesRenderer.a
    SceneEngine/.build/WEFormat.o SceneEngine/.build/OWESceneEditing.o SceneEngine/.build/libTools.a -lc++)
RES="$APP/Contents/Resources"
mkdir -p "$APP/Contents/Helpers" "$RES/SceneLicenses"
cp SceneEngine/.build/default.metallib "$RES/"
ditto --noextattr --norsrc SceneEngine/Runtime/SceneScript "$RES/SceneScript"
cp SceneEngine/{LICENSE,ATTRIBUTION.txt,AUTHORS.md} "$RES/SceneLicenses/"
cp SceneEngine/Vendor/ShaderToolchain/glslang/LICENSE.txt "$RES/SceneLicenses/glslang.txt"
cp SceneEngine/Vendor/ShaderToolchain/SPIRV-Cross/LICENSE "$RES/SceneLicenses/SPIRV-Cross.txt"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx26.0" "${SCENE_FLAGS[@]}" \
    script/SceneCompiler.swift -o "$APP/Contents/Helpers/SceneCompiler"
xattr -cr "$APP/Contents/Helpers/SceneCompiler"
codesign --force --sign - --options runtime --entitlements script/SceneCompiler.entitlements "$APP/Contents/Helpers/SceneCompiler"
