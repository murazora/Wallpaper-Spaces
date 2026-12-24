#!/bin/bash
# Test real SwiftUI, AVFoundation and pipe clients in a separate, offline app
# sandbox. Never sign in, open a desktop window or write a system picture.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
root=$(mktemp -d -t WallpaperFlow)
app="$root/WorkflowTests.app"
cleanup() {
    python3 - "$root" <<'PY'
import pathlib,shutil,sys,tempfile
path=pathlib.Path(sys.argv[1]).resolve()
if path.name.startswith('WallpaperFlow.') and path.parent==pathlib.Path(tempfile.gettempdir()).resolve():
    shutil.rmtree(path)
PY
}
trap cleanup EXIT
mkdir -p "$app/Contents/"{MacOS,Helpers,Resources}
python3 - "$app" "$root" <<'PY'
import plistlib, sys
from pathlib import Path
app=Path(sys.argv[1])
info=dict(CFBundleIdentifier="local.openwallpaperengine.workflowtests",CFBundleExecutable="WorkflowTests",
          CFBundleName="WorkflowTests",CFBundlePackageType="APPL",CFBundleVersion="1",LSUIElement=True,
          SyntheticWorkflowFixture=True)
(app/"Contents/Info.plist").write_bytes(plistlib.dumps(info))
(Path(sys.argv[2])/"offline.plist").write_bytes(plistlib.dumps({"com.apple.security.app-sandbox":True}))
PY
python3 SceneEngine/build.py
cp SceneEngine/.build/default.metallib "$app/Contents/Resources"
xcrun swiftc Tests/FixtureHelper.swift -o "$app/Contents/Helpers/owe-steam-helper"
files=()
while IFS= read -r -d '' path; do files+=("$path"); done < <(find "Open Wallpaper Engine" -name '*.swift' ! -name 'main.swift' -type f -print0)
xcrun swiftc -swift-version 5 -whole-module-optimization -target "$(uname -m)-apple-macosx26.0" \
  -I SceneEngine/.build -I SceneEngine/Modules SceneEngine/.build/libSpacesRenderer.a \
  SceneEngine/.build/WEFormat.o SceneEngine/.build/OWESceneEditing.o SceneEngine/.build/libTools.a -lc++ \
  "${files[@]}" Tests/WorkflowTests.swift Tests/TestPattern.swift -o "$app/Contents/MacOS/WorkflowTests"
codesign --force --sign - --options runtime --entitlements script/SteamHelper.entitlements "$app/Contents/Helpers/owe-steam-helper"
codesign --force --sign - --options runtime --entitlements "$root/offline.plist" "$app"
open -n -g -W --stdout "$root/out" --stderr "$root/err" "$app" --args --offline "$@"
tail -64 "$root/out"
if ! grep -q '^ALL WORKFLOWS PASSED' "$root/out"; then tail -20 "$root/err"; exit 1; fi
