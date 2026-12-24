#!/bin/bash
# Two separately signed test apps exchange a silent generated movie in an
# ephemeral cache directory. Neither app registers a system wallpaper.
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d -t LocalLockTest)"
cache="$(mktemp -d "$HOME/Library/Caches/LockHandoff.XXXXXXXX")"
trap 'rm -rf "$stage" "$cache"' EXIT
app="$stage/LockWallpaperTest.app"
writer="$stage/LockProducer.app"
name="$(basename "$cache")"
./script/build_wallpaper.sh "$app" --test "$name"
ditto --norsrc --noextattr "$app" "$writer"
plutil -replace CFBundleIdentifier -string local.openwallpaperengine.lockproducer "$writer/Contents/Info.plist"
python3 - "$stage/permissions.plist" "$name" <<'PY'
import plistlib,sys
from pathlib import Path
Path(sys.argv[1]).write_bytes(plistlib.dumps({
    "com.apple.application-identifier":"local.openwallpaperengine.lockproducer",
    "com.apple.security.app-sandbox":True,
    "com.apple.security.temporary-exception.files.home-relative-path.read-write":["/Library/Caches/"+sys.argv[2]+"/"]
}))
PY
codesign --force --sign - --options runtime --entitlements "$stage/permissions.plist" "$writer"
open -n -W -g --stdout "$stage/published" --stderr "$stage/issues" "$writer" --args "$name" &
job=$!
for _ in {1..110}; do
    if grep -qs "PRODUCER READY" "$stage/published"; then break; fi
    sleep .1
done
if ! grep -qs "PRODUCER READY" "$stage/published"; then
    tail -10 "$stage/issues" "$stage/published"
    exit 1
fi
open -n -W -g --stdout "$stage/out" --stderr "$stage/err" "$app" --args "$name"
rm -f "$cache/active-v1.json"
wait "$job"
tail -35 "$stage/out"
if ! grep -q '^ALL NATIVE WALLPAPER TESTS PASSED' "$stage/out" || ! grep -q '^ALL NATIVE WALLPAPER TESTS PASSED' "$stage/published";then
    tail -10 "$stage/err" "$stage/issues" "$stage/published"
    exit 1
fi
