import AppKit
import SpacesRenderer
import MetalKit

@main struct MetalCheck {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("scene-fixture-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }
        let metadata = #"{"file":"scene.json","preview":"","title":"Scene playback test","type":"scene","contentrating":"Everyone","tags":["Scene"]}"#
        try Data(metadata.utf8).write(to: directory.appendingPathComponent("project.json"))
        let scene = #"{"camera":{"center":"0 0 0","eye":"0 0 1","up":"0 1 0"},"general":{"orthogonalprojection":{"width":640,"height":360},"clearcolor":"0.04 0.1 0.16"},"objects":[{"id":1,"name":"Test layer","text":"Metal","origin":"320 180 0","pointsize":48,"color":"0.5 0.7 1","font":"Helvetica","visible":true,"scale":"1 1 1","angles":"0 0 0","alpha":1}]}"#
        var pkg = Data()
        func addInt(_ n: Int) {
            var i=Int32(n).littleEndian
            Swift.withUnsafeBytes(of: &i) { pkg.append(contentsOf: $0) }
        }
        func addString(_ s:String) { addInt(s.utf8.count); pkg.append(contentsOf:s.utf8) }
        addString("PKGV0022"); addInt(1); addString("scene.json"); addInt(0); addInt(scene.utf8.count)
        pkg.append(contentsOf: scene.utf8)
        let package = directory.appendingPathComponent("scene.pkg")
        try pkg.write(to:package)
        let valid = SceneSurface.validates(package:package,fileName:"scene.json")
        print("scene.pkg",valid)
        struct Failure: Error { let reason: String }
        guard valid, !SceneSurface.validates(package:package,fileName:"other.json") else {
            throw Failure(reason:"unexpected scene package contents")
        }
        let frame = NSRect(x: -1800, y: -1800, width: 640, height:360)
        let win=NSWindow(contentRect:frame, styleMask:.borderless, backing:.buffered, defer:false)
        win.isReleasedWhenClosed=false
        win.ignoresMouseEvents=true
        win.hasShadow=false
        var done:Bool?
        let sceneView = SceneSurface(frame:NSRect(origin:.zero, size:frame.size),directory:directory) {done=$0}
        sceneView.update(rate:1,volume:0)
        win.contentView=sceneView
        // The test drives the MTKView manually. It never orders a window on screen.
        win.setFrame(frame, display: true)
        let timeout=Date().addingTimeInterval(15)
        let metal=sceneView.subviews.first as? MTKView
        while done==nil && Date() < timeout {
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            if metal?.delegate != nil { metal?.draw() }
        }
        let drawing = done == true && metal?.isPaused == false
        print("frame",done as Any,"drawing",drawing)
        sceneView.setFrameRate(15)
        guard metal?.preferredFramesPerSecond == 15 else { throw Failure(reason:"frame rate limit") }
        sceneView.setFrameRate(120)
        guard metal?.preferredFramesPerSecond == 60 else { throw Failure(reason:"frame rate cap") }
        sceneView.setFrameRate(30)
        print("frame rate settings OK")
        sceneView.update(rate:0,volume:0)
        let paused = metal?.isPaused == true
        print("paused",paused)
        sceneView.update(rate:1,volume:0)
        let resumed = metal?.isPaused == false
        print("resumed",resumed)
        sceneView.stop();win.orderOut(nil);win.close()
        print("stopped",metal?.delegate == nil)
        guard drawing, paused, resumed, metal?.delegate == nil else { throw Failure(reason:"playback lifecycle") }
    }
}
