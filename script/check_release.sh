#!/bin/bash
# Validate a local build or an extracted release without launching the player.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
source script/target.sh
dir="$PWD/dist"
if [[ "$WALLPAPER_ARCH" != "$(uname -m)" ]]; then dir="$dir/$WALLPAPER_ARCH"; fi
app="${1:-$dir/Wallpaper Spaces.app}"
if [[ ! -d "$app/Contents" ]]; then echo "Expected a Wallpaper Spaces.app bundle" >&2; exit 2; fi
stage="$(mktemp -d -t CheckWallpaperBuild)"
trap 'rm -rf "$stage"' EXIT
codesign --verify --deep --strict "$app"
python3 - "$app" "$stage" <<'PY'
import os, plistlib, struct, subprocess, sys
from pathlib import Path
def require(condition, message):
    if not condition:
        raise SystemExit(message)

dist = Path(sys.argv[1]) / "Contents"
stage = Path(sys.argv[2])
extension = dist / "Extensions/LockWallpaper.appex/Contents"
arch = os.environ["WALLPAPER_ARCH"]
target = os.environ["WALLPAPER_MIN_OS"]
info = plistlib.loads((dist / "Info.plist").read_bytes())
lock = plistlib.loads((extension / "Info.plist").read_bytes())
for key in ("CFBundleShortVersionString", "CFBundleVersion"):
    require(info.get(key) and info[key] == lock.get(key), f"Extension has different {key}")
require(info["LSMinimumSystemVersion"] == target, "Wrong player deployment target")
require(lock["LSMinimumSystemVersion"] == "26.0", "Wrong wallpaper provider target")
require((dist / "Resources/AppIcon.icns").stat().st_size > 0, "Missing app icon")
require((dist / "Resources/default.metallib").stat().st_size > 0, "Missing shader library")
art = Path("Open Wallpaper Engine/Resources/Assets.xcassets/AppIcon.appiconset")
require((extension / "Resources/LockWallpaper.png").read_bytes() == (art / "icon_512x512@2x.png").read_bytes(),
        "Unexpected wallpaper provider icon")
require(Path("Docs/Icon.png").read_bytes() == (art / "icon_256x256.png").read_bytes(),
        "README and application artwork differ")
unpacked = stage / "AppIcon.iconset"
subprocess.run(["iconutil", "-c", "iconset", "-o", unpacked, dist / "Resources/AppIcon.icns"], check=True)
for points in (16, 32, 128, 256, 512):
    for scale, suffix in ((1, ""), (2, "@2x")):
        image = unpacked / f"icon_{points}x{points}{suffix}.png"
        with image.open("rb") as fp:
            header = fp.read(24)
        pixels = points * scale
        require(header[:8] == b"\x89PNG\r\n\x1a\n" and header[12:16] == b"IHDR"
                and struct.unpack(">II", header[16:24]) == (pixels, pixels), f"Wrong size for {image.name}")
print("PASS 10 macOS icon renditions, README and extension artwork")
for binary, version in [(dist / "MacOS/OWESpaces", target), (dist / "Helpers/SceneCompiler", target),
                        (dist / "Helpers/owe-steam-helper", None), (extension / "MacOS/LockWallpaper", "26.0")]:
    actual = subprocess.check_output(["xcrun", "lipo", "-archs", binary], text=True).strip()
    require(actual == arch, f"{binary.name}: expected {arch}, found {actual}")
    headers = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
    minimum = next(line.split()[1] for line in headers.splitlines() if line.strip().startswith("minos "))
    ok = minimum == version if version else tuple(map(int, minimum.split("."))) <= tuple(map(int, target.split(".")))
    require(ok, f"{binary.name}: unexpected minimum version {minimum}")
    print(f"PASS {binary.name}  {actual}  macOS {minimum}")
probe = stage / "HelperTests.app/Contents"
(probe / "MacOS").mkdir(parents=True)
(probe / "Info.plist").write_bytes(plistlib.dumps({
    "CFBundleName": "HelperTests", "CFBundleIdentifier": "local.openwallpaperengine.helpercheck",
    "CFBundleVersion": "1", "CFBundlePackageType": "APPL", "CFBundleExecutable": "HelperTests",
    "LSUIElement": True
}))
(stage / "offline.plist").write_bytes(plistlib.dumps({"com.apple.security.app-sandbox": True}))
PY
probe="$stage/HelperTests.app"
ditto --norsrc --noextattr "$app/Contents/Helpers" "$probe/Contents/Helpers"
xcrun swiftc -parse-as-library -swift-version 5 -target "$APP_TARGET" Tests/PackagedHelpers.swift \
    -o "$probe/Contents/MacOS/HelperTests"
codesign --force --sign - --options runtime --entitlements "$stage/offline.plist" "$probe"
open -n -g -W --stdout "$stage/out" --stderr "$stage/err" "$probe"
if ! grep -q '^PASS Scene compiler startup and shutdown' "$stage/out"; then
    tail -10 "$stage/err" "$stage/out"
    exit 1
fi
cat "$stage/out"
