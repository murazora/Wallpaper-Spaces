#!/usr/bin/env python3
"""Stage existing macOS assets when actool and xcstringstool are unavailable."""
import json
import os
import plistlib
from pathlib import Path
import shutil
import subprocess
import sys

app = Path(sys.argv[1])
content = app / 'Contents'
src = Path("Open Wallpaper Engine")
resources = content / 'Resources'
resources.mkdir(parents=True, exist_ok=True)
info = {
    'CFBundleName': 'Wallpaper Spaces',
    'CFBundleDisplayName': 'Wallpaper Spaces',
    'CFBundleExecutable': 'OWESpaces',
    'CFBundleIdentifier': 'local.openwallpaperengine.desktops',
    'CFBundlePackageType': 'APPL',
    'UTExportedTypeDeclarations': [{
        'UTTypeIdentifier': 'local.openwallpaperengine.desktops.wallpaper',
        'UTTypeConformsTo': ['public.data'],
        'UTTypeDescription': 'Wallpaper Spaces Library Item',
    }],
    'CFBundleVersion': '10',
    'CFBundleShortVersionString': '0.10.1',
    'CFBundleIconFile': 'AppIcon',
    'LSMinimumSystemVersion': os.environ.get('WALLPAPER_MIN_OS', '13.0'),
    'LSApplicationCategoryType': 'public.app-category.utilities',
    'NSPrincipalClass': 'NSApplication',
    'NSHighResolutionCapable': True,
    'NSHumanReadableCopyright': 'Open Wallpaper Engine contributors · GPLv3 · Wallpaper Spaces',
}
(content / 'Info.plist').write_bytes(plistlib.dumps(info))
assets = src / 'Resources/Assets.xcassets/AppIcon.appiconset'
icons = app.parent / 'AppIcon.iconset'
icons.mkdir(exist_ok=True)
for icon in json.loads((assets / 'Contents.json').read_text())['images']:
    suffix = '' if icon['scale'] == '1x' else '@2x'
    shutil.copyfile(assets / icon['filename'], icons / ('icon_' + icon['size'] + suffix + '.png'))
subprocess.run(['iconutil', '-c', 'icns', str(icons), '-o', str(resources / 'AppIcon.icns')], check=True)
translations = {}
for key, entry in json.loads((src / 'Localizable.xcstrings').read_text())['strings'].items():
    for loc, value in entry.get('localizations', {}).items():
        if 'stringUnit' in value:
            translations.setdefault(loc, {})[key] = value['stringUnit']['value']
for loc, values in translations.items():
    directory = resources / (loc + '.lproj')
    directory.mkdir(exist_ok=True)
    (directory / 'Localizable.strings').write_bytes(plistlib.dumps(values, fmt=plistlib.FMT_BINARY))
for name in ['LICENSE', 'AUTHORS.md']:
    shutil.copyfile(name, resources / name)
