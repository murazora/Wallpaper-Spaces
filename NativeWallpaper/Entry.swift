import AppKit
import ExtensionFoundation

@main
final class LockWallpaper: NSObject, AppExtension {
    override required init() {
        super.init()
        let framework = "/System/Library/PrivateFrameworks/WallpaperExtensionKit.framework/WallpaperExtensionKit"
        let ready = dlopen(framework, RTLD_NOW | RTLD_LOCAL) != nil
        GWLog("Wallpaper Spaces provider ready=\(ready)")
    }

    var configuration: some AppExtensionConfiguration { GWExtensionConfiguration() }
}
